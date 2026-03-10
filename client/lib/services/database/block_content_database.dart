import 'package:client/models/block.dart';
import 'package:client/models/block_content.dart';
import 'package:client/services/database/block_database.dart';
import 'package:sqflite/sqflite.dart';

class BlockContentDatabase {
  // Singleton
  BlockContentDatabase._privateConstructor();
  static final BlockContentDatabase instance =
      BlockContentDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    // Blocks table
    await db.execute('''
      CREATE TABLE block_content (
        id TEXT PRIMARY KEY,
        block_id TEXT NOT NULL,
        content TEXT DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(block_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');

    // Optional FTS5 table for block content
    await db.execute('''
      CREATE VIRTUAL TABLE blocks_content_fts USING fts5(content, content='blocks', content_rowid='id');
    ''');
  }

  Future<void> insertBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.insert('block_content', {
      'id': blockContent.id,
      'block_id': block.id,
      'content': blockContent.content,
      'created_at': blockContent.createdAt.millisecondsSinceEpoch,
      'updated_at': blockContent.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.update(
      'block_content',
      {
        'content': blockContent.content,
        'block_id': block.id,
        'updated_at': blockContent.updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [blockContent.id],
    );
  }

  Future<void> upsertBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'block_content',
      where: 'id = ?',
      whereArgs: [blockContent.id],
    );
    if (exists.isEmpty) {
      await insertBlockContent(blockContent, block, txn: txn);
    } else {
      await updateBlockContent(blockContent, block, txn: txn);
    }
  }

  Future<BlockContent> selectBlockContent(
    String blockId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final result = await db.query(
      'block_content',
      where: 'block_id = ?',
      whereArgs: [blockId],
    );

    return BlockContent(
      id: result[0]['id'] as String,
      blockId: result[0]['block_id'] as String,
      content: result[0]['content'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        result[0]['created_at'] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        result[0]['updated_at'] as int,
      ),
    );
  }

  Future<List<BlockContent>> selectListBlockContent(
    List<Block> blocks, {
    Transaction? txn,
  }) async {
    if (blocks.isEmpty) return [];

    final db = txn ?? await database;

    // Extract all block IDs
    final blockIds = blocks.map((b) => b.id).toList();

    // Create placeholders (?, ?, ?, ...)
    final placeholders = List.filled(blockIds.length, '?').join(',');

    // Query once using WHERE IN
    final result = await db.query(
      'block_content',
      where: 'block_id IN ($placeholders)',
      whereArgs: blockIds,
    );

    // Map results
    return result.map((row) {
      return BlockContent(
        id: row['id'] as String,
        blockId: row['block_id'] as String,
        content: row['content'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  Future<void> deleteBlockContent(
    String blockContentId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;

    await db.delete(
      'block_content',
      where: 'id = ?',
      whereArgs: [blockContentId],
    );
    await db.delete(
      'block_content_fts',
      where: 'rowid = ?',
      whereArgs: [blockContentId],
    );
  }
}
