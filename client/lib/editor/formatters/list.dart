import 'package:flutter/material.dart';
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

  ListFormatter(this.listState);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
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
