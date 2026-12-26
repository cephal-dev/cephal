import 'package:Cephal/utils/block_parser.dart';

/// A word of a block to check (FR-3.25), with its place in the text.
typedef SpellWord = (int start, int end, String word);

/// Cuts a block into the words the spell checker looks at (FR-3.25). Code,
/// links, block references, tags and URLs are left out; so are words with a
/// digit, single letters and words in camelCase (names, identifiers).
class SpellWords {
  SpellWords._();

  // Letters, with apostrophes and hyphens inside: `l'homme`, `peut-être`.
  static final _word = RegExp(
    r"[\p{L}\p{M}]+(?:['’\-][\p{L}\p{M}]+)*",
    unicode: true,
  );
  static final _code = RegExp(r'`[^`\n]+`');
  static final _url = RegExp(r'(?:https?://|www\.)\S+|\S+@\S+\.\S+');
  static final _namedLinkUrl = RegExp(
    r'\]\(('
    '${BlockParser.linkAddress}'
    r')\)',
  );
  static final _digit = RegExp(r'\d');
  static final _innerCapital = RegExp(r'\p{Ll}\p{Lu}', unicode: true);

  static List<SpellWord> of(String text) {
    if (text.isEmpty) return const [];
    final skipped = <(int, int)>[
      for (final m in _code.allMatches(text)) (m.start, m.end),
      for (final m in _url.allMatches(text)) (m.start, m.end),
      for (final m in _namedLinkUrl.allMatches(text)) (m.start, m.end),
      for (final t in BlockParser.parseLinks(text)) (t.start, t.end),
      for (final t in BlockParser.parseBlockRefs(text)) (t.start, t.end),
      for (final t in BlockParser.parseTags(text)) (t.start, t.end),
    ];
    bool inSkipped(int start, int end) =>
        skipped.any((s) => start < s.$2 && end > s.$1);
    return [
      for (final m in _word.allMatches(text))
        if (m.end - m.start > 1 &&
            !inSkipped(m.start, m.end) &&
            !_digit.hasMatch(m[0]!) &&
            !_innerCapital.hasMatch(m[0]!) &&
            !_touchesDigit(text, m.start, m.end))
          (m.start, m.end, m[0]!),
    ];
  }

  /// `3e`, `2nd` or `x86`: a word glued to a number is not one to check.
  static bool _touchesDigit(String text, int start, int end) =>
      (start > 0 && _digit.hasMatch(text[start - 1])) ||
      (end < text.length && _digit.hasMatch(text[end]));

  /// Elided articles and pronouns of French, checked apart from the word
  /// they are glued to (`l'homme` is `homme`).
  static const elisions = {
    'l',
    'd',
    'j',
    'm',
    'n',
    's',
    't',
    'c',
    'qu',
    'jusqu',
    'lorsqu',
    'puisqu',
    'quoiqu',
    'presqu',
    'quelqu',
  };

  /// The ways [word] can be correct: itself, its typographic apostrophe made
  /// straight, the word after an elision, or each part of a hyphenated word.
  static List<List<String>> readings(String word) {
    final straight = word.replaceAll('’', "'");
    final result = <List<String>>[
      [word],
      if (straight != word) [straight],
    ];
    final apostrophe = straight.indexOf("'");
    if (apostrophe > 0 &&
        elisions.contains(straight.substring(0, apostrophe).toLowerCase())) {
      result.add([straight.substring(apostrophe + 1)]);
    }
    if (straight.contains('-')) {
      result.add(straight.split('-').where((p) => p.length > 1).toList());
    }
    return result;
  }
}
