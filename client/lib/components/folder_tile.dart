import 'package:client/components/draggable_note_tile.dart';
import 'package:client/models/folder.dart';
import 'package:client/models/note.dart';
import 'package:flutter/material.dart';

class FolderTile extends StatelessWidget {
  final Folder folder;
  final List<Note> notesInFolder;
  final VoidCallback onDelete;
  final VoidCallback onDeleteNote;
  final VoidCallback onToggleSyncNote;
  final VoidCallback onTapNote;

  const FolderTile({
    super.key,
    required this.folder,
    required this.notesInFolder,
    required this.onDelete,
    required this.onDeleteNote,
    required this.onTapNote,
    required this.onToggleSyncNote,
  });

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      leading: const Icon(Icons.folder),
      title: Text(folder.name),
      children:
          notesInFolder
              .map(
                (note) => DraggableNoteTile(
                  note: note,
                  onTap: onTapNote,
                  onToggleSync: onToggleSyncNote,
                  onDelete: onDeleteNote,
                ),
              )
              .toList(),
      trailing: IconButton(
        icon: const Icon(Icons.delete),
        onPressed: this.onDelete,
      ),
    );
  }
}
