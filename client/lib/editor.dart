import 'package:flutter/material.dart';
import 'editor_controller.dart';

class Editor extends StatefulWidget {
  final Function(String, String, int) onSave;
  final String initialTitle;
  final String initialContent;
  final int initialSyncStatus;

  const Editor({
    super.key,
    required this.onSave,
    this.initialTitle = '',
    this.initialContent = '',
    this.initialSyncStatus = 0,
  });

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final RichTextEditingController _controller;
  late final TextEditingController _titleController;
  late BuildContext _context;
  int _isSync = 0;
  @override
  void initState() {
    super.initState();
    _controller = RichTextEditingController(
      baseStyle: const TextStyle(fontSize: 16, color: Colors.black),
    );
    _titleController = TextEditingController(text: widget.initialTitle);
    _controller.text = widget.initialContent;
    _isSync = widget.initialSyncStatus;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _context = context;
  }

  void _toggleBoldOnSelection() {
    final sel = _controller.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    _controller.toggleBold(sel.start, sel.end);
  }

  void _toggleSyncStatus() {
    setState(() {
      _isSync = _isSync == 1 ? 0 : 1;
    });
  }

  @override
  void dispose() {
    widget.onSave(_titleController.text, _controller.text, _isSync);
    _controller.dispose();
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
        actions: [
          IconButton(
            tooltip: "Bold",
            icon: const Icon(Icons.format_bold),
            onPressed: _toggleBoldOnSelection,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                maxLines: null,
                      decoration: const InputDecoration.collapsed(
                        hintText: "Type, select, and press Bold",
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

