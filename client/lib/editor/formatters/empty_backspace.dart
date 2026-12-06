import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Backspace at the start of a block on iOS (issue #164).
///
/// iOS's on-screen keyboard sends no key event, and no edit, for Backspace
/// with the caret at the start of a field: the editor, which deletes an empty
/// block or merges a block into the one above on Backspace, never hears of it.
/// So while the caret stands at the start of a block on iOS, its field begins
/// with one invisible character, [sentinel], the caret after it; Backspace
/// deletes it, which is an edit [EmptyBackspaceFormatter] sees. The block's
/// text, as the rest of the app reads it, never holds it: [EditorBlock] never
/// writes the sentinel into the note, and takes it out as soon as the caret
/// moves or the field loses the focus.
abstract final class EmptyBackspace {
  /// A zero-width space.
  static const sentinel = '​';

  /// On iOS only: the other platforms send a key event. Tests turn it on.
  static bool? enabledForTesting;
  static bool get enabled =>
      enabledForTesting ?? defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether a field's [text] holds the sentinel.
  static bool isArmed(String text) => text.startsWith(sentinel);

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
/// blocks) and leaves the field as it was; anything typed after it comes
/// without it, so that the formatters that follow see the text as typed.
class EmptyBackspaceFormatter extends TextInputFormatter {
  EmptyBackspaceFormatter(this.onBackspace);

  final VoidCallback onBackspace;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text;
    final selection = newValue.selection;
    if (EmptyBackspace.isArmed(old) &&
        newValue.text == old.substring(EmptyBackspace.sentinel.length) &&
        selection.isCollapsed &&
        selection.baseOffset == 0) {
      Future.microtask(onBackspace);
      return oldValue;
    }
    if (newValue.text == EmptyBackspace.sentinel) return newValue;
    return EmptyBackspace.strip(newValue);
  }
}
