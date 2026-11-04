import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The kind of a block beyond headings and bullets: quote, code or numbered
/// item. Null when the block is none of them.
class KindState extends ChangeNotifier {
  BlockType? _kind;

  BlockType? get kind => _kind;

  set kind(BlockType? value) {
    if (_kind == value) return;
    _kind = value;
    notifyListeners();
  }
}

/// Markdown-style shortcuts typed at the start of a block: `> ` makes a quote,
/// `1. ` a numbered item and ` ``` ` a code block (FR-3.9 to FR-3.11).
class KindFormatter extends TextInputFormatter {
  final KindState kindState;

  /// When it returns true the text is left alone (the note title, or a block
  /// that is already code).
  final bool Function()? disabled;

  KindFormatter(this.kindState, {this.disabled});

  static final _numbered = RegExp(r'^\d+\. ');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final text = newValue.text;

    if (text.startsWith('> ')) {
      kindState.kind = BlockType.quote;
      return TextEditingValue(text: text.substring(2));
    }

    final numbered = _numbered.firstMatch(text);
    if (numbered != null) {
      kindState.kind = BlockType.numberedItem;
      return TextEditingValue(text: text.substring(numbered.end));
    }

    if (text.startsWith('```')) {
      kindState.kind = BlockType.code;
      // Anything after the fence (a language name) is dropped.
      return const TextEditingValue();
    }
    return newValue;
  }
}
