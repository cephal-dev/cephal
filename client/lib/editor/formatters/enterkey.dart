import 'package:flutter/services.dart';

class EnterKeyFormatter extends TextInputFormatter {
  final void Function(String before, String after) onEnter;

  /// When it returns true a newline is kept as text (inside a code block).
  final bool Function()? disabled;

  EnterKeyFormatter({required this.onEnter, this.disabled});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final newlineIndex = newValue.text.indexOf('\n');
    if (newlineIndex != -1) {
      final before = newValue.text.substring(0, newlineIndex);
      final after = newValue.text.substring(newlineIndex + 1);
      onEnter(before, after);
      return TextEditingValue(
        text: before,
        selection: TextSelection.collapsed(offset: before.length),
      );
    }
    return newValue;
  }
}
