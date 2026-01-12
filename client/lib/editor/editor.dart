import 'package:flutter/material.dart';
import '../models/note.dart';


class Editor extends StatefulWidget {
  final Function(String, String, int) onSave;
  final String initialTitle;
  final String initialContent;
  final int initialSyncStatus;

  final Note note;

  const Editor({
    super.key,
    required this.onSave,
    required this.note,
    this.initialTitle = '',
    this.initialContent = '',
    this.initialSyncStatus = 0,
  });

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final TextEditingController _titleController;

  int _isSync = 0;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note.title);
    _isSync = widget.initialSyncStatus;
  }

  void _toggleSyncStatus() {
    setState(() {
      _isSync = _isSync == 1 ? 0 : 1;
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
                _isSync == 0 ? Icons.sync_disabled : Icons.sync,
                color: _isSync == 0 ? Colors.red : Colors.green,
              ),
              onPressed: _toggleSyncStatus,
            ),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [Expanded(child: RichTextEditor(widget.note.blco))]),
      ),
    );
  }
}
