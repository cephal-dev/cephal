import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:flutter/material.dart';

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  CustomTextController(HeaderState headerState) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  /// Code blocks are shown as typed: no link, tag or reference styling.
  bool _plain = false;

  set plain(bool value) {
    if (_plain == value) return;
    _plain = value;
    notifyListeners();
  }

  /// To-do items show their `@date` in a colour of its own, red once past
  /// (FR-3.22).
  bool _styleDue = false;

  set styleDue(bool value) {
    if (_styleDue == value) return;
    _styleDue = value;
    notifyListeners();
  }

  /// Normalised titles (`NoteTitles.normalize`) of the links that point to no
  /// note (FR-5.7); they are drawn differently.
  Set<String> _unresolvedLinks = {};

  set unresolvedLinks(Set<String> titles) {
    if (_unresolvedLinks.length == titles.length &&
        _unresolvedLinks.containsAll(titles)) {
      return;
    }
    _unresolvedLinks = titles;
    notifyListeners();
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
    if (_plain) return TextSpan(text: text, style: style);
    final links = BlockParser.parseLinks(text);
    final tags = BlockParser.parseTags(text);
    final refs = BlockParser.parseBlockRefs(text);

    final due = _styleDue ? TaskDue.parse(text) : null;

    if (links.isEmpty && tags.isEmpty && refs.isEmpty && due == null) {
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
    final unresolvedStyle = linkStyle.copyWith(
      color: scheme.error,
      decorationColor: scheme.error,
      decorationStyle: TextDecorationStyle.dashed,
    );
    final refStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.tertiary,
      fontStyle: FontStyle.italic,
    );
    final tagStyle = (style ?? const TextStyle()).copyWith(
      color: scheme.tertiary,
    );

    // Tags inside links are already excluded by the parser, so the two kinds
    // of span never overlap.
    final styled = <(ParsedToken, TextStyle)>[
      for (final t in links)
        (
          t,
          _unresolvedLinks.contains(NoteTitles.normalize(t.value))
              ? unresolvedStyle
              : linkStyle,
        ),
      for (final t in tags) (t, tagStyle),
      // A reference inside a sentence stays visible as such; a block that is
      // only a reference is drawn as a card instead.
      for (final t in refs) (t, refStyle),
      if (due != null)
        (
          ParsedToken(due.start, due.end, text.substring(due.start, due.end)),
          (style ?? const TextStyle()).copyWith(
            color: due.isOverdue() ? scheme.error : scheme.secondary,
            fontWeight: FontWeight.w600,
          ),
        ),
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
