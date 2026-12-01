import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class ListState extends ChangeNotifier {
  int isList = 0;

  int get getIsList => isList;

  set setIsList(int val) {
    isList = val;
    notifyListeners();
  }
}

class ListFormatter extends TextInputFormatter {
  final ListState listState;

  /// When it returns true the text is left alone (inside a code block).
  final bool Function()? disabled;

  ListFormatter(this.listState, {this.disabled});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final text = newValue.text;
    if (text.startsWith('- ')) {
      listState.setIsList = 1;
      return TextEditingValue(text: text.substring(2));
    }
    if (text.isEmpty) {
      listState.setIsList = 0;
    }
    return newValue;
  }
}
