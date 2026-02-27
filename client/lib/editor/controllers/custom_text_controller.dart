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
    /*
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
  */
    return TextSpan(text: text, style: style);
  }
}
