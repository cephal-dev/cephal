import 'dart:io';

import 'package:client/editor/editor.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:client/services/factories/note_factory.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import 'package:client/models/note.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Database _database;
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, dynamic>> _folders = [];
  String searchQuery = '';

  @override
  void initState() {
    super.initState();
    _initDatabase();
  }

  Future<void> _initDatabase() async {
    _database = await openDatabase(
      join(await getDatabasesPath(), 'notes_database.db'),
      onCreate: (db, version) {
        return db
            .execute(
              'CREATE TABLE notes('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'title TEXT, '
              'body TEXT NOT NULL DEFAULT \'\', '
              'created_at INTEGER NOT NULL DEFAULT (strftime(\'%s\',\'now\')),'
              'updated_at INTEGER NOT NULL DEFAULT (strftime(\'%s\',\'now\')), '
              'is_sync INT DEFAULT 0, '
              'folder_id INTEGER);',
            )
            .then((_) {
               final ftsTableSql = Platform.isLinux
              ? '''
                CREATE VIRTUAL TABLE notes_fts
                USING fts5(title, body, content='notes', content_rowid='id')
              '''
              : '''
                CREATE VIRTUAL TABLE notes_fts
                USING fts4(title, body, content='notes')
              ''';
              return db.execute(ftsTableSql);
            })
            .then((_) {
              return db.execute(
                'CREATE TRIGGER notes_ai AFTER INSERT ON notes BEGIN '
                'INSERT INTO notes_fts(rowid, title, body) VALUES (new.id, new.title, new.body);'
                'END;',
              );
            })
            .then((_) {
              return db.execute(
                'CREATE TRIGGER notes_au AFTER UPDATE ON notes BEGIN '
                'INSERT INTO notes_fts(notes_fts, rowid, title, body) VALUES (\'delete\', old.id, old.title, old.body);'
                'INSERT INTO notes_fts(rowid, title, body) VALUES (new.id, new.title, new.body);'
                'END;',
              );
            })
            .then((_) {
              return db.execute(
                'CREATE TRIGGER notes_ad AFTER DELETE ON notes BEGIN '
                'INSERT INTO notes_fts(notes_fts, rowid, title, body) VALUES (\'delete\', old.id, old.title, old.body);'
                'END;',
              );
            })
            .then((_) {
              return db.execute(
                'CREATE TABLE folders('
                'id INTEGER PRIMARY KEY AUTOINCREMENT, '
                'name TEXT, '
                'parent_id INTEGER);',
              );
            });
      },
      version: 1,
    );
    _loadNotes();
    _loadFolders();
  }

  Future<void> _loadNotes() async {
    final List<Map<String, dynamic>> notes = await _database.query(
      'notes',
      orderBy: "updated_at desc",
    );
    setState(() {
      _notes = notes;
    });
  }

  Future<void> _loadFolders() async {
    final List<Map<String, dynamic>> folders = await _database.query(
      'folders',
      orderBy: "name",
    );
    setState(() {
      _folders = folders;
    });
  }

  Future<void> _createFolder(String name, int? parentId) async {
    await _database.insert('folders', {
      'name': name,
      'parent_id': parentId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _loadFolders();
  }

  Future<void> _deleteFolder(int id) async {
    await _database.delete('folders', where: 'id = ?', whereArgs: [id]);
    _loadFolders();
  }

  Future<void> _updateFolder(int id, String name, int? parentId) async {
    await _database.update(
      'folders',
      {'name': name, 'parent_id': parentId},
      where: 'id = ?',
      whereArgs: [id],
    );
    _loadFolders();
  }

  Future<void> _moveNoteToFolder(int noteId, int? folderId) async {
    await _database.update(
      'notes',
      {'folder_id': folderId},
      where: 'id = ?',
      whereArgs: [noteId],
    );
    _loadNotes();
  }
/*
  Future<Note?> _loadNote(int id) async {
    final List<Map<String, dynamic>> result = await _database.rawQuery(
      'SELECT * FROM notes WHERE id = ?',
      [id],
    );
    if (result.isNotEmpty) {
      return Note(
        id: result[0]['id'],
        title: result[0]['title'],
        body: result[0]['body'],
        folder_id: result[0]['folder_id'],
      );
    }
    return null;
  }
*/
  Future<void> _searchNotes(String query) async {
    if (query.isEmpty) {
      _loadNotes();
      return;
    }

    final List<Map<String, dynamic>> notes = await _database.rawQuery(
      'SELECT notes.* FROM notes JOIN notes_fts ON notes.id = notes_fts.rowid WHERE notes_fts MATCH ?',
      ['$query'],
    );
    setState(() {
      _notes = notes;
      searchQuery = query;
    });
  }

  Future<void> _addNote(String title, String content) async {
    await _database.insert('notes', {
      'title': title,
      'body': content,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    _loadNotes();
  }

  Future<void> _updateNote(
    int id,
    String title,
    String content,
    int is_sync,
  ) async {
    await _database.update(
      'notes',
      {
        'title': title,
        'body': content,
        'updated_at': DateTime.now().toIso8601String(),
        'is_sync': is_sync,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    _loadNotes();
  }

  Future<void> _toggleSyncStatus(int id, int currentStatus) async {
    final newStatus = currentStatus == 1 ? 0 : 1;
    await _database.update(
      'notes',
      {'is_sync': newStatus},
      where: 'id = ?',
      whereArgs: [id],
    );
    _loadNotes();
  }

  Future<void> _deleteNote(int id) async {
    await _database.delete('notes', where: 'id = ?', whereArgs: [id]);
    _loadNotes();
  }

Future<void> _navigateToEditor(
  BuildContext context, {
  Map<String, dynamic>? noteRow,
}) async {
  late final Note note;

  if (noteRow == null) {
    // New note
    note = NoteFactory.create();
  } else {
    // Existing note (temporary body → block bridge)
    note = Note(
      id: noteRow['id'].toString(),
      title: noteRow['title'] ?? '',
      folderId: noteRow['folder_id']?.toString(),
      isSync: noteRow['is_sync'] ?? 0,
      createdAt: DateTime.parse(noteRow['created_at']),
      updatedAt: DateTime.parse(noteRow['updated_at']),
      blocks: [
        BlockFactory.create(
          noteId: noteRow['id'].toString(),
          content: noteRow['body'] ?? '',
          order: 0,
        ),
      ],
    );
  }

  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Editor(note: note),
    ),
  );

  // Refresh list after editor closes
  _loadNotes();
}

  void _showCreateFolderDialog(BuildContext context) {
    final TextEditingController _folderNameController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Create Folder'),
          content: TextField(
            controller: _folderNameController,
            decoration: const InputDecoration(hintText: "Enter folder name"),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: const Text('Create'),
              onPressed: () {
                if (_folderNameController.text.isNotEmpty) {
                  _createFolder(_folderNameController.text, null);
                  Navigator.of(context).pop();
                }
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder),
            onPressed: () => _showCreateFolderDialog(context),
            tooltip: 'Create Folder',
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56.0),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search notes...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(25.0)),
                ),
              ),
              onChanged: (query) {
                _searchNotes(query);
              },
            ),
          ),
        ),
      ),
      body: ListView.builder(
        itemCount: _folders.length + _notes.length,
        itemBuilder: (context, index) {
          if (index < _folders.length) {
            final folder = _folders[index];
            return Container(
              color: Colors.grey[200],
              child: ListTile(
                leading: const Icon(Icons.folder),
                title: Text(folder['name'] as String),
                onTap: () {
                  // Handle folder tap, e.g., navigate to folder contents
                },
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => _deleteFolder(folder['id']),
                ),
              ),
            );
          } else {
            final noteIndex = index - _folders.length;
            final note = _notes[noteIndex];
            final updatedAt = DateTime.parse(note['updated_at'] as String);
            final formattedDate =
                "${updatedAt.day}/${updatedAt.month}/${updatedAt.year}";
            final isSync = note['is_sync'] == 1;
            return ListTile(
              title: Text(note['title'] as String),
              subtitle: Text("Updated: $formattedDate"),
              onTap: () => _navigateToEditor(context, noteRow: note),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      isSync ? Icons.sync : Icons.sync_disabled,
                      color: isSync ? Colors.green : Colors.red,
                    ),
                    onPressed:
                        () => _toggleSyncStatus(note['id'], note['is_sync']),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => _deleteNote(note['id']),
                  ),
                ],
              ),
            );
          }
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _navigateToEditor(context),
        tooltip: 'Add Note',
        child: const Icon(Icons.add),
      ),
    );
  }
}
