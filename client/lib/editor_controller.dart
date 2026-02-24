import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:client/theme/theme_config.dart';
import 'package:client/theme/theme_provider.dart';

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
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDarkMode = themeProvider.isDarkMode;
    final lines = text.split('\n');
    final children = <TextSpan>[];

    for (final line in lines) {
      if (line.startsWith('# ')) {
        final markerLength = 2;
        final headerText = line.substring(markerLength);
        children.add(
          TextSpan(
            text: '# ',
            style: isDarkMode
                ? AppTheme.editorHeader1Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader1Style,
          ),
        );
        children.add(
          TextSpan(
            text: headerText,
            style: isDarkMode
                ? AppTheme.editorHeader1Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader1Style.copyWith(color: Colors.black),
          ),
        );
      } else if (line.startsWith('## ')) {
        final markerLength = 3;
        final headerText = line.substring(markerLength);
        children.add(
          TextSpan(
            text: '## ',
            style: isDarkMode
                ? AppTheme.editorHeader2Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader2Style,
          ),
        );
        children.add(
          TextSpan(
            text: headerText,
            style: isDarkMode
                ? AppTheme.editorHeader2Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader2Style.copyWith(color: Colors.black),
          ),
        );
      } else if (line.startsWith('### ')) {
        final markerLength = 4;
        final headerText = line.substring(markerLength);
        children.add(
          TextSpan(
            text: '### ',
            style: isDarkMode
                ? AppTheme.editorHeader3Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader3Style,
          ),
        );
        children.add(
          TextSpan(
            text: headerText,
            style: isDarkMode
                ? AppTheme.editorHeader3Style.copyWith(color: Colors.white)
                : AppTheme.editorHeader3Style.copyWith(color: Colors.black),
          ),
        );
      } else {
        children.add(
          TextSpan(
            text: line,
            style: isDarkMode ? AppTheme.editorBodyStyleDark : style,
          ),
        );
      }
      children.add(const TextSpan(text: '\n'));
    }

    return TextSpan(style: style, children: children);
  }
}

