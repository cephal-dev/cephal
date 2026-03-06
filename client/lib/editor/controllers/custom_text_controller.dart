import 'package:client/editor/formatters/header.dart';
import 'package:flutter/material.dart';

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
    
    return TextSpan(text: text, style: style);
  }
}
