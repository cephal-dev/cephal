import 'package:client/models/note.dart';
import 'package:flutter/material.dart';

class NoteTile extends StatelessWidget {
  final Note note;
  final VoidCallback onTap;
  final VoidCallback onToggleSync;
  final VoidCallback onDelete;

  const NoteTile({
    super.key,
    required this.note,
    required this.onTap,
    required this.onToggleSync,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isSync = note.isSync == 1;

    return ListTile(
      title: Text(note.title),
      subtitle: Text(
        "Updated: ${note.updatedAt.day}/${note.updatedAt.month}/${note.updatedAt.year}",
      ),
      onTap: this.onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              isSync ? Icons.sync : Icons.sync_disabled,
              color:
                  isSync
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
            ),
            onPressed: () => this.onToggleSync,
          ),
          IconButton(icon: const Icon(Icons.delete), onPressed: this.onDelete),
        ],
      ),
    );
  }
}
