import 'dart:convert';

import 'package:Cephal/utils/block_parser.dart';

/// Keeps the text of a web page from being read as Cephal's own syntax
/// (FR-9.8): a page never makes a link to a note, a block reference or a tag
/// by accident. See [BlockParser] for what each looks like.
class PageSyntax {
  PageSyntax._();

  // A code span, the address of a named link, or an address in the text.
  static final _special = RegExp(
    r'(`[^`\n]+`)|(?<=\]\()https?://[^\s)]*|https?://[^\s()\[\]]*',
  );

  static final _twoOpen = RegExp(r'\[(?=\[)');
  static final _twoClose = RegExp(r'\](?=\])');
  static final _reference = RegExp(r'\(\(([A-Za-z0-9-]+)\)\)');
  static final _twoParentheses = RegExp(r'\((?=\()');
  static final _tag = RegExp(r'(?<![\w/])#([\p{L}\p{N}_-])', unicode: true);

  /// A [line] of a page's Markdown (not one of a code block) with nothing
  /// left in it that is a link, a reference or a tag.
  ///
  /// - `[[`, `]]` and `((` are broken by a space, and `))` where it closes a
  ///   reference: elsewhere it is harmless, and common (`(see (a))`,
  ///   `([text](address))`).
  /// - A `#` before a word is followed by [BlockParser.tagBreak], which does
  ///   not show. In a code span it is a space instead: code is there to be
  ///   copied, and a character nobody sees would break it with no clue why.
  /// - An address stays the same address: the first character after its `#`
  ///   is percent-encoded, only where a tag would start.
  static String plain(String line) {
    final out = StringBuffer();
    var last = 0;
    for (final m in _special.allMatches(line)) {
      out.write(_text(line.substring(last, m.start), BlockParser.tagBreak));
      out.write(m[1] == null ? _address(m[0]!) : _text(m[0]!, ' '));
      last = m.end;
    }
    out.write(_text(line.substring(last), BlockParser.tagBreak));
    return out.toString();
  }

  static String _text(String text, String afterHash) => text
      .replaceAll(_twoOpen, '[ ')
      .replaceAll(_twoClose, '] ')
      .replaceAllMapped(_reference, (m) => '( (${m[1]}) )')
      .replaceAll(_twoParentheses, '( ')
      .replaceAllMapped(_tag, (m) => '#$afterHash${m[1]}');

  static String _address(String address) => address.replaceAllMapped(_tag, (m) {
    final first = [
      for (final byte in utf8.encode(m[1]!))
        '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
    ];
    return '#${first.join()}';
  });

  static final _brackets = RegExp(r'[\[\]]');
  static final _titleReference = RegExp(r'\({2,}([A-Za-z0-9-]+)\){2,}');
  static final _titleTag = RegExp(
    r'(?<![\w/])#+(?=[\p{L}\p{N}_-])',
    unicode: true,
  );

  /// The title of a page as a note's title. A title is also typed, in a
  /// `[[link]]` or to go to its note, so nothing invisible is put in it: the
  /// signs go, as the brackets of any imported title do (`Issue #12` becomes
  /// `Issue 12`).
  static String title(String text) =>
      text
          .replaceAll(_brackets, '')
          .replaceAllMapped(_titleReference, (m) => '(${m[1]})')
          .replaceAll(_titleTag, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
}
