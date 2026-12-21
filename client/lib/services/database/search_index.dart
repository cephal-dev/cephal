import 'dart:math';

import 'package:sqflite/sqflite.dart';

/// The full-text index of the blocks (FR-7.1): the only place that writes it.
///
/// FTS5 finds a row by its rowid or by its words, never by another column:
/// `WHERE block_id = ?` reads the whole index, which made each block saved
/// slower as the workspace grew. `search_index_row` gives every block the
/// rowid of its entry, so an entry is replaced or removed directly.
class SearchIndex {
  SearchIndex._();

  static const table = 'block_content_fts';
  static const _rows = 'search_index_row';

  /// Blocks written or removed by one statement, two parameters each.
  static const _chunk = 450;

  static Future<void> onCreate(DatabaseExecutor db) async {
    try {
      await db.execute(
        'CREATE VIRTUAL TABLE IF NOT EXISTS $table '
        'USING fts5(content, block_id UNINDEXED)',
      );
    } catch (_) {
      await db.execute(
        'CREATE VIRTUAL TABLE IF NOT EXISTS $table '
        'USING fts4(content, block_id)',
      );
    }
    await _createRows(db);
  }

  static Future<void> _createRows(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS $_rows '
    '(id INTEGER PRIMARY KEY, block_id TEXT NOT NULL UNIQUE)',
  );

  /// Migration: notes the rowid of the entries already there. A block with
  /// several entries keeps the last one.
  static Future<void> upgradeTo16(DatabaseExecutor db) async {
    await _createRows(db);
    await db.execute(
      'INSERT INTO $_rows (id, block_id) '
      'SELECT MAX(rowid), block_id FROM $table '
      'WHERE block_id IS NOT NULL GROUP BY block_id',
    );
    await db.execute(
      'DELETE FROM $table WHERE rowid NOT IN (SELECT id FROM $_rows)',
    );
  }

  /// Makes [blockId] found by the words of [text], and by no others.
  static Future<void> set(DatabaseExecutor db, String blockId, String text) =>
      setAll(db, {blockId: text});

  /// [set] for many blocks at once.
  static Future<void> setAll(
    DatabaseExecutor db,
    Map<String, String> textByBlock,
  ) async {
    for (final ids in _chunks(textByBlock.keys)) {
      await db.rawInsert(
        'INSERT OR IGNORE INTO $_rows (block_id) VALUES '
        '${List.filled(ids.length, '(?)').join(', ')}',
        ids,
      );
      await db.rawInsert(
        'WITH entry(block_id, content) AS (VALUES '
        '${List.filled(ids.length, '(?, ?)').join(', ')}) '
        'INSERT OR REPLACE INTO $table (rowid, content, block_id) '
        'SELECT r.id, e.content, e.block_id '
        'FROM entry e CROSS JOIN $_rows r ON r.block_id = e.block_id',
        [
          for (final id in ids) ...[id, textByBlock[id]],
        ],
      );
    }
  }

  /// Takes the entries of [blockIds] out of the index.
  static Future<void> remove(
    DatabaseExecutor db,
    Iterable<String> blockIds,
  ) async {
    for (final ids in _chunks(blockIds)) {
      final marks = List.filled(ids.length, '?').join(', ');
      await db.rawDelete(
        'DELETE FROM $table WHERE rowid IN '
        '(SELECT id FROM $_rows WHERE block_id IN ($marks))',
        ids,
      );
      await db.rawDelete('DELETE FROM $_rows WHERE block_id IN ($marks)', ids);
    }
  }

  /// What an image, PDF or file is found by: the name the user gave it
  /// (#251), then the text read in it. Its content, a file reference, is
  /// useless to search.
  static String attachmentText({String? name, String? extracted}) => [
    for (final text in [name, extracted])
      if (text != null && text.isNotEmpty) text,
  ].join(' ');

  static Iterable<List<String>> _chunks(Iterable<String> ids) sync* {
    final all = ids.toList();
    for (var i = 0; i < all.length; i += _chunk) {
      yield all.sublist(i, min(i + _chunk, all.length));
    }
  }
}
