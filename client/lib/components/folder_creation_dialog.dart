import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_content_database.dart';

import 'package:material_ui/material_ui.dart';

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
      title: Text(AppLocalizations.of(context).createFolder),
      content: TextField(
        controller: _controller,
        decoration: InputDecoration(
          hintText: AppLocalizations.of(context).enterFolderName,
        ),
        autofocus: true,
        // The keyboard of a phone starts with a capital.
        textCapitalization: TextCapitalization.sentences,
      ),
      actions: [
        TextButton(
          child: Text(AppLocalizations.of(context).cancel),
          onPressed: () => Navigator.of(context).pop(),
        ),
        TextButton(
          child: Text(AppLocalizations.of(context).create),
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
      debugPrint(
        'Created folder: ${folder.id}, parent: ${folder.parentId}, name: ${_controller.text}',
      );
    } catch (e) {
      // Show error to user
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).failedToCreateFolder(e.toString()),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
