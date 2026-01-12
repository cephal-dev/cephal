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
    // TODO: implement formatEditUpdate
    final text = oldValue.text;
    if (text.startsWith('- ')) {
      listState.setIsList = 1;
    }
    throw UnimplementedError();
  }
}
