import 'package:flutter/services.dart';

class EnterKeyFormatter extends TextInputFormatter {
  final void Function() onEnter;

  EnterKeyFormatter({required this.onEnter});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // Check if user inserted a newline
    if (newValue.text.length > oldValue.text.length &&
        newValue.text.endsWith('\n')) {
      onEnter();
      // Remove the newline (optional, since we will create a new block)
      return oldValue;
    }
    return newValue;
  }
}
