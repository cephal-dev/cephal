import 'package:Cephal/utils/block_parser.dart';

import 'package:flutter/services.dart';

/// Backspace right after a `[[link]]` or `((block ref))` deletes all of it,
/// and Delete right before it too (FR-5.6). It works on the text change, so it
/// covers hardware keys and soft keyboards alike.
class AtomDeleteFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!oldValue.selection.isCollapsed || !newValue.selection.isCollapsed) {
      return newValue;
    }
    final old = oldValue.text;
    if (old.length - newValue.text.length != 1) return newValue;
    final cursor = oldValue.selection.baseOffset;
    if (cursor < 0) return newValue;

    ParsedToken? atom;
    if (newValue.selection.baseOffset == cursor - 1 &&
        cursor <= old.length &&
        newValue.text == old.replaceRange(cursor - 1, cursor, '')) {
      atom = BlockParser.atomEndingAt(old, cursor);
    } else if (newValue.selection.baseOffset == cursor &&
        cursor < old.length &&
        newValue.text == old.replaceRange(cursor, cursor + 1, '')) {
      atom = BlockParser.atomStartingAt(old, cursor);
    }
    if (atom == null) return newValue;

    return TextEditingValue(
      text: old.replaceRange(atom.start, atom.end, ''),
      selection: TextSelection.collapsed(offset: atom.start),
    );
  }
}
