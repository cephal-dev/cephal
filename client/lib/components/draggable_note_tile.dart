import 'package:client/components/note_tile.dart';
import 'package:client/models/note.dart';
import 'package:flutter/material.dart';

class DraggableNoteTile extends StatelessWidget {
  final Note note;
  final VoidCallback onTap;
  final VoidCallback onToggleSync;
  final VoidCallback onDelete;

  const DraggableNoteTile({
    super.key,
    required this.note,
    required this.onTap,
    required this.onToggleSync,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Draggable<Note>(
      data: note,
      child: NoteTile(
        note: note,
        onTap: onTap,
        onToggleSync: onToggleSync,
        onDelete: onDelete,
      ),
      childWhenDragging: Opacity(opacity: 0.7),
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.85,
          child: SizedBox(
            width: MediaQuery.of(context).size.width * 0.8,
            child: NoteTile(
              note: note,
              onTap: onTap,
              onToggleSync: onToggleSync,
              onDelete: onDelete,
            ),
          ),
        ),
      ),
    );
  }
}
