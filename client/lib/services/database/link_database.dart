import 'package:Cephal/models/backlink.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/utils/block_parser.dart';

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
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Same as [syncLinksForBlock] for many blocks in a single transaction, so
  /// saving a long note costs one commit instead of one per block.
  Future<void> syncLinksForBlocks(
    Map<String, List<String>> targetNoteIdsByBlock,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final entry in targetNoteIdsByBlock.entries) {
        await txn.delete(
          'links',
          where: 'source_block_id = ?',
          whereArgs: [entry.key],
        );
        for (final targetId in entry.value) {
          await txn.insert('links', {
            'id': IdFactory.generate(),
            'source_block_id': entry.key,
            'target_note_id': targetId,
            'created_at': now,
          });
        }
      }
    });
  }

  /// Replaces all outgoing links from [sourceBlockId] with [targetNoteIds].
  /// Pass an empty list to clear all links from that block.
  Future<void> syncLinksForBlock(
    String sourceBlockId,
    List<String> targetNoteIds,
  ) async {
    final db = await database;
    await db.delete(
      'links',
      where: 'source_block_id = ?',
      whereArgs: [sourceBlockId],
    );
    for (final targetId in targetNoteIds) {
      await db.insert('links', {
        'id': IdFactory.generate(),
        'source_block_id': sourceBlockId,
        'target_note_id': targetId,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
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
      final after = BlockParser.renameLink(before, oldTitle, newTitle);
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
      await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
        blockId,
      ]);
      await db.rawInsert(
        'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
        [after, blockId],
      );
      changed.add(blockId);
    }
    return changed;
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
      SELECT sb.id AS block_id, sb.parent_id AS note_id,
             bc.content AS content, nc.content AS note_title
      FROM links l
      JOIN block sb ON sb.id = l.source_block_id
      JOIN block nb ON nb.id = sb.parent_id AND nb.type = 'note'
      JOIN block_content bc ON bc.block_id = sb.id
      JOIN block_content nc ON nc.block_id = nb.id
      WHERE l.target_note_id = ? AND sb.parent_id != ?
      ORDER BY nc.content COLLATE NOCASE ASC, sb."order" ASC
    ''',
      [noteId, noteId],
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
}
