import 'package:client/models/note.dart';
import 'package:client/services/database/block_database.dart';
import 'package:client/services/database/folder_database.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class NoteDatabase {
  // Singleton
  NoteDatabase._privateConstructor();
  static final NoteDatabase instance = NoteDatabase._privateConstructor();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), 'pkm_database.db');
    return await openDatabase(path, version: 1, onCreate: _onCreate);
  }

  Future<void> _onCreate(Database db, int version) async {
    // Notes table
    await db.execute('''
      CREATE TABLE notes(
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        folder_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_sync INTEGER DEFAULT 0
      )
    ''');

    // Blocks table delegated to BlockDatabase
    await BlockDatabase.onCreate(db, version);
    // Folders table delegated to FolderDatabase
    await FolderDatabase.onCreate(db, version);
  }

  /// Create a new note with its blocks (transactional)
  Future<void> insertNote(Note note, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.insert('notes', {
      'id': note.id,
      'title': note.title,
      'folder_id': note.folderId,
      'created_at': note.createdAt.millisecondsSinceEpoch,
      'updated_at': note.updatedAt.millisecondsSinceEpoch,
      'is_sync': note.isSync,
    });

    for (var block in note.blocks) {
      await BlockDatabase.instance.insertBlock(block, txn: txn);
    }
  }

  /// Update note and its blocks transactionally
  Future<void> updateNote(Note note, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.update(
      'notes',
      {
        'title': note.title,
        'folder_id': note.folderId,
        'updated_at': note.updatedAt.millisecondsSinceEpoch,
        'is_sync': note.isSync,
      },
      where: 'id = ?',
      whereArgs: [note.id],
    );

    // Update or insert blocks
    for (var block in note.blocks) {
      await BlockDatabase.instance.upsertBlock(block, txn: txn);
    }
  }

  Future<void> upsertNote(Note note) async {
    final db = await database;
    await db.transaction((txn) async {
      final exists = await txn.query(
        'notes',
        where: 'id = ?',
        whereArgs: [note.id],
      );
      if (exists.isEmpty) {
        await insertNote(note, txn: txn);
      } else {
        await updateNote(note, txn: txn);

        /*
        // Update FTS
        await db.update(
          'blocks_fts',
          {'content': block.content},
          where: 'rowid = ?',
          whereArgs: [block.id],
        );
        */
      }
    });
  }

  /// Delete a note (blocks cascade)
  Future<void> deleteNote(String noteId, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.delete('notes', where: 'id = ?', whereArgs: [noteId]);
    // Blocks are deleted via foreign key ON DELETE CASCADE
  }

  /// Fetch a note by id, including blocks
  Future<Note?> getNoteById(String id) async {
    final db = await database;
    final noteResult = await db.query(
      'notes',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (noteResult.isEmpty) return null;

    final row = noteResult.first;
    final blocks = await BlockDatabase.instance.getBlocksByNoteId(id);

    return Note(
      id: row['id'] as String,
      title: row['title'] as String,
      folderId: row['folder_id'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
      isSync: row['is_sync'] as int? ?? 0,
      blocks: blocks,
    );
  }

  /// Fetch all notes, optionally sorted by updated_at
  Future<List<Note>> listNotes({bool orderByUpdated = true}) async {
    final db = await database;
    final notesResult = await db.query(
      'notes',
      // where: 'folder_id IS NULL',
      orderBy: orderByUpdated ? 'updated_at DESC' : null,
    );

    List<Note> notes = [];
    for (var row in notesResult) {
      final blocks = await BlockDatabase.instance.getBlocksByNoteId(
        row['id'] as String,
      );
      notes.add(
        Note(
          id: row['id'] as String,
          title: row['title'] as String,
          folderId: row['folder_id'] as String?,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row['updated_at'] as int,
          ),
          isSync: row['is_sync'] as int? ?? 0,
          blocks: blocks,
        ),
      );
    }
    return notes;
  }
}
