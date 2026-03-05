import 'package:client/editor/rich_text_editor.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:client/services/database/block_database.dart';
import 'package:flutter/material.dart';

class Editor extends StatefulWidget {
  //final Function(String, String, int) onSave;
  final BlockNode node;

  const Editor({super.key, required this.node});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final TextEditingController _titleController;

  late List<BlockNode> _nodes;

  final GlobalKey<RichTextEditorState> _editorKey =
      GlobalKey<RichTextEditorState>();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.node.blockContent.content,
    );
  }

  // Persist all blocks + note when leaving
  Future<void> _persistNote() async {
    widget.node.blockContent.content = _titleController.text;

    final block = widget.node.toBlock(parentId: null);

    await BlockDatabase.instance.upsertBlock(block);

    await BlockContentDatabase.instance.upsertBlockContent(
      widget.node.blockContent,
      block,
    );

    // final children = widget.node.children ?? [];

    // final updatedNote = Note(
    //   id: widget.note.id,
    //   title: _titleController.text,
    //   folderId: widget.note.folderId,
    //   createdAt: widget.note.createdAt,
    //   updatedAt: DateTime.now(),
    //   blocks: _blocks,
    //   isSync: isSync ?? 0,
    // );
    // await NoteDatabase.instance.upsertNote(updatedNote);
  }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {
    setState(() {
      _nodes = updatedNodes;
    });
  }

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
                    // border: InputBorder.none,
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
            // Toolbar for adding image blocks
            _buildToolbar(),
            const Divider(height: 1),
            // Editor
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
          // Add more toolbar items here as needed
        ],
      ),
    );
  }
}
