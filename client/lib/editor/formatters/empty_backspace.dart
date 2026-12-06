import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Backspace in an empty block on iOS (issue #164).
///
/// iOS's on-screen keyboard sends no key event, and no edit, for Backspace in
/// an empty field: the editor, which deletes an empty block on Backspace, never
/// hears of it. So while an empty block has the focus on iOS, its field holds
/// one invisible character, [sentinel]; Backspace deletes it, which is an edit
/// [EmptyBackspaceFormatter] sees. The block's text, as the rest of the app
/// reads it, stays empty: [EditorBlock] never writes the sentinel into the
/// note, and takes it out as soon as the field loses the focus.
abstract final class EmptyBackspace {
  /// A zero-width space.
  static const sentinel = '​';

  /// On iOS only: the other platforms send a key event. Tests turn it on.
  static bool? enabledForTesting;
  static bool get enabled =>
      enabledForTesting ?? defaultTargetPlatform == TargetPlatform.iOS;

  /// [value] with every [sentinel] taken out, the selection and the composing
  /// range moved to match.
  static TextEditingValue strip(TextEditingValue value) {
    final text = value.text;
    if (!text.contains(sentinel)) return value;
    int map(int offset) {
      if (offset < 0) return offset;
      final end = offset.clamp(0, text.length);
      return offset - sentinel.allMatches(text.substring(0, end)).length;
    }

    final selection = value.selection;
    final composing = value.composing;
    return TextEditingValue(
      text: text.replaceAll(sentinel, ''),
      selection: selection.copyWith(
        baseOffset: map(selection.baseOffset),
        extentOffset: map(selection.extentOffset),
      ),
      composing:
          composing.isValid
              ? TextRange(start: map(composing.start), end: map(composing.end))
              : TextRange.empty,
    );
  }
}

/// First of a block's formatters: Backspace over the [EmptyBackspace.sentinel]
/// calls [onBackspace] (after the edit, so that the editor may change the
/// blocks); anything typed after it comes without it, so that the formatters
/// that follow see the text as typed.
class EmptyBackspaceFormatter extends TextInputFormatter {
  EmptyBackspaceFormatter(this.onBackspace);

  final VoidCallback onBackspace;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (oldValue.text == EmptyBackspace.sentinel && newValue.text.isEmpty) {
      Future.microtask(onBackspace);
      return oldValue;
    }
    if (newValue.text == EmptyBackspace.sentinel) return newValue;
    return EmptyBackspace.strip(newValue);
  }
}
