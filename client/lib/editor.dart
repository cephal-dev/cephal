import 'package:client/formatters/enterkey.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  EditorBlock(
    String initialText, {
    required void Function(EditorBlock) onEnter,
    required void Function(EditorBlock) onBackSpaceOrDelete,
  }) {
    headerState = HeaderState();
    controller = CustomTextController(headerState);
    focusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }

        if (event.logicalKey == LogicalKeyboardKey.backspace || event.logicalKey == LogicalKeyboardKey.delete) {
          final text = controller.text;
          final selection = controller.selection;

          final isEmpty = text.isEmpty;
          final isCursorAtStart = selection.isCollapsed && selection.baseOffset == 0;

          if (isEmpty && isCursorAtStart) {
            onBackSpaceOrDelete(this);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      }
    );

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
      return TextSpan(
        text: text,
        style: style?.copyWith(fontSize: 30, height: 2.0),
      );
    }

    if (headerState.isHeader == 2) {
      return TextSpan(
        text: text,
        style: style?.copyWith(fontSize: 25, height: 1.8),
      );
    }

    if (headerState.isHeader == 3) {
      return TextSpan(
        text: text,
        style: style?.copyWith(fontSize: 20, height: 1.5),
      );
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
      EditorBlock(
        '',
        onEnter: _addBlockAfter,
        onBackSpaceOrDelete: _deleteBlock,
      ),
    );
  }

  @override
  void dispose() {
    // TODO: implement dispose
    for (var block in blocks) {
      print(block.controller.text);
    }
    super.dispose();
  }

  void _addBlockAfter(EditorBlock block) {
    final index = blocks.indexOf(block);

    if (index == -1) return;

    final newBlock = EditorBlock(
      '',
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
    );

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

  void _deleteBlock(EditorBlock block) {
    final index = blocks.indexOf(block);

    if (index == -1 || blocks.length == 1) return;

    setState(() {
      blocks.removeAt(index);
      focusedBlockIndex = index - 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(blocks[focusedBlockIndex].focusNode);
      }
    });
  }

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
            inputFormatters: [
              block.hformatter,
              block.formatter,
            ],
            style: TextStyle(color: Colors.black, fontSize: 16, height: 1.4),
            cursorColor: Colors.black,
            backgroundCursorColor: Colors.blue,
            maxLines: null,

            // TODO the cursor is always very high but it must not
            strutStyle: const StrutStyle(
              forceStrutHeight: true,
              height: 1.6,
              fontSize: 20, // must be >= largest header font
            ),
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
        child: Column(children: [Expanded(child: RichTextEditor())]),
      ),
    );
  }
}
