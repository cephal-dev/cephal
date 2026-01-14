import 'package:client/models/folder.dart';
import 'package:client/services/database/note_database.dart';
import 'package:sqflite/sqflite.dart';

class FolderDatabase {
  // Singleton
  FolderDatabase._privateConstructor();
  static final FolderDatabase instance = FolderDatabase._privateConstructor();

  Future<Database> get database async => NoteDatabase.instance.database;

  /// Called by NoteDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    // Blocks table
    await db.execute('''
      CREATE TABLE folders(
        id TEXT PRIMARY KEY,
        name TEXT,
        parent_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    // Optional FTS5 table for block content
    await db.execute('''
      CREATE VIRTUAL TABLE folder_fts USING fts5(name, content='folders', content_rowid='id');
    ''');
  }

  Future<void> insertFolder(Folder folder, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.insert('folders', {
      'id': folder.id,
      'name': folder.name,
      'parent_id': folder.parentId,
      'created_at': folder.createdAt.millisecondsSinceEpoch,
      'updated_at': folder.updatedAt.millisecondsSinceEpoch,
    });
  }

  Future<void> updateFolder(Folder folder, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.update(
      'folders',
      {
        'name': folder.name,
        'parent_id': folder.parentId,
        'updated_at': folder.updatedAt,
      },
      where: 'id = ?',
      whereArgs: [folder.id],
    );
  }

  Future<void> upsertFolder(Folder folder, {Transaction? txn}) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'folders',
      where: 'id = ?',
      whereArgs: [folder.id],
    );
    if (exists.isEmpty) {
      await insertFolder(folder, txn: txn);
    } else {
      await updateFolder(folder, txn: txn);
    }
  }

  Future<void> deleteFolder(String folderId, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.delete('folders', where: 'id = ?', whereArgs: [folderId]);
  }

  Future<Folder?> getFolderById(String id, {Transaction? txn}) async {
    final db = txn ?? await database;
    final folderResult = await db.query(
      'folders',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (folderResult.isEmpty) return null;

    final row = folderResult.first;
    return Folder(
      id: row['id'] as String,
      name: row['name'] as String,
      parentId: row['parent_id'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    );
  }

  Future<List<Folder>> listFolders(
    Database db, {
    Transaction? txn,
    bool orderByUpdated = true,
  }) async {
    final db = txn ?? await database;
    final folderResults = await db.query(
      'folders',
      orderBy: orderByUpdated ? 'updated_at DESC' : null,
    );

    List<Folder> folders = [];
    for (var row in folderResults) {
      folders.add(
        Folder(
          id: row['id'] as String,
          name: row['name'] as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row['updated_at'] as int,
          ),
        ),
      );
    }
    return folders;
  }
}
