import 'package:Cephal/models/backlink.dart';
import 'package:Cephal/models/referenced_block.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:sqflite/sqflite.dart';

/// Block references and transclusion (FR-5.10 to FR-5.14). The text of a block
/// is the source of truth: `((block-id))` in it is a reference, and
/// `block_references` is an index rebuilt on every save.
///
/// There is deliberately no foreign key on the target: when the target block is
/// deleted the reference must survive, to be shown as a "deleted block".
class BlockReferenceDatabase {
  BlockReferenceDatabase._privateConstructor();
  static final BlockReferenceDatabase instance =
      BlockReferenceDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Block types a reference can point to: text blocks only.
  static const referenceableTypes = [
    'paragraph',
    'heading1',
    'heading2',
    'heading3',
    'listItem',
    'numberedItem',
    'todoItem',
    'todoDone',
    'quote',
    'code',
  ];

  /// Called by BlockDatabase.onCreate and migrations.
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS block_references (
        source_block_id TEXT NOT NULL,
        target_block_id TEXT NOT NULL,
        PRIMARY KEY (source_block_id, target_block_id),
        FOREIGN KEY (source_block_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_references_target '
      'ON block_references(target_block_id)',
    );
  }

  /// Migration: indexes the references already typed in existing blocks.
  static Future<void> backfill(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      SELECT bc.block_id AS block_id, bc.content AS content
      FROM block_content bc JOIN block b ON b.id = bc.block_id
      WHERE b.type != 'note' AND bc.content LIKE '%((%'
    ''');
    await syncRefs(db, {
      for (final row in rows)
        row['block_id'] as String: BlockParser.extractBlockRefIds(
          (row['content'] as String?) ?? '',
        ),
    });
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Replaces the references of every given block. Pass a transaction to make
  /// it part of the save of the note.
  static Future<void> syncRefs(
    DatabaseExecutor db,
    Map<String, List<String>> targetsByBlock,
  ) async {
    for (final entry in targetsByBlock.entries) {
      await db.delete(
        'block_references',
        where: 'source_block_id = ?',
        whereArgs: [entry.key],
      );
      for (final target in entry.value) {
        await db.insert('block_references', {
          'source_block_id': entry.key,
          'target_block_id': target,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }

  Future<void> updateText(String blockId, String text) async {
    final db = await database;
    await db.transaction((txn) => updateTextIn(txn, blockId, text));
    BlockTextEvents.emit(BlockTextChanged(blockId, text));
  }

  /// Edits the original of a transcluded block (FR-5.12): text, full-text
  /// index, tags, links and references, like a save of that block would.
  static Future<void> updateTextIn(
    DatabaseExecutor db,
    String blockId,
    String text,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'block_content',
      {'content': text, 'updated_at': now},
      where: 'block_id = ?',
      whereArgs: [blockId],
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
      [text, blockId],
    );
    await TagDatabase.syncTags(db, {blockId: BlockParser.extractTags(text)});
    await LinkDatabase.resyncLinks(db, blockId, text);
    await syncRefs(db, {blockId: BlockParser.extractBlockRefIds(text)});
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  Future<ReferencedBlock?> lookup(String blockId) async =>
      lookupIn(await database, blockId);

  /// The block behind a reference, or null when it no longer exists.
  static Future<ReferencedBlock?> lookupIn(
    DatabaseExecutor db,
    String blockId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('?')}
      SELECT b.id AS id, COALESCE(bn.note_id, b.parent_id) AS note_id,
             b.type AS type, bc.content AS content, nc.content AS note_title
      FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      LEFT JOIN block_note bn ON bn.block_id = b.id
      LEFT JOIN block_content nc
             ON nc.block_id = COALESCE(bn.note_id, b.parent_id)
      WHERE b.id = ?
    ''',
      [blockId, blockId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return ReferencedBlock(
      id: row['id'] as String,
      noteId: row['note_id'] as String?,
      noteTitle: (row['note_title'] as String?) ?? '',
      type: row['type'] as String,
      text: (row['content'] as String?) ?? '',
    );
  }

  /// How many blocks reference each of [blockIds] (FR-5.13); ids nobody
  /// references are left out.
  Future<Map<String, int>> countsFor(List<String> blockIds) async {
    if (blockIds.isEmpty) return {};
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT target_block_id AS id, COUNT(*) AS n FROM block_references '
      'WHERE target_block_id IN (${List.filled(blockIds.length, '?').join(',')}) '
      'AND source_block_id != target_block_id GROUP BY target_block_id',
      blockIds,
    );
    return {for (final r in rows) r['id'] as String: r['n'] as int};
  }

  Future<int> countTo(String blockId) async =>
      (await countsFor([blockId]))[blockId] ?? 0;

  /// The text of the blocks nested right under [blockId], in order, and how
  /// many blocks are nested deeper (FR-3.28): a reference shows its block
  /// with its children (nesting design §6).
  Future<({List<String> children, int deeper})> childrenOf(
    String blockId,
  ) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT bc.content AS content FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.parent_id = ? ORDER BY b."order" ASC, b.id ASC
    ''',
      [blockId],
    );
    if (rows.isEmpty) return (children: const <String>[], deeper: 0);
    final all = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
      SELECT COUNT(*) AS n FROM note_blocks
    ''',
      [blockId],
    );
    return (
      children: [for (final r in rows) (r['content'] as String?) ?? ''],
      deeper: (all.first['n'] as int) - rows.length,
    );
  }

  /// The blocks that reference [blockId], with their note (FR-5.13).
  Future<List<Backlink>> referencesTo(String blockId) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('SELECT source_block_id FROM block_references WHERE target_block_id = ?')}
      SELECT sb.id AS block_id, COALESCE(bn.note_id, sb.parent_id) AS note_id,
             bc.content AS content, nc.content AS note_title
      FROM block_references r
      JOIN block sb ON sb.id = r.source_block_id
      JOIN block_content bc ON bc.block_id = sb.id
      LEFT JOIN block_note bn ON bn.block_id = sb.id
      LEFT JOIN block_content nc
             ON nc.block_id = COALESCE(bn.note_id, sb.parent_id)
      WHERE r.target_block_id = ? AND r.source_block_id != r.target_block_id
      ORDER BY nc.content COLLATE NOCASE ASC, sb."order" ASC
    ''',
      [blockId, blockId],
    );
    return [
      for (final row in rows)
        Backlink(
          sourceNoteId:
              (row['note_id'] as String?) ?? row['block_id'] as String,
          sourceNoteTitle: (row['note_title'] as String?) ?? '',
          sourceBlockId: row['block_id'] as String,
          content: (row['content'] as String?) ?? '',
        ),
    ];
  }

  /// How many references would break if [rootId] and everything under it were
  /// deleted (FR-5.14): references to a block of the subtree that come from
  /// outside it.
  Future<int> countIntoSubtree(String rootId) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE subtree(id) AS (
        SELECT ? UNION ALL
        SELECT b.id FROM block b JOIN subtree s ON b.parent_id = s.id
      )
      SELECT COUNT(*) AS n FROM block_references r
      WHERE r.target_block_id IN (SELECT id FROM subtree)
        AND r.source_block_id NOT IN (SELECT id FROM subtree)
    ''',
      [rootId],
    );
    return rows.first['n'] as int;
  }

  /// Blocks matching [query] that a reference can point to (FR-5.10): text
  /// blocks, never a note title (the first top-level block of a note) nor a
  /// reference.
  Future<List<SearchResult>> searchReferenceable(
    String query, {
    String? excludeBlockId,
    int limit = 8,
  }) async {
    final found = await BlockContentDatabase.instance.searchBlocks(query);
    final candidates = [
      for (final r in found)
        if (r.blockId != excludeBlockId &&
            BlockParser.wholeBlockRef(r.content) == null)
          r,
    ];
    if (candidates.isEmpty) return [];

    final db = await database;
    final ids = [for (final r in candidates) r.blockId];
    final ok = await db.rawQuery(
      '''
      SELECT b.id AS id FROM block b
      WHERE b.id IN (${List.filled(ids.length, '?').join(',')})
        AND b.type IN (${List.filled(referenceableTypes.length, '?').join(',')})
        AND NOT ${NoteTreeSql.isTitle('b')}
    ''',
      [...ids, ...referenceableTypes],
    );
    final allowed = {for (final r in ok) r['id'] as String};
    return [
      for (final r in candidates)
        if (allowed.contains(r.blockId)) r,
    ].take(limit).toList();
  }
}
