import 'package:Cephal/models/block.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:Cephal/utils/markdown_parser.dart';

import 'package:flutter/services.dart';

/// Spots Markdown pasted into a block (FR-11.3) and hands it over instead of
/// letting it land as one run of text.
///
/// It sits in the input formatters, so it sees a paste however it comes in:
/// Ctrl/Cmd+V, the paste button of the mobile text menu, a keyboard. Typing
/// never reaches it: a paste is the only edit that adds two or more
/// characters at once.
///
/// Text with several lines, or with a front matter, is taken when it reads as
/// anything but one plain paragraph. A single line is taken only when it is a
/// block of its own (`## Title`, `- item`, `> quote`...) pasted into an empty
/// block, so that a word, a sentence or a URL pasted into a text still just
/// goes in.
class PasteFormatter extends TextInputFormatter {
  PasteFormatter({required this.onPaste, this.disabled});

  /// Called with the text before and after the selection that was replaced,
  /// and the pasted text, once the edit is over. The edit itself is undone:
  /// the callback decides what the note becomes.
  final void Function(String before, String pasted, String after) onPaste;

  /// True in a code block, where a paste is plain text.
  final bool Function()? disabled;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final selection = oldValue.selection;
    if (!selection.isValid) return newValue;

    final text = oldValue.text;
    final before = text.substring(0, selection.start.clamp(0, text.length));
    final after = text.substring(selection.end.clamp(0, text.length));
    final value = newValue.text;
    if (value.length < before.length + after.length + 2) return newValue;
    if (!value.startsWith(before) || !value.endsWith(after)) return newValue;

    final pasted = value.substring(before.length, value.length - after.length);

    // A web address pasted over selected words makes them a named link
    // (FR-3.26).
    if (!selection.isCollapsed) {
      final link = InlineStyles.namedLinkFor(
        text.substring(selection.start, selection.end),
        pasted,
      );
      if (link != null) {
        return TextEditingValue(
          text: '$before$link$after',
          selection: TextSelection.collapsed(
            offset: before.length + link.length,
          ),
        );
      }
    }

    if (!isStructured(pasted, beforeIsBlank: before.trim().isEmpty)) {
      return newValue;
    }
    onPaste(before, pasted, after);
    return oldValue;
  }

  /// Whether [pasted] should be read as Markdown blocks rather than inserted
  /// as text.
  static bool isStructured(String pasted, {required bool beforeIsBlank}) {
    final parsed = MarkdownParser.parse(pasted);
    final blocks = parsed.blocks;
    if (blocks.isEmpty) return false;

    final first = blocks.first.type;
    if (pasted.trim().contains('\n') || parsed.hasFrontMatter) {
      return blocks.length > 1 || first != BlockType.paragraph;
    }
    return beforeIsBlank &&
        first != BlockType.paragraph &&
        first != BlockType.webbookmark;
  }
}
