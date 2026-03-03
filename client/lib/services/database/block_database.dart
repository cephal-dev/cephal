import 'package:client/models/block.dart';
import 'package:client/services/database/note_database.dart';
import 'package:sqflite/sqflite.dart';

class BlockDatabase {
  // Singleton
  BlockDatabase._privateConstructor();
  static final BlockDatabase instance = BlockDatabase._privateConstructor();

  Future<Database> get database async => NoteDatabase.instance.database;

  /// Called by NoteDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    // Blocks table
    await db.execute('''
      CREATE TABLE block (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL,
        content TEXT DEFAULT '',
        type TEXT DEFAULT 'paragraph',
        "order" INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(note_id) REFERENCES notes(id) ON DELETE CASCADE
      )
    ''');

    // Optional FTS5 table for block content
    await db.execute('''
      CREATE VIRTUAL TABLE blocks_fts USING fts5(content, content='blocks', content_rowid='id');
    ''');
  }

  Future<void> insertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.insert('blocks', {
      'id': block.id,
      'parent_id': block.parentId,
      'content': block.content,
      'type': block.type.toString(),
      'order': block.order,
      'created_at': block.createdAt.millisecondsSinceEpoch,
      'updated_at': block.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    /*
    // Optionally update FTS
    await db.insert('blocks_fts', {
      'rowid': block.id,
      'content': block.content,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
*/
  }

  Future<void> upsertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'blocks',
      where: 'id = ?',
      whereArgs: [block.id],
    );
    if (exists.isEmpty) {
      await insertBlock(block, txn: txn);
    } else {
      await db.update(
        'blocks',
        {
          'content': block.content,
          'type': block.type.toString(),
          'order': block.order,
          'parent_id': block.parentId,
          'updated_at': block.updatedAt.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [block.id],
      );

      // Update FTS
      await db.update(
        'blocks_fts',
        {'content': block.content},
        where: 'rowid = ?',
        whereArgs: [block.id],
      );
    }
  }

  Future<void> deleteBlock(String blockId) async {
    final db = await database;
    await db.delete('blocks', where: 'id = ?', whereArgs: [blockId]);
    await db.delete('blocks_fts', where: 'rowid = ?', whereArgs: [blockId]);
  }

  Future<List<Block>> getBlocksByNoteId(String noteId) async {
    final db = await database;
    final result = await db.query(
      'blocks',
      where: 'note_id = ?',
      whereArgs: [noteId],
      orderBy: '"order" ASC',
    );

    return result.map((row) {
      return Block(
        id: row['id'] as String,
        parentId: row['parent_id'] as String,
        content: row['content'] as String,
        type: BlockType.values.firstWhere(
          (e) => e.toString() == row['type'],
          orElse: () => BlockType.paragraph,
        ),
        order: row['order'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }
}
