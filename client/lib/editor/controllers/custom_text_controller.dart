import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:flutter/material.dart';

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  CustomTextController(HeaderState headerState) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  /// Returns the note title if [offset] falls inside a [[...]] span, else null.
  String? linkTitleAtOffset(int offset) {
    return BlockParser.linkTitleAtOffset(text, offset)?.trim();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;
    final links = BlockParser.parseLinks(text);
    final tags = BlockParser.parseTags(text);

    if (links.isEmpty && tags.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    // Recognizers are NOT used here — editable TextFields assert that
    // TapGestureRecognizer is only valid on readOnly fields.
    // Link taps are handled via TextField.onTap in RichTextEditor.
    final scheme = Theme.of(context).colorScheme;
    final linkStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary,
    );
    final tagStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.tertiary,
    );

    // Tags inside links are already excluded by the parser, so the two kinds
    // of span never overlap.
    final styled = <(ParsedToken, TextStyle)>[
      for (final t in links) (t, linkStyle),
      for (final t in tags) (t, tagStyle),
    ]..sort((a, b) => a.$1.start.compareTo(b.$1.start));

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final (token, tokenStyle) in styled) {
      if (token.start > lastEnd) {
        spans.add(
          TextSpan(text: text.substring(lastEnd, token.start), style: style),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(token.start, token.end),
          style: tokenStyle,
        ),
      );
      lastEnd = token.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: style));
    }

    return TextSpan(children: spans, style: style);
  }
}
