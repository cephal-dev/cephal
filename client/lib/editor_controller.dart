import 'package:flutter/material.dart';

class HeadingSpan {
  int start;
  int end;
  TextStyle style;
  HeadingSpan(this.start, this.end, this.style);
}

class RichTextEditingController extends TextEditingController {
  final List<HeadingSpan> spans = [];

  RichTextEditingController({String? text}) : super(text: text) {
    addListener(_handleTextChange);
  }

  void _handleTextChange() {
    print(text);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final lines = text.split('\n');
    final children = <TextSpan>[];

    for (final line in lines) {
      if (line.startsWith('# ')) {
        final markerLength = 2;
        final headerText = line.substring(markerLength);
        children.add(
          TextSpan(
            text: '# ',
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
        );
        children.add(
          TextSpan(
            text: headerText,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      } else {
        children.add(
          TextSpan(
            text: line,
            style: style,
          ),
        );
      }
      children.add(const TextSpan(text: '\n'));
    }

    return TextSpan(style: style, children: children);
  }
}

