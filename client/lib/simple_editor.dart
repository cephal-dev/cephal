import 'package:flutter/material.dart';

class SimpleEditor extends StatefulWidget {
  const SimpleEditor({super.key});

  @override
  State<SimpleEditor> createState() => _SimpleEditorState();
}

class _SimpleEditorState extends State<SimpleEditor> {
  final TextEditingController _controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Simple Editor"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _controller,
          maxLines: null,
          decoration: const InputDecoration.collapsed(
            hintText: "Type here",
          ),
        ),
      ),
    );
  }
}