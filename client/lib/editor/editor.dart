import 'package:client/editor/rich_text_editor.dart';
import 'package:client/models/note.dart';
import 'package:flutter/material.dart';

class Editor extends StatefulWidget {
  final Function(String, String, int) onSave;

  final Note note;

  const Editor({super.key, required this.onSave, required this.note});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final TextEditingController _titleController;

  late int? isSync;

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

  @override
  void dispose() {
    // TODO: somehow need to get all text + text style from the Editor
    // TODO: to convert them into markdown and store them in the sqlite db
    //widget.onSave(_titleController.text, _controller.text, _isSync);
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                onSubmitted: (value) {
                  // TODO focus the first node when pressing enter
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
            Expanded(child: RichTextEditor(blocks: widget.note.blocks)),
          ],
        ),
      ),
    );
  }
}
