import 'package:flutter/material.dart';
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

  HFormatter(this.headerState);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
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
      headerState.isHeader = 0;
      final newText = text;
      return TextEditingValue(text: newText);
    }
    return newValue;
  }
}