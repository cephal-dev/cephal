import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'editor.dart';

import 'package:client/models/note.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Database _database;
  List<Map<String, dynamic>> _notes = [];
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _initDatabase();
  }

  Future<void> _initDatabase() async {
    _database = await openDatabase(
      join(await getDatabasesPath(), 'notes_database.db'),
      onCreate: (db, version) {
        return db.execute(
          'CREATE TABLE notes('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'title TEXT, '
          'content TEXT, '
          'created_at TEXT DEFAULT CURRENT_TIMESTAMP, '
          'updated_at TEXT DEFAULT CURRENT_TIMESTAMP, '
          'is_sync INT DEFAULT 0);',
        );
      },
      version: 1,
    );
    _loadNotes();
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

  Future<Note?> _loadNote(int id) async {
    final List<Map<String, dynamic>> result = await _database.rawQuery(
      'SELECT * FROM notes WHERE id = ?',
      [id],
    );
    if (result.isNotEmpty) {
      final map = result.first;
      return Note()
        ..id = map['id'] as int?
        ..title = map['title'] as String?
        ..content = map['content'] as String?;
    }
    return null;
  }

  Future<void> _searchNotes(String query) async {
    if (query.isEmpty) {
      _loadNotes();
      return;
    }

    final List<Map<String, dynamic>> notes = await _database.rawQuery(
      'SELECT * FROM notes WHERE title LIKE ? OR content LIKE ?',
      ['%$query%', '%$query%'],
    );
    setState(() {
      _notes = notes;
      _searchQuery = query;
    });
  }

  Future<void> _addNote(String title, String content) async {
    await _database.insert('notes', {
      'title': title,
      'content': content,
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
        'content': content,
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

  void _navigateToEditor(context, {Map<String, dynamic>? note}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => Editor(
              onSave: (title, content, is_sync) {
                if (title == "") {
                  if (content == "") {
                    return;
                  }
                }
                if (note != null) {
                  _updateNote(note['id'], title, content, is_sync);
                } else {
                  _addNote(title, content);
                }
              },
              initialTitle: note?['title'] as String? ?? '',
              initialContent: note?['content'] as String? ?? '',
              initialSyncStatus: note?['is_sync'] as int? ?? 0,
            ),
      ),
    );
  }

  // static const _actionTitles = ['New Note', 'New Folder'];

  // void _showAction(BuildContext context, int index) {
  //   showDialog<void>(
  //     context: context,
  //     builder: (context) {
  //       return AlertDialog(
  //         content: Text(_actionTitles[index]),
  //         actions: [
  //           TextButton(
  //             onPressed: () => Navigator.of(context).pop(),
  //             child: const Text('CLOSE'),
  //           ),
  //         ],
  //       );
  //     },
  //   );
  // }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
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
        itemCount: _notes.length,
        itemBuilder: (context, index) {
          final note = _notes[index];
          final updatedAt = DateTime.parse(note['updated_at'] as String);
          final formattedDate =
              "${updatedAt.day}/${updatedAt.month}/${updatedAt.year}";
          final isSync = note['is_sync'] == 1;
          return ListTile(
            title: Text(note['title'] as String),
            subtitle: Text("Updated: $formattedDate"),
            onTap: () => _navigateToEditor(context, note: note),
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
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _navigateToEditor(context),
        tooltip: 'Add Note',
        child: const Icon(Icons.add),
      ),
      // floatingActionButton: ExpandableFab(
      //   distance: 112,
      //   children: [
      //     ActionButton(
      //       onPressed: () => _showAction(context, 0),
      //       icon: const Icon(Icons.add),
      //     ),
      //     ActionButton(
      //       onPressed: () => _showAction(context, 1),
      //       icon: const Icon(Icons.folder),
      //     ),
      //   ],
      // ),
    );
  }
}
