import 'package:Cephal/models/block.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// The kind of a block beyond headings and bullets: quote, code, numbered item
/// or to-do item. Null when the block is none of them.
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
/// `1. ` a numbered item, ` ``` ` a code block (FR-3.9 to FR-3.11) and
/// `[ ] ` / `[x] ` a to-do item, unchecked or checked (FR-3.20; typed after a
/// `- ` it makes `- [ ] `).
class KindFormatter extends TextInputFormatter {
  final KindState kindState;

  /// When it returns true the text is left alone (the note title, or a block
  /// that is already code).
  final bool Function()? disabled;

  KindFormatter(this.kindState, {this.disabled});

  static final _numbered = RegExp(r'^\d+\. ');
  static final _todo = RegExp(r'^\[( |x|X)?\] ');

  /// [value] without its first [count] characters, the caret moved with them.
  static TextEditingValue _strip(TextEditingValue value, int count) {
    final caret = (value.selection.baseOffset - count).clamp(
      0,
      value.text.length - count,
    );
    return TextEditingValue(
      text: value.text.substring(count),
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (disabled?.call() ?? false) return newValue;
    final text = newValue.text;

    if (text.startsWith('> ')) {
      kindState.kind = BlockType.quote;
      return _strip(newValue, 2);
    }

    final todo = _todo.firstMatch(text);
    if (todo != null) {
      final checked = todo.group(1)?.toLowerCase() == 'x';
      kindState.kind = checked ? BlockType.todoDone : BlockType.todoItem;
      return _strip(newValue, todo.end);
    }

    final numbered = _numbered.firstMatch(text);
    if (numbered != null) {
      kindState.kind = BlockType.numberedItem;
      return _strip(newValue, numbered.end);
    }

    if (text.startsWith('```')) {
      kindState.kind = BlockType.code;
      // Anything after the fence (a language name) is dropped.
      return const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    return newValue;
  }
}
