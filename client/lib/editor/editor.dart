import 'package:client/editor/rich_text_editor.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:client/services/database/block_database.dart';
import 'package:flutter/material.dart';

class Editor extends StatefulWidget {
  final BlockNode node;

  const Editor({super.key, required this.node});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final TextEditingController _titleController;

  /// IDs of children that existed when the editor opened.
  /// Used to detect blocks the user deleted during this session.
  late final Set<String> _initialChildIds;

  final GlobalKey<RichTextEditorState> _editorKey =
      GlobalKey<RichTextEditorState>();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.node.blockContent.content,
    );
    _initialChildIds =
        (widget.node.children ?? []).map((n) => n.id).toSet();
  }

  /// Persists the note and all its children in a single transaction.
  /// Blocks that were deleted during this session are removed from the DB.
  Future<void> _persistNote() async {
    widget.node.blockContent.content = _titleController.text;

    final db = await BlockDatabase.instance.database;

    await db.transaction((txn) async {
      // 1. Upsert root note block + its content (the title).
      final noteBlock = widget.node.toBlock(parentId: widget.node.parentId);
      await BlockDatabase.instance.upsertBlock(noteBlock, txn: txn);
      await BlockContentDatabase.instance.upsertBlockContent(
        widget.node.blockContent,
        noteBlock,
        txn: txn,
      );

      // 2. Upsert every child block + its content.
      final currentChildren = widget.node.children ?? [];
      for (final childNode in currentChildren) {
        final childBlock = childNode.toBlock(parentId: widget.node.id);
        await BlockDatabase.instance.upsertBlock(childBlock, txn: txn);
        await BlockContentDatabase.instance.upsertBlockContent(
          childNode.blockContent,
          childBlock,
          txn: txn,
        );
      }

      // 3. Delete blocks that were removed during this editing session.
      final currentIds = currentChildren.map((n) => n.id).toSet();
      final deletedIds = _initialChildIds.difference(currentIds);
      for (final id in deletedIds) {
        await BlockDatabase.instance.deleteBlock(id, txn: txn);
      }

      // Refresh so a second save in the same session is also correct.
      _initialChildIds
        ..clear()
        ..addAll(currentIds);
    });
  }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {}

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) {
          await _persistNote();
          Navigator.pop(context, widget.node);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    hintText: "Enter title here",
                  ),
                  autofocus: true,
                  onSubmitted: (_) {
                    FocusScope.of(context).unfocus();

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _editorKey.currentState?.focusFirstBlock();
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            _buildToolbar(),
            const Divider(height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: RichTextEditor(
                  key: _editorKey,
                  node: widget.node,
                  onNodesUpdated: _onNodesUpdated,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar() {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.image),
            onPressed: () => {},
            tooltip: 'Insert Image',
            color: Colors.grey[700],
          ),
          IconButton(
            icon: const Icon(Icons.format_list_bulleted),
            onPressed: () => {},
            tooltip: 'Insert Bullet list',
            color: Colors.grey[700],
          ),
          IconButton(
            icon: const Icon(Icons.format_list_numbered),
            onPressed: () => {},
            tooltip: 'Insert Numbered list',
            color: Colors.grey[700],
          ),
        ],
      ),
    );
  }
}
