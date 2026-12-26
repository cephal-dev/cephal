import 'dart:math';

import 'package:Cephal/utils/block_parser.dart';
import 'package:sqflite/sqflite.dart';

/// The full-text index of the blocks (FR-7.1): the only place that writes it.
///
/// FTS5 finds a row by its rowid or by its words, never by another column:
/// `WHERE block_id = ?` reads the whole index, which made each block saved
/// slower as the workspace grew. `search_index_row` gives every block the
/// rowid of its entry, so an entry is replaced or removed directly, and how
/// much a match in it counts ([weightOf]): the ranking then reads a number,
/// not a block, for each of the thousands of matches of a common word.
class SearchIndex {
  SearchIndex._();

  static const table = 'block_content_fts';
  static const _rows = 'search_index_row';

  /// How much a match counts by the type of its block, [type] being an SQL
  /// expression: a word in a title before the same one in a paragraph.
  static String weightOf(String type) => '''
CASE $type
  WHEN 'note' THEN 5.0
  WHEN 'heading1' THEN 4.0
  WHEN 'heading2' THEN 3.0
  WHEN 'heading3' THEN 2.5
  WHEN 'listItem' THEN 1.5
  WHEN 'numberedItem' THEN 1.5
  ELSE 1.0
END''';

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

  static Future<void> _createRows(DatabaseExecutor db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS $_rows '
      '(id INTEGER PRIMARY KEY, block_id TEXT NOT NULL UNIQUE, '
      'weight REAL NOT NULL DEFAULT 1)',
    );
    await _createTriggers(db);
  }

  /// A block made a heading, or written after its entry, changes its weight,
  /// whoever writes it.
  static Future<void> _createTriggers(DatabaseExecutor db) async {
    for (final (name, change) in [
      ('search_weight_insert', 'INSERT ON block'),
      ('search_weight_type', 'UPDATE OF type ON block'),
    ]) {
      await db.execute(
        'CREATE TRIGGER IF NOT EXISTS $name AFTER $change BEGIN '
        'UPDATE $_rows SET weight = ${weightOf('NEW.type')} '
        'WHERE block_id = NEW.id; END',
      );
    }
  }

  /// Migration: the weight of each entry.
  static Future<void> upgradeTo17(DatabaseExecutor db) async {
    await db.execute(
      'ALTER TABLE $_rows ADD COLUMN weight REAL NOT NULL DEFAULT 1',
    );
    await _weigh(db);
    await _createTriggers(db);
  }

  /// Sets the weight of the entries [where] keeps, from their blocks.
  static Future<void> _weigh(
    DatabaseExecutor db, {
    String where = '',
    List<Object?> args = const [],
  }) => db.rawUpdate(
    'UPDATE $_rows SET weight = COALESCE((SELECT ${weightOf('b.type')} '
    'FROM block b WHERE b.id = $_rows.block_id), 1) $where',
    args,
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
    await _weigh(db);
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
      // Those just added; the triggers keep the others right.
      await _weigh(
        db,
        where: 'WHERE block_id IN (${List.filled(ids.length, '?').join(', ')})',
        args: ids,
      );
      await db.rawInsert(
        'WITH entry(block_id, content) AS (VALUES '
        '${List.filled(ids.length, '(?, ?)').join(', ')}) '
        'INSERT OR REPLACE INTO $table (rowid, content, block_id) '
        'SELECT r.id, e.content, e.block_id '
        'FROM entry e CROSS JOIN $_rows r ON r.block_id = e.block_id',
        [
          // FTS4, on an Android without FTS5, would take the invisible
          // character for the first letter of the word after it.
          for (final id in ids) ...[
            id,
            textByBlock[id]!.replaceAll(BlockParser.tagBreak, ''),
          ],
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
