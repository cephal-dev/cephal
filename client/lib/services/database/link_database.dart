import 'dart:math';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/backlink.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:sqflite/sqflite.dart';

class LinkDatabase {
  LinkDatabase._privateConstructor();
  static final LinkDatabase instance = LinkDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase.onCreate and migrations.
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS links (
        id TEXT PRIMARY KEY,
        source_block_id TEXT NOT NULL,
        target_note_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (source_block_id) REFERENCES block(id) ON DELETE CASCADE,
        FOREIGN KEY (target_note_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');
    // Backlinks and the graph look links up by their target (FR-5.8, FR-8.x).
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_links_target ON links(target_note_id)',
    );
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Makes the links of each block of [targetNoteIdsByBlock] point to the
  /// notes given for it. The links already there are read together, and only
  /// the differences are written: a save gives every block of the note.
  Future<void> syncLinksForBlocks(
    Map<String, Iterable<String>> targetNoteIdsByBlock,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final missing = {
        for (final MapEntry(key: id, value: targets)
            in targetNoteIdsByBlock.entries)
          id: targets.toSet(),
      };
      final batch = txn.batch();
      final ids = missing.keys.toList();
      for (var i = 0; i < ids.length; i += BlockContentDatabase.maxParameters) {
        final part = ids.sublist(
          i,
          min(i + BlockContentDatabase.maxParameters, ids.length),
        );
        final stored = await txn.query(
          'links',
          columns: ['id', 'source_block_id', 'target_note_id'],
          where:
              'source_block_id IN (${List.filled(part.length, '?').join(',')})',
          whereArgs: part,
        );
        for (final row in stored) {
          // Already there: nothing to write. Else no longer wanted.
          if (missing[row['source_block_id']]!.remove(row['target_note_id'])) {
            continue;
          }
          batch.delete('links', where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final MapEntry(key: id, value: targets) in missing.entries) {
        for (final target in targets) {
          batch.insert('links', {
            'id': IdFactory.generate(),
            'source_block_id': id,
            'target_note_id': target,
            'created_at': now,
          });
        }
      }
      await batch.commit(noResult: true);
    });
  }

  /// Rewrites `[[oldTitle]]` to `[[newTitle]]` in every block (FR-5.5; titles
  /// are unique, so a link to that title is a link to the renamed note),
  /// keeping the full-text index in sync. Pass the
  /// transaction that saves the renamed note so both succeed or fail together.
  /// Returns the ids of the blocks that were changed.
  static Future<List<String>> rewriteLinkText(
    DatabaseExecutor db,
    String oldTitle,
    String newTitle,
  ) => _rewriteLinks(
    db,
    (text) => BlockParser.renameLink(text, oldTitle, newTitle),
  );

  /// [rewriteLinkText] for many notes renamed at once, by their titles
  /// before: the blocks are read once.
  static Future<List<String>> rewriteLinkTexts(
    DatabaseExecutor db,
    Map<String, String> renamed,
  ) {
    final byTitle = {
      for (final MapEntry(:key, :value) in renamed.entries)
        NoteTitles.normalize(key): (from: key, to: value),
    };
    return _rewriteLinks(db, (text) {
      var out = text;
      for (final title in BlockParser.extractLinkTitles(text).toSet()) {
        final to = byTitle[NoteTitles.normalize(title)];
        if (to != null) out = BlockParser.renameLink(out, to.from, to.to);
      }
      return out;
    });
  }

  static Future<List<String>> _rewriteLinks(
    DatabaseExecutor db,
    String Function(String text) rewrite,
  ) async {
    // Scan every block that contains a link instead of trusting the `links`
    // table: it only knows links saved since they were introduced.
    final rows = await db.rawQuery('''
      SELECT bc.id AS content_id, bc.block_id AS block_id,
             bc.content AS content
      FROM block_content bc
      WHERE bc.content LIKE '%[[%'
    ''');

    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = <String>[];
    for (final row in rows) {
      final blockId = row['block_id'] as String;
      final before = row['content'] as String;
      final after = rewrite(before);
      if (after == before) continue;

      await db.update(
        'block_content',
        {'content': after, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [row['content_id']],
      );
      await db.update(
        'block',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [blockId],
      );
      await SearchIndex.set(db, blockId, after);
      changed.add(blockId);
    }
    return changed;
  }

  /// Rebuilds the `links` rows of one block from its [text].
  static Future<void> resyncLinks(
    DatabaseExecutor db,
    String blockId,
    String text,
  ) async {
    await db.delete(
      'links',
      where: 'source_block_id = ?',
      whereArgs: [blockId],
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final title in BlockParser.extractLinkTitles(text).toSet()) {
      final targetId = await NoteTitles.findNoteByTitle(db, title);
      if (targetId == null) continue;
      await db.insert('links', {
        'id': IdFactory.generate(),
        'source_block_id': blockId,
        'target_note_id': targetId,
        'created_at': now,
      });
    }
  }

  /// Turns every plain mention of [noteTitle] in the block into a `[[link]]`
  /// (FR-5.9), keeping the full-text index and the links table in sync. Returns
  /// the new text, or null when the block has no mention left.
  static Future<String?> linkMentionsInBlock(
    DatabaseExecutor db,
    String blockId,
    String noteTitle,
  ) async {
    final rows = await db.query(
      'block_content',
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    if (rows.isEmpty) return null;
    final before = (rows.single['content'] as String?) ?? '';
    final after = BlockParser.linkMentions(before, noteTitle);
    if (after == before) return null;

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'block_content',
      {'content': after, 'updated_at': now},
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    await db.update(
      'block',
      {'updated_at': now},
      where: 'id = ?',
      whereArgs: [blockId],
    );
    await SearchIndex.set(db, blockId, after);

    await resyncLinks(db, blockId, after);
    return after;
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// Returns the note block ID whose title matches [title] (trimmed,
  /// case-insensitive), or null.
  Future<String?> getNoteIdByTitle(String title) async {
    final db = await database;
    return NoteTitles.findNoteByTitle(db, title);
  }

  /// Resolves multiple note titles (trimmed, case-insensitive) in one query.
  /// Returns a map of the requested title → note block ID for every match.
  Future<Map<String, String>> getNoteIdsByTitles(List<String> titles) async {
    if (titles.isEmpty) return {};
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT b.id AS id, bc.content AS title FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'note' AND bc.content IS NOT NULL AND bc.content != ''
    ''');
    final idByTitle = {
      // An alias resolves too (FR-6.8); a title wins over an alias.
      for (final (id, alias) in await NoteAliases.all(db))
        NoteTitles.normalize(alias): id,
      for (final row in rows)
        NoteTitles.normalize(row['title'] as String): row['id'] as String,
    };
    return {
      for (final title in titles)
        if (idByTitle.containsKey(NoteTitles.normalize(title)))
          title: idByTitle[NoteTitles.normalize(title)]!,
    };
  }

  /// Blocks in other notes that link to [noteId] (FR-5.8), grouped by source
  /// note title then block order. Links inside the note itself are excluded.
  Future<List<Backlink>> getBacklinks(String noteId) async {
    final db = await database;
    return backlinksFor(db, noteId);
  }

  static Future<List<Backlink>> backlinksFor(
    DatabaseExecutor db,
    String noteId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('SELECT source_block_id FROM links WHERE target_note_id = ?')}
      SELECT sb.id AS block_id, bn.note_id AS note_id,
             bc.content AS content, nc.content AS note_title
      FROM links l
      JOIN block sb ON sb.id = l.source_block_id
      JOIN block_note bn ON bn.block_id = sb.id
      JOIN block_content bc ON bc.block_id = sb.id
      JOIN block_content nc ON nc.block_id = bn.note_id
      WHERE l.target_note_id = ? AND bn.note_id != ?
      ORDER BY nc.content COLLATE NOCASE ASC, sb."order" ASC
    ''',
      [noteId, noteId, noteId],
    );
    return [
      for (final row in rows)
        Backlink(
          sourceNoteId: row['note_id'] as String,
          sourceNoteTitle: (row['note_title'] as String?) ?? '',
          sourceBlockId: row['block_id'] as String,
          content: (row['content'] as String?) ?? '',
        ),
    ];
  }

  /// Blocks in other notes that mention [title] as plain text (FR-5.9), with
  /// the same shape as backlinks. The title block of a note is left out:
  /// turning it into a link would rename that note.
  Future<List<Backlink>> getMentions(String noteId, String title) async {
    final db = await database;
    final seen = <String>{};
    final all = <Backlink>[];
    // The note's aliases are mentions of it too (FR-6.8).
    for (final name in [title, ...await NoteAliases.of(db, noteId)]) {
      for (final m in await mentionsFor(db, noteId, name)) {
        if (seen.add(m.sourceBlockId)) all.add(m);
      }
    }
    return all;
  }

  static Future<List<Backlink>> mentionsFor(
    DatabaseExecutor db,
    String noteId,
    String title,
  ) async {
    if (title.trim().isEmpty) return [];
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('SELECT block_id FROM block_content WHERE instr(lower(content), lower(?)) > 0')}
      SELECT sb.id AS block_id, bn.note_id AS note_id,
             bc.content AS content, nc.content AS note_title
      FROM block sb
      JOIN block_note bn ON bn.block_id = sb.id
      JOIN block_content bc ON bc.block_id = sb.id
      JOIN block_content nc ON nc.block_id = bn.note_id
      WHERE bn.note_id != ?
        AND sb.type NOT IN ('image', 'document', 'file', 'audio', 'webbookmark')
        AND sb.type NOT IN $verbatimTypesSql
        AND NOT ${NoteTreeSql.isTitle('sb')}
      ORDER BY nc.content COLLATE NOCASE ASC, sb."order" ASC
    ''',
      [title.trim(), noteId],
    );
    return [
      for (final row in rows)
        if (BlockParser.findMentions(
          (row['content'] as String?) ?? '',
          title,
        ).isNotEmpty)
          Backlink(
            sourceNoteId: row['note_id'] as String,
            sourceNoteTitle: (row['note_title'] as String?) ?? '',
            sourceBlockId: row['block_id'] as String,
            content: (row['content'] as String?) ?? '',
          ),
    ];
  }

  /// Links the mentions of [noteTitle] in a block, and tells the open editors.
  ///
  /// With [noteId], the mentions of its aliases are linked too, each written
  /// as it is (`[[Alias]]`); the longest names go first, so that a name
  /// inside a longer one is not linked on its own.
  Future<void> linkMention(
    String blockId,
    String noteTitle, {
    String? noteId,
  }) async {
    final db = await database;
    final text = await db.transaction((txn) async {
      final names = [
        noteTitle,
        if (noteId != null) ...await NoteAliases.of(txn, noteId),
      ]..sort((a, b) => b.length.compareTo(a.length));
      String? last;
      for (final name in names) {
        last = await linkMentionsInBlock(txn, blockId, name) ?? last;
      }
      return last;
    });
    if (text != null) BlockTextEvents.emit(BlockTextChanged(blockId, text));
  }
}
