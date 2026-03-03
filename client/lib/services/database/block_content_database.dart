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
      'blocks',
      where: 'id = ?',
      whereArgs: [blockContent.id],
    );
    if (exists.isEmpty) {
      await insertBlockContent(blockContent, block, txn: txn);
    } else {
      await updateBlockContent(blockContent, block, txn: txn);
      // Update FTS
      await db.update(
        'blocks_content_fts',
        {'content': block.content},
        where: 'rowid = ?',
        whereArgs: [block.id],
      );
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

  Future<void> deleteBlockContent(
    String blockContentId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;

    await db.delete(
      'blocks_content',
      where: 'id = ?',
      whereArgs: [blockContentId],
    );
    await db.delete(
      'blocks_content_fts',
      where: 'rowid = ?',
      whereArgs: [blockContentId],
    );
  }
}
