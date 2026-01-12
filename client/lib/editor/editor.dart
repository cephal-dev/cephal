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
    print("persisting");
    widget.note.title = _titleController.text;
    print(widget.note.title);
    await NoteDatabase.instance.upsertNote(widget.note);
    /*
    for (int i = 0; i < widget.note.blocks.length; i++) {
      final block = widget.note.blocks[i];
      //block.content = controllers[i].text;

      await BlockDatabase.instance.upsertBlock(block);
    }
    */
  }

  @override
  void dispose() {
    // TODO: somehow need to get all text + text style from the Editor
    // TODO: to convert them into markdown and store them in the sqlite db
    //widget.onSave(_titleController.text, _controller.text, _isSync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return PopScope(
      onPopInvokedWithResult: (didPop, result) async {
        print("here");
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
      ),
    );
  }
}
