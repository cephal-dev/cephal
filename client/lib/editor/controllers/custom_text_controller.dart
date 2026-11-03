import 'package:Cephal/editor/formatters/header.dart';

import 'package:flutter/material.dart';

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  CustomTextController(HeaderState headerState) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  static final _linkPattern = RegExp(r'\[\[([^\]\n]+)\]\]');

  /// Returns the note title if [offset] falls inside a [[...]] span, else null.
  String? linkTitleAtOffset(int offset) {
    for (final match in _linkPattern.allMatches(text)) {
      if (offset > match.start && offset <= match.end) {
        return match.group(1);
      }
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;
    final matches = _linkPattern.allMatches(text).toList();

    if (matches.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    // Recognizers are NOT used here — editable TextFields assert that
    // TapGestureRecognizer is only valid on readOnly fields.
    // Link taps are handled via TextField.onTap in RichTextEditor.
    final linkStyle = (style ?? const TextStyle()).copyWith(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: Theme.of(context).colorScheme.primary,
    );

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in matches) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(text: text.substring(lastEnd, match.start), style: style),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: linkStyle,
        ),
      );
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: style));
    }

    return TextSpan(children: spans, style: style);
  }
}
