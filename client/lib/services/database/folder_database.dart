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
      CREATE TABLE folder(
        id TEXT PRIMARY KEY,
        name TEXT,
        parent_id TEXT;
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
      )
    ''');

    // Optional FTS5 table for block content
    await db.execute('''
      CREATE VIRTUAL TABLE folder_fts USING fts5(name, content='folders', content_rowid='id');
    ''');
  }
/*
  Future<List<Folder>> listFolders(Database db) async {
    
  }
  */
}
