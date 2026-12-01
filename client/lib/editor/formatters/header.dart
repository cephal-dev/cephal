import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class HeaderState extends ChangeNotifier {
  /// The heading number, 0 being a simple paragraph
  int header = 0;

  int get isHeader => header;

  set isHeader(int val) {
    header = val;
    notifyListeners();
  }
}

//
class HFormatter extends TextInputFormatter {
  /// The state of the heading status
  final HeaderState headerState;

  /// When it returns true the block keeps its heading level after being
  /// emptied (the note title must stay a heading while it is rewritten).
  final bool Function()? keepLevelWhenEmpty;

  /// When it returns true the text is left alone (inside a code block, a
  /// leading `# ` is code, not a heading).
  final bool Function()? disabled;

  HFormatter(this.headerState, {this.keepLevelWhenEmpty, this.disabled});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final text = newValue.text;
    if (text.startsWith('# ')) {
      headerState.isHeader = 1;
      final newText = text.substring(2);
      return TextEditingValue(text: newText);
    }

    if (text.startsWith('## ')) {
      headerState.isHeader = 2;
      final newText = text.substring(3);
      return TextEditingValue(text: newText);
    }

    if (text.startsWith('### ')) {
      headerState.isHeader = 3;
      final newText = text.substring(4);
      return TextEditingValue(text: newText);
    }

    if (text.isEmpty) {
      if (keepLevelWhenEmpty?.call() ?? false) return newValue;
      headerState.isHeader = 0;
      final newText = text;
      return TextEditingValue(text: newText);
    }
    return newValue;
  }
}
