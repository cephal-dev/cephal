
import 'package:client/editor/editor.dart';
import 'package:client/models/folder.dart';
import 'package:client/models/note.dart';
import 'package:client/services/database/note_database.dart';
import 'package:client/services/factories/note_factory.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';

import 'package:client/theme/theme_provider.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Database _database;
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, dynamic>> _folders = [];

  @override
  void initState() {
    super.initState();
    _initDatabase();
  }

  Future<void> _initDatabase() async {
    _database = await NoteDatabase.instance.database;
    await _loadNotes();
  }

  Future<void> _loadNotes() async {
    final notes = await NoteDatabase.instance.listNotes();
    setState(() => _notes = notes);

  }

  Future<void> _navigateToEditor(
    BuildContext context, {
    Note? note,
  }) async {
    final editorNote = note ?? NoteFactory.create(); 

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Editor(note: editorNote)),
    );

    await _loadNotes();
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
                  //_createFolder(_folderNameController.text, null);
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
          Consumer<ThemeProvider>(
            builder: (context, themeProvider, child) {
              return IconButton(
                icon: Icon(
                  themeProvider.isDarkMode ? Icons.brightness_7 : Icons.brightness_4,
                ),
                onPressed: () => themeProvider.toggleTheme(),
                tooltip: 'Toggle Theme',
              );
            },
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
                //_searchNotes(query);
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
                title: Text(folder.name as String),
                onTap: () {
                  // Handle folder tap, e.g., navigate to folder contents
                },
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () {
                    // _deleteFolder(folder['id']),
                  }
                ),
              ),
            );
          } else {
            final noteIndex = index - _folders.length;
            final note = _notes[noteIndex];
            //final updatedAt = DateTime.parse(note.updatedAt as String);
            //final formattedDate =
             //   "${updatedAt.day}/${updatedAt.month}/${updatedAt.year}";
            final isSync = note.isSync == 1;
            return ListTile(
              title: Text(note.title),
              //subtitle: Text("Updated: $formattedDate"),
              onTap: () => _navigateToEditor(context, note: note),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      isSync ? Icons.sync : Icons.sync_disabled,
                      color: isSync ? Colors.green : Colors.red,
                    ),
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed:
                        () async {
                          await NoteDatabase.instance.deleteNote(note.id);
                          await _loadNotes();
                        },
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
