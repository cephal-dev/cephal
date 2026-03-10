import 'package:client/models/block.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class BlockDatabase {
  // Singleton
  BlockDatabase._privateConstructor();
  static final BlockDatabase instance = BlockDatabase._privateConstructor();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), 'pkm_database.db');
    return await openDatabase(
      path,
      version: 1,
      onCreate: onCreate,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
  }

  /// Called by NoteDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    // Blocks table
    await db.execute('''
      CREATE TABLE block (
        id TEXT PRIMARY KEY,
        parent_id TEXT,
        type TEXT DEFAULT 'paragraph',
        "order" DOUBLE NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await BlockContentDatabase.onCreate(db, version);

    // Optional FTS5 table for block content
    // await db.execute('''
    //   CREATE VIRTUAL TABLE blocks_fts USING fts5(content, content='blocks', content_rowid='id');
    // ''');
  }

  Future<void> insertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.insert('block', {
      'id': block.id,
      'parent_id': block.parentId,
      'type': block.type.name,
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

  Future<void> updateBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.update(
      'block',
      {
        'type': block.type.name,
        'order': block.order,
        'parent_id': block.parentId,
        'updated_at': block.updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [block.id],
    );
  }

  Future<void> upsertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'block',
      where: 'id = ?',
      whereArgs: [block.id],
    );
    if (exists.isEmpty) {
      await insertBlock(block, txn: txn);
    } else {
      await updateBlock(block, txn: txn);
    }
  }

  Future<void> deleteBlock(String blockId) async {
    final db = await database;
    await db.delete('block', where: 'id = ?', whereArgs: [blockId]);
  }

  /// Deletes [blockId] and all its direct children in a single transaction.
  /// block_content rows are removed via ON DELETE CASCADE (foreign_keys = ON).
  Future<void> deleteBlockWithChildren(String blockId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('block', where: 'parent_id = ?', whereArgs: [blockId]);
      await txn.delete('block', where: 'id = ?', whereArgs: [blockId]);
    });
  }

  Future<List<Block>> getBlocksByNoteId(String noteId) async {
    final db = await database;
    final result = await db.query(
      'block',
      where: 'parent_id = ?',
      whereArgs: [noteId],
      orderBy: '"order" ASC',
    );

    return result.map((row) {
      return Block(
        id: row['id'] as String,
        parentId: row['parent_id'] as String,
        type: BlockType.values.firstWhere(
          (e) => e.toString() == row['type'],
          orElse: () => BlockType.paragraph,
        ),
        order: row['order'] as double,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  Future<List<Block>> listRootBlocks() async {
    final db = await database;
    final result = await db.query('block', where: "parent_id IS NULL");
    return result.map((row) {
      return Block(
        id: row['id'] as String,
        parentId: row['parent_id'] as String?,
        type: BlockType.values.byName(row['type'] as String),
        order: row['order'] as double,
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
