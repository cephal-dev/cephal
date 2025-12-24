import 'package:client/formatters/enterkey.dart';
import 'package:flutter/material.dart';
import 'editor_controller.dart';
import 'formatters/header.dart';

// Block used in the editor for multiple paragraphs
class EditorBlock {
  final String id = UniqueKey().toString();

  late CustomTextController controller;
  late FocusNode focusNode;
  late HeaderState headerState;
  late EnterKeyFormatter formatter;
  late HFormatter hformatter;

  EditorBlock(String initialText, {required void Function(EditorBlock) onEnter}) {
    headerState = HeaderState();
    controller = CustomTextController(headerState);
    focusNode = FocusNode();

    formatter = EnterKeyFormatter(onEnter: () => onEnter(this));
    hformatter = HFormatter(headerState);
  }
}

class RichTextEditor extends StatefulWidget {
  const RichTextEditor({super.key});

  @override
  _RichTextEditorState createState() => _RichTextEditorState();
}

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  CustomTextController(HeaderState headerState) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;

    if (headerState.isHeader == 1) {
      return TextSpan(text: text, style: style?.copyWith(fontSize: 30));
    }

    if (headerState.isHeader == 2) {
      return TextSpan(text: text, style: style?.copyWith(fontSize: 25));
    }

    if (headerState.isHeader == 3) {
      return TextSpan(text: text, style: style?.copyWith(fontSize: 20));
    }

    return TextSpan(text: text, style: style);
  }
}

class _RichTextEditorState extends State<RichTextEditor> {
  Color cursorColor = Colors.black;
  TextStyle style = TextStyle(color: Colors.black);
  Color backgroundCursorColor = Colors.blue;

  late HeaderState headerState;

  int focusedBlockIndex = 0;

  List<EditorBlock> blocks = [];

  @override
  void initState() {
    super.initState();
    blocks.add(
      EditorBlock('', onEnter: _addBlockAfter),
    );
  }

  void _addBlockAfter(EditorBlock block) {
    final index = blocks.indexOf(block);

    if (index == -1) return;

    final newBlock = EditorBlock('', onEnter: _addBlockAfter);

    setState(() {
      blocks.insert(index + 1, newBlock);
      focusedBlockIndex = index + 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(newBlock.focusNode);
      }
    });
  }

  // TODO: need to capture Enter to add a block a index+1
  // TODO: need to keep track of which block is focused with index

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: blocks.length,
      itemBuilder: (context, index) {
        final block = blocks[index];
        // Track focus
        block.focusNode.addListener(() {
          if (block.focusNode.hasFocus) {
            focusedBlockIndex = index;
          }
        });

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: EditableText(
            controller: block.controller,
            focusNode: block.focusNode,
            inputFormatters: [block.hformatter, block.formatter],
            style: TextStyle(color: Colors.black),
            cursorColor: Colors.black,
            backgroundCursorColor: Colors.blue,
            maxLines: null,
          ),
        );
      },
    );
  }
}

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
  final FocusNode _focusNode = FocusNode();

  int _isSync = 0;

  @override
  void initState() {
    super.initState();
    _controller = RichTextEditingController();
    _titleController = TextEditingController(text: widget.initialTitle);
    _controller.text = widget.initialContent;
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
    widget.onSave(_titleController.text, _controller.text, _isSync);
    _controller.dispose();
    _titleController.dispose();
    _focusNode.dispose();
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
        child: Column(children: [Expanded(child: RichTextEditor())]),
      ),
    );
  }
}
