import 'package:flutter/material.dart';
import 'editor_controller.dart';

class Editor extends StatefulWidget {
  const Editor({super.key});

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final RichTextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = RichTextEditingController(
      baseStyle: const TextStyle(fontSize: 16, color: Colors.black),
    );
  }

  void _toggleBoldOnSelection() {
    final sel = _controller.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    _controller.toggleBold(sel.start, sel.end);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Mini WYSIWYG — Bold Toggle"),
        actions: [
          IconButton(
            tooltip: "Bold",
            icon: const Icon(Icons.format_bold),
            onPressed: _toggleBoldOnSelection,
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _controller,
          maxLines: null,
          decoration: const InputDecoration.collapsed(
            hintText: "Type, select, and press Bold",
          ),
        ),
      ),
    );
  }
}
