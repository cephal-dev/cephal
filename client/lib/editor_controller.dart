import 'package:flutter/material.dart';

/// Simple model for a bold span (start is inclusive, end is exclusive)
class BoldSpan {
  int start;
  int end;
  BoldSpan(this.start, this.end);
}

/// A custom TextEditingController that paints multiple styles
class RichTextEditingController extends TextEditingController {
  final TextStyle baseStyle;
  final List<BoldSpan> _boldSpans = [];

  String _lastText = '';

  RichTextEditingController({required this.baseStyle}) {
    addListener(_onTextChanged);
  }

  void toggleBold(int start, int end) {
    if (start > end) {
      final t = start;
      start = end;
      end = t;
    }
    if (start == end) return;

    final existingCover = _coveredByBold(start, end);
    if (existingCover) {
      _removeBoldRange(start, end);
    } else {
      _addBoldRange(start, end);
    }
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    bool? withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    _normalizeSpans(text.length);

    final children = <TextSpan>[];
    int index = 0;

    for (final span in _boldSpans) {
      if (span.start > index) {
        children.add(TextSpan(
          text: text.substring(index, span.start),
          style: baseStyle,
        ));
      }
      children.add(TextSpan(
        text: text.substring(span.start, span.end),
        style: baseStyle.merge(const TextStyle(
          fontWeight: FontWeight.bold,
          color: Colors.black, // force black text
        )),
      ));
      index = span.end;
    }

    if (index < text.length) {
      children.add(TextSpan(
        text: text.substring(index),
        style: baseStyle,
      ));
    }

    return TextSpan(style: baseStyle, children: children);
  }

  // === internals (same as before) ===
  void _onTextChanged() {
    final newText = text;
    if (_lastText == newText) return;
    _lastText = newText;
  }

  bool _coveredByBold(int start, int end) {
    for (final s in _boldSpans) {
      if (start >= s.start && end <= s.end) return true;
    }
    return false;
  }

  void _removeBoldRange(int start, int end) {
    _boldSpans.removeWhere((s) => start >= s.start && end <= s.end);
  }

  void _addBoldRange(int start, int end) {
    _boldSpans.add(BoldSpan(start, end));
  }

  void _normalizeSpans(int textLen) {
    _boldSpans.removeWhere((s) => s.start >= textLen || s.end > textLen);
  }
}
