import 'package:Cephal/models/tag.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:sqflite/sqflite.dart';

/// Tags (FR-6.x). A tag is attached to the **block** whose text contains it
/// and is aggregated onto the **note** that contains that block. The source of
/// truth is the block text; `block_tags` is an index rebuilt on every save.
class TagDatabase {
  TagDatabase._privateConstructor();
  static final TagDatabase instance = TagDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase.onCreate and migrations.
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS block_tags (
        block_id TEXT NOT NULL,
        tag TEXT NOT NULL,
        PRIMARY KEY (block_id, tag),
        FOREIGN KEY (block_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_tags_tag ON block_tags(tag)',
    );
  }

  /// Migration: indexes the tags already present in existing blocks. The note
  /// block itself is skipped: its title is also the first child block.
  static Future<void> backfill(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      SELECT bc.block_id AS block_id, bc.content AS content
      FROM block_content bc JOIN block b ON b.id = bc.block_id
      WHERE b.type != 'note' AND bc.content LIKE '%#%'
    ''');
    await syncTags(db, {
      for (final row in rows)
        row['block_id'] as String: BlockParser.extractTags(
          (row['content'] as String?) ?? '',
        ),
    });
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Replaces the tags of every given block. Pass a transaction to make it part
  /// of the save of the note.
  static Future<void> syncTags(
    DatabaseExecutor db,
    Map<String, List<String>> tagsByBlock,
  ) async {
    for (final entry in tagsByBlock.entries) {
      await db.delete(
        'block_tags',
        where: 'block_id = ?',
        whereArgs: [entry.key],
      );
      for (final tag in entry.value) {
        await db.insert('block_tags', {
          'block_id': entry.key,
          'tag': tag,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }

  /// Renames [oldTag] (and nested tags) everywhere (FR-6.6): block text,
  /// full-text index and tag index. Returns the number of blocks changed.
  Future<int> renameTag(String oldTag, String newTag) async {
    final db = await database;
    return db.transaction(
      (txn) => rewriteTag(
        txn,
        oldTag.toLowerCase(),
        (text) => BlockParser.renameTag(text, oldTag, newTag),
      ),
    );
  }

  /// Removes [tag] (and nested tags) from all blocks, keeping the words as
  /// plain text (FR-6.6). Returns the number of blocks changed.
  Future<int> deleteTag(String tag) async {
    final db = await database;
    return db.transaction(
      (txn) => rewriteTag(
        txn,
        tag.toLowerCase(),
        (text) => BlockParser.removeTag(text, tag),
      ),
    );
  }

  static Future<int> rewriteTag(
    DatabaseExecutor db,
    String tag,
    String Function(String text) rewrite,
  ) async {
    final rows = await db.rawQuery(
      '''
      SELECT bc.id AS content_id, bc.block_id AS block_id,
             bc.content AS content, b.type AS type
      FROM block_content bc JOIN block b ON b.id = bc.block_id
      WHERE bc.block_id IN (
              SELECT block_id FROM block_tags
              WHERE tag = ? OR tag LIKE ? ESCAPE '\\')
         OR (b.type = 'note' AND bc.content LIKE '%#%')
    ''',
      [tag, '${_escapeLike(tag)}/%'],
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = 0;
    for (final row in rows) {
      final blockId = row['block_id'] as String;
      final before = (row['content'] as String?) ?? '';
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
      await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
        blockId,
      ]);
      await db.rawInsert(
        'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
        [after, blockId],
      );
      // The note block mirrors its title (first child); it is not indexed.
      if (row['type'] != 'note') {
        await syncTags(db, {blockId: BlockParser.extractTags(after)});
      }
      changed++;
    }
    return changed;
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  Future<List<TagUsage>> getAllTags() async => allTags(await database);

  /// Every tag with its usage, most used first. A parent tag counts the uses of
  /// its children, so `topic` appears even if only `topic/sub` was typed.
  static Future<List<TagUsage>> allTags(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      WITH RECURSIVE ${NoteTreeSql.blockNote('SELECT block_id FROM block_tags')}
      SELECT t.tag AS tag, t.block_id AS block_id,
             COALESCE(bn.note_id, b.parent_id) AS note_id
      FROM block_tags t JOIN block b ON b.id = t.block_id
      LEFT JOIN block_note bn ON bn.block_id = b.id
    ''');

    final blocks = <String, Set<String>>{};
    final notes = <String, Set<String>>{};
    for (final row in rows) {
      final tag = row['tag'] as String;
      final noteId = (row['note_id'] as String?) ?? row['block_id'] as String;
      final parts = tag.split('/');
      for (var i = 1; i <= parts.length; i++) {
        final path = parts.sublist(0, i).join('/');
        (blocks[path] ??= {}).add(row['block_id'] as String);
        (notes[path] ??= {}).add(noteId);
      }
    }

    final usages = [
      for (final tag in blocks.keys)
        TagUsage(
          tag: tag,
          noteCount: notes[tag]!.length,
          blockCount: blocks[tag]!.length,
        ),
    ];
    usages.sort((a, b) {
      final byUse = b.blockCount.compareTo(a.blockCount);
      return byUse != 0 ? byUse : a.tag.compareTo(b.tag);
    });
    return usages;
  }

  /// Autocomplete: existing tags starting with [prefix] (FR-6.1), most used
  /// first, at most [limit].
  Future<List<String>> searchTags(String prefix, {int limit = 8}) async {
    final all = await getAllTags();
    final wanted = prefix.toLowerCase();
    return [
      for (final usage in all)
        if (usage.tag.startsWith(wanted)) usage.tag,
    ].take(limit).toList();
  }

  Future<List<TaggedBlock>> getBlocksForTag(String tag) async =>
      blocksForTag(await database, tag);

  /// Blocks carrying [tag] or a nested tag (FR-6.3, FR-6.4), grouped by note.
  static Future<List<TaggedBlock>> blocksForTag(
    DatabaseExecutor db,
    String tag,
  ) async {
    final wanted = tag.toLowerCase();
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote("SELECT block_id FROM block_tags WHERE tag = ? OR tag LIKE ? ESCAPE '\\'")}
      SELECT DISTINCT b.id AS block_id, bn.note_id AS note_id,
             bc.content AS content, nc.content AS note_title, b."order" AS ord
      FROM block_tags t
      JOIN block b ON b.id = t.block_id
      JOIN block_content bc ON bc.block_id = b.id
      JOIN block_note bn ON bn.block_id = b.id
      JOIN block_content nc ON nc.block_id = bn.note_id
      WHERE (t.tag = ? OR t.tag LIKE ? ESCAPE '\\')
      ORDER BY nc.content COLLATE NOCASE ASC, b."order" ASC
    ''',
      [wanted, '${_escapeLike(wanted)}/%', wanted, '${_escapeLike(wanted)}/%'],
    );
    return [
      for (final row in rows)
        TaggedBlock(
          noteId: row['note_id'] as String,
          noteTitle: (row['note_title'] as String?) ?? '',
          blockId: row['block_id'] as String,
          content: (row['content'] as String?) ?? '',
        ),
    ];
  }

  Future<Set<String>> getNoteIdsForTags(Iterable<String> tags) async =>
      noteIdsForTags(await database, tags);

  /// Ids of the notes that carry **every** tag in [tags] (AND), each tag
  /// matching itself and its nested tags (FR-6.3, FR-6.5). Tags may sit on
  /// different blocks of the note. Empty [tags] gives an empty set.
  static Future<Set<String>> noteIdsForTags(
    DatabaseExecutor db,
    Iterable<String> tags,
  ) async {
    Set<String>? result;
    for (final tag in tags) {
      final wanted = tag.toLowerCase();
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.blockNote("SELECT block_id FROM block_tags WHERE tag = ? OR tag LIKE ? ESCAPE '\\'")}
        SELECT DISTINCT note_id FROM block_note
        ''',
        [wanted, '${_escapeLike(wanted)}/%'],
      );
      final ids = {for (final r in rows) r['note_id'] as String};
      result = result == null ? ids : result.intersection(ids);
      if (result.isEmpty) break;
    }
    return result ?? {};
  }

  static String _escapeLike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}
