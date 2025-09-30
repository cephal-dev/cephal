import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'editor_controller.dart';

// Block used in the editor for multiple paragraphs
class EditorBlock {
  late TextEditingController controller;
  late FocusNode focusNode;
  late HeaderState headerState;

  EditorBlock(String initialText) {
    controller = TextEditingController(text: initialText);
    focusNode = FocusNode();
    headerState = HeaderState();
  }
}

class RichTextEditor extends StatefulWidget {
  const RichTextEditor({super.key});

  @override
  _RichTextEditorState createState() => _RichTextEditorState();
}

class HeaderState extends ChangeNotifier {
  int _isHeader = 0;

  int get isHeader => _isHeader;

  set isHeader(int val) {
    _isHeader = val;
    notifyListeners();
  }
}

class HFormatter extends TextInputFormatter {
  final HeaderState headerState;

  HFormatter(this.headerState);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.startsWith('# ')) {
      headerState._isHeader = 1;
      final newText = text.substring(2);
      return TextEditingValue(text: newText);
    }

    if (text.startsWith('## ')) {
      headerState._isHeader = 2;
      final newText = text.substring(3);
      return TextEditingValue(text: newText);
    }

    if (text.startsWith('### ')) {
      headerState._isHeader = 3;
      final newText = text.substring(4);
      return TextEditingValue(text: newText);
    }

    if (text.isEmpty) {
      headerState._isHeader = 0;
      final newText = text;
      return TextEditingValue(text: newText);
    }
    return newValue;
  }
}

class CustomTextController extends TextEditingController {
  final HeaderState headerState;

  CustomTextController(this.headerState) {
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

    if (headerState._isHeader == 1) {
      return TextSpan(text: text, style: style?.copyWith(fontSize: 30));
    }

    if (headerState._isHeader == 2) {
      return TextSpan(text: text, style: style?.copyWith(fontSize: 25));
    }

    if (headerState._isHeader == 3) {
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

  List<EditorBlock> blocks = [];

  late CustomTextController _controller;
  FocusNode _focusNode = FocusNode();
  late HFormatter _hformatter;

  @override
  void initState() {
    super.initState();
    blocks.add(EditorBlock(''));
    headerState = HeaderState();
    _controller = CustomTextController(headerState);
    _hformatter = HFormatter(headerState);
  }

  // TODO: need to capture Enter to add a block a index+1
  // TODO: need to keep track of which block is focused with index

  @override
  Widget build(BuildContext context) {
    // TODO: Need to render the list of all the blocks
    return EditableText(
      controller: _controller,
      focusNode: _focusNode,
      inputFormatters: [_hformatter],
      style: style,
      cursorColor: cursorColor,
      backgroundCursorColor: backgroundCursorColor,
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
