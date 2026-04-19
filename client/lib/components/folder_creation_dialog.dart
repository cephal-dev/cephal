import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:client/models/block.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/database/block_database.dart';
import 'package:client/services/database/block_content_database.dart';

/// A dialog for creating new folders.
class FolderCreationDialog extends StatefulWidget {
  final String? parentFolderId;
  final Future<void> Function() onFolderCreated;

  const FolderCreationDialog({
    required this.parentFolderId,
    required this.onFolderCreated,
    super.key,
  });

  @override
  State<FolderCreationDialog> createState() => _FolderCreationDialogState();
}

class _FolderCreationDialogState extends State<FolderCreationDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Folder'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(hintText: 'Enter folder name'),
        autofocus: true,
      ),
      actions: [
        TextButton(
          child: const Text('Cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        TextButton(
          child: const Text('Create'),
          onPressed: _createFolder,
        ),
      ],
    );
  }

  Future<void> _createFolder() async {
    if (_controller.text.isEmpty) return;

    try {
      final folder = BlockFactory.create(
        type: BlockType.folder,
        parent: widget.parentFolderId, // Keep null for root level
      );
      final folderContent = BlockContentFactory.create(
        content: _controller.text,
        blockId: folder.id,
      );

      await BlockDatabase.instance.insertBlock(folder);
      await BlockContentDatabase.instance.insertBlockContent(
        folderContent,
        folder,
      );

      Navigator.of(context).pop();
      await widget.onFolderCreated();
      
      // Debug: Print the created folder info
      debugPrint('Created folder: ${folder.id}, parent: ${folder.parentId}, name: ${_controller.text}');
    } catch (e) {
      // Show error to user
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to create folder: ${e.toString()}')),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
