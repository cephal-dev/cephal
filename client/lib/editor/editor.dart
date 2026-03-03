import 'package:client/editor/rich_text_editor.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/models/note.dart';
import 'package:client/services/database/note_database.dart';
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

  late int? isSync;
  late List<BlockNode> _nodes;

  final GlobalKey<RichTextEditorState> _editorKey =
      GlobalKey<RichTextEditorState>();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.blockContent.content);
    // isSync = widget.note.isSync;
    // _blocks = List.from(widget.note.blocks);
  }

  void _toggleSyncStatus() {
    setState(() {
      isSync = isSync == 1 ? 0 : 1;
    });
  }

  /// Persist all blocks + note when leaving
  // Future<void> _persistNote() async {
  //   final updatedNote = Note(
  //     id: widget.note.id,
  //     title: _titleController.text,
  //     folderId: widget.note.folderId,
  //     createdAt: widget.note.createdAt,
  //     updatedAt: DateTime.now(),
  //     blocks: _blocks,
  //     isSync: isSync ?? 0,
  //   );
  //   await NoteDatabase.instance.upsertNote(updatedNote);
  // }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {
    setState(() {
      _nodes = updatedNodes;
    });
  }

  // void _addImageBlock() {
  //   _editorKey.currentState?.addImageBlock();
  // }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return PopScope(
      onPopInvokedWithResult: (didPop, result) async {
        // await _persistNote();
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
              IconButton(
                icon: Icon(
                  isSync == 0 ? Icons.sync_disabled : Icons.sync,
                  color: isSync == 0 ? Colors.red : Colors.green,
                ),
                onPressed: _toggleSyncStatus,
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
                  key: _editorKey, node: widget.node,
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
