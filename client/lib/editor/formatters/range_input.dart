import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Text that comes in while a selection goes over several blocks (FR-3.34)
/// takes the place of all of it, not only of the part in this field.
///
/// A key of the keyboard is seen before its text and has already removed the
/// selection; this one is for what comes without a key: an emoji picker, an
/// input method, a paste from the system.
class RangeInputFormatter extends TextInputFormatter {
  RangeInputFormatter({required this.inRange, required this.onInput});

  final bool Function() inRange;

  /// Called with the text that came in, once the edit is over. The edit itself
  /// is undone.
  final void Function(String text) onInput;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (oldValue.text == newValue.text || !inRange()) return newValue;
    final text = oldValue.text;
    final selection = oldValue.selection;
    final before = selection.isValid ? selection.textBefore(text) : '';
    final after = selection.isValid ? selection.textAfter(text) : text;
    final value = newValue.text;
    final inserted =
        value.length >= before.length + after.length &&
                value.startsWith(before) &&
                value.endsWith(after)
            ? value.substring(before.length, value.length - after.length)
            : '';
    // A word being composed is not text yet, except on Android, whose
    // keyboards compose every word: its first letter would be lost.
    final composing =
        newValue.composing.isValid &&
        defaultTargetPlatform != TargetPlatform.android;
    onInput(composing ? '' : inserted);
    return oldValue;
  }
}
