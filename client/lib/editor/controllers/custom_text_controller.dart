import 'package:client/editor/formatters/header.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class CustomTextController extends TextEditingController {
  late HeaderState headerState;

  /// Called when the user taps a [[Note Title]] link span.
  final Future<void> Function(String noteTitle)? onLinkTapped;

  CustomTextController(HeaderState headerState, {this.onLinkTapped}) {
    this.headerState = headerState;
    headerState.addListener(() {
      notifyListeners();
    });
  }

  static final _linkPattern = RegExp(r'\[\[([^\]\n]+)\]\]');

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

    final linkStyle = (style ?? const TextStyle()).copyWith(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: Theme.of(context).colorScheme.primary,
    );

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in matches) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: text.substring(lastEnd, match.start),
          style: style,
        ));
      }
      final noteTitle = match.group(1)!;
      spans.add(TextSpan(
        text: '[[${noteTitle}]]',
        style: linkStyle,
        recognizer: TapGestureRecognizer()
          ..onTap = () => onLinkTapped?.call(noteTitle),
      ));
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: style));
    }

    return TextSpan(children: spans, style: style);
  }
}
