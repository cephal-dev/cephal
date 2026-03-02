import 'dart:collection';

import 'package:client/components/note_tile.dart';
import 'package:client/editor/editor.dart';
import 'package:client/models/folder.dart';
import 'package:client/models/note.dart';
import 'package:client/services/database/folder_database.dart';
import 'package:client/services/database/note_database.dart';
import 'package:client/services/factories/folder_factory.dart';
import 'package:client/services/factories/note_factory.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:client/theme/theme_provider.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Note> _notes = [];
  List<Folder> _folders = [];
  Map<String, List<Note>> _notesInFolder = HashMap();

  @override
  void initState() {
    super.initState();
    _loadNotes();
    _loadFolders();
  }

  Future<void> _loadNotes() async {
    final notes = await NoteDatabase.instance.listNotes();
    setState(() => _notes = notes);
  }

  Future<void> _toggleSyncStatus(Note note) async {
    final updatedNote = Note(
      id: note.id,
      title: note.title,
      folderId: note.folderId,
      createdAt: note.createdAt,
      updatedAt: DateTime.now(),
      blocks: note.blocks,
      isSync: note.isSync == 1 ? 0 : 1,
    );
    await NoteDatabase.instance.updateNote(updatedNote);
    await _loadNotes();
    await _loadFolders();
  }

  Future<void> _loadFolders() async {
    final folders = await FolderDatabase.instance.listFolders();
    final notes = await NoteDatabase.instance.listNotes();

    // Debug: Print folder grouping
    final grouped = groupBy(notes, (Note note) => note.folderId ?? 'no_folder');
    print('Folder grouping:');
    grouped.forEach((key, value) {
      print('Folder $key: ${value.length} notes');
    });

    setState(() {
      _folders = folders;
      _notesInFolder = grouped;
    });
  }

  Map<K, List<T>> groupBy<T, K>(Iterable<T> list, K Function(T) keyFunction) {
    final map = <K, List<T>>{};
    for (final element in list) {
      final key = keyFunction(element);
      map.putIfAbsent(key, () => []).add(element);
    }
    return map;
  }

  Future<void> _navigateToEditor(BuildContext context, {Note? note}) async {
    final editorNote = note ?? NoteFactory.create();

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Editor(note: editorNote)),
    );

    await _loadNotes();
    await _loadFolders();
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
              onPressed: () async {
                if (_folderNameController.text.isNotEmpty) {
                  final folder = FolderFactory.create(
                    name: _folderNameController.text,
                  );
                  FolderDatabase.instance.insertFolder(folder);
                  Navigator.of(context).pop();
                  await _loadFolders();
                }
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildNoteTile(Note note) {
    final isSync = note.isSync == 1;

    return ListTile(
      title: Text(note.title),
      subtitle: Text(
        "Updated: ${note.updatedAt.day}/${note.updatedAt.month}/${note.updatedAt.year}",
      ),
      onTap: () => _navigateToEditor(context, note: note),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              isSync ? Icons.sync : Icons.sync_disabled,
              color: isSync ? Colors.green : Colors.red,
            ),
            onPressed: () => _toggleSyncStatus(note),
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () async {
              await NoteDatabase.instance.deleteNote(note.id);
              await _loadNotes();
              await _loadFolders();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDraggableNoteTile(Note note) {
    return Draggable<Note>(
      data: note,
      child: NoteTile(
        note: note,
        onTap: () => _navigateToEditor(context, note: note),
        onToggleSync: () => _toggleSyncStatus(note),
        onDelete: () async {
          await NoteDatabase.instance.deleteNote(note.id);
          await _loadNotes();
          await _loadFolders();
        },
      ),
      childWhenDragging: Opacity(opacity: 0.7),
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.85,
          child: SizedBox(
            width: MediaQuery.of(context).size.width * 0.8,
            child: _buildNoteTile(note),
          ),
        ),
      ),
    );
  }

  Widget _buildFolderTile(Folder folder, {bool isHovering = false}) {
    final notes = _notesInFolder[folder.id] ?? [];

    print('Building folder tile for ${folder.name}: ${notes.length} notes');

    return ExpansionTile(
      leading: const Icon(Icons.folder),
      title: Text(folder.name),
      children: notes.map((note) => _buildDraggableNoteTile(note)).toList(),
      trailing: IconButton(
        icon: const Icon(Icons.delete),
        onPressed: () async {
          FolderDatabase.instance.deleteFolder(folder.id);
          await _loadFolders();
        },
      ),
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
                  themeProvider.isDarkMode
                      ? Icons.brightness_7
                      : Icons.brightness_4,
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
        itemCount:
            _folders.length +
            _notes.where((note) => note.folderId == null).length,
        itemBuilder: (context, index) {
          if (index < _folders.length) {
            final folder = _folders[index];
            return DragTarget<Note>(
              builder: (context, candidateData, rejectedData) {
                return _buildFolderTile(
                  folder,
                  isHovering: candidateData.isNotEmpty,
                );
              },
              onAcceptWithDetails: (DragTargetDetails<Note> details) async {
                final note = details.data;
                final updatedNote = Note(
                  id: note.id,
                  title: note.title,
                  folderId: folder.id,
                  createdAt: note.createdAt,
                  updatedAt: DateTime.now(),
                  blocks: note.blocks,
                  isSync: note.isSync,
                );
                await NoteDatabase.instance.updateNote(updatedNote);
                await _loadNotes();
                await _loadFolders();
              },
            );
          } else {
            final noteIndex = index - _folders.length;
            final notesWithoutFolder =
                _notes.where((note) => note.folderId == null).toList();
            final note = notesWithoutFolder[noteIndex];
            return _buildDraggableNoteTile(note);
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
