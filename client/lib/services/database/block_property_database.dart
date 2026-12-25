import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_property.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/factories/id_factory.dart';

import 'package:sqflite/sqflite.dart';

class BlockPropertyDatabase {
  BlockPropertyDatabase._privateConstructor();
  static final BlockPropertyDatabase instance =
      BlockPropertyDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    // Blocks table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS block_property (
        id TEXT PRIMARY KEY,
        block_id TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(block_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');
  }

  /// Property keys used by the app.
  static const keySystem = 'system'; // e.g. 'inbox' on the Inbox folder
  static const keyExtractedText = 'extracted_text'; // OCR / PDF text
  static const keyPinned = 'pinned'; // place in the pinned section (FR-4.10)
  static const keyDaily = 'daily'; // the day of a daily note, 2026-11-24
  static const keyAliases = 'aliases'; // JSON list of a note's other names
  static const keyCollapsed = 'collapsed'; // '1' on a folded block (FR-3.29)
  static const keyBoard = 'board_layout'; // order of a board (FR-8.8)
  static const keyTodoView = 'todo_view'; // ticked to-dos of a note (FR-3.32)
  /// On a media block whose file this device read and found no text in
  /// (a photo with no words): not tried again. Not synced: another device
  /// may read more (#191).
  static const keyTextChecked = 'text_checked';

  /// On an image, PDF, file or audio block: the name the user gave it
  /// (#251), shown instead of its stored file's. The file keeps its name on
  /// disk: sync, the trash and the backup find it by its reference.
  static const keyFileName = '_name';

  /// On an image in a note: the share of the text's width it is drawn at, in
  /// percent (FR-3.33). Without it, the full width.
  static const keyImageWidth = '_width';

  /// Keys the app sets itself: not shown or edited in the property panel.
  static const internalKeys = {
    keySystem,
    keyExtractedText,
    keyPinned,
    keyDaily,
    keyAliases,
    keyCollapsed,
    keyBoard,
    keyTodoView,
    keyTextChecked,
  };

  /// The start of every internal key added since sync design §7.7: a later
  /// version's internal key is hidden by an older one, which does not know
  /// it by name.
  static const internalPrefix = '_';

  /// Whether [key] is the app's own (any case): one of [internalKeys], or
  /// one starting with [internalPrefix]. Not shown or edited in the
  /// property panel, not a filter, a query or a calendar date.
  static bool isInternal(String key) =>
      key.startsWith(internalPrefix) ||
      internalKeys.contains(key.toLowerCase());

  /// Sets [key] on [blockId], replacing any previous value.
  static Future<void> setValue(
    DatabaseExecutor db,
    String blockId,
    String key,
    String value,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = await db.update(
      'block_property',
      {'value': value, 'updated_at': now},
      where: 'block_id = ? AND key = ?',
      whereArgs: [blockId, key],
    );
    if (updated > 0) return;
    await db.insert('block_property', {
      'id': IdFactory.generate(),
      'block_id': blockId,
      'key': key,
      'value': value,
      'created_at': now,
      'updated_at': now,
    });
  }

  static Future<String?> getValue(
    DatabaseExecutor db,
    String blockId,
    String key,
  ) async {
    final rows = await db.query(
      'block_property',
      columns: ['value'],
      where: 'block_id = ? AND key = ?',
      whereArgs: [blockId, key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  /// Removes [key] from [blockId].
  static Future<void> deleteValue(
    DatabaseExecutor db,
    String blockId,
    String key,
  ) => db.delete(
    'block_property',
    where: 'block_id = ? AND key = ?',
    whereArgs: [blockId, key],
  );

  /// The properties of [blockId] the user gave it (FR-2.9), by key; the keys
  /// the app sets itself are left out.
  static Future<Map<String, String>> userValues(
    DatabaseExecutor db,
    String blockId,
  ) async {
    final rows = await db.query(
      'block_property',
      columns: ['key', 'value'],
      where: 'block_id = ?',
      whereArgs: [blockId],
      orderBy: 'key COLLATE NOCASE',
    );
    return {
      for (final r in rows)
        if (!isInternal(r['key'] as String))
          r['key'] as String: r['value'] as String,
    };
  }

  /// The id of a block that has [key] = [value], or null.
  static Future<String?> findBlockWith(
    DatabaseExecutor db,
    String key,
    String value,
  ) async {
    final rows = await db.query(
      'block_property',
      columns: ['block_id'],
      where: 'key = ? AND value = ?',
      whereArgs: [key, value],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['block_id'] as String;
  }

  Future<void> insertBlockProperty(
    BlockProperty blockProperty,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.insert('block_property', {
      'id': blockProperty.id,
      'block_id': block.id,
      'key': blockProperty.key,
      'value': blockProperty.value,
      'created_at': blockProperty.createdAt.millisecondsSinceEpoch,
      'updated_at': blockProperty.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateBlockProperty(
    BlockProperty blockProperty,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.update(
      'block_property',
      {
        'key': blockProperty.key,
        'value': blockProperty.value,
        'block_id': block.id,
        'updated_at': blockProperty.updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [blockProperty.id],
    );
  }

  Future<void> upsertBlockProperty(
    BlockProperty blockProperty,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'block_property',
      where: 'id = ?',
      whereArgs: [blockProperty.id],
    );
    if (exists.isEmpty) {
      await insertBlockProperty(blockProperty, block, txn: txn);
    } else {
      await updateBlockProperty(blockProperty, block, txn: txn);
    }
  }

  Future<List<BlockProperty>> selectBlockProperty(
    String blockId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final result = await db.query(
      'block_property',
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    return result.map((row) {
      return BlockProperty(
        id: row['id'] as String,
        blockId: row['block_id'] as String,
        key: row['key'] as String,
        value: row['value'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  Future<void> deleteBlockProperty(
    String blockPropertyId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;

    await db.delete(
      'block_property',
      where: 'id = ?',
      whereArgs: [blockPropertyId],
    );
  }
}
