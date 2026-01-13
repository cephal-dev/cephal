import 'package:client/editor/rich_text_editor.dart';
import 'package:client/models/note.dart';
import 'package:client/services/database/note_database.dart';
import 'package:flutter/material.dart';

class Editor extends StatefulWidget {
  //final Function(String, String, int) onSave;
  final Note note;

  const Editor({super.key, required this.note});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final TextEditingController _titleController;

  late int? isSync;

  final GlobalKey<RichTextEditorState> _editorKey =
      GlobalKey<RichTextEditorState>();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note.title);
    isSync = widget.note.isSync;
  }

  void _toggleSyncStatus() {
    setState(() {
      isSync = isSync == 1 ? 0 : 1;
    });
  }

  /// Persist all blocks + note when leaving
  Future<void> _persistNote() async {
    widget.note.title = _titleController.text;
    await NoteDatabase.instance.upsertNote(widget.note);
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return PopScope(
      onPopInvokedWithResult: (didPop, result) async {
        await _persistNote();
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
                    border: InputBorder.none,
                  ),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.black,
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
        body: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Expanded(
                child: RichTextEditor(
                  blocks: widget.note.blocks,
                  key: _editorKey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
