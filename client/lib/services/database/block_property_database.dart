import 'package:client/models/block.dart';
import 'package:client/models/block_property.dart';
import 'package:client/services/database/block_database.dart';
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
      CREATE TABLE block_property (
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
        key: row['content'] as String,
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
      'blocks_property',
      where: 'id = ?',
      whereArgs: [blockPropertyId],
    );
  }
}
