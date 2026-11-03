/// A span of text matched by [BlockParser], with its offsets in the source.
class ParsedToken {
  /// Offset of the first character of the whole token (e.g. the first `[`).
  final int start;

  /// Offset just after the last character of the token.
  final int end;

  /// The meaningful part without delimiters (note title, tag, block id).
  final String value;

  const ParsedToken(this.start, this.end, this.value);

  @override
  bool operator ==(Object other) =>
      other is ParsedToken &&
      other.start == start &&
      other.end == end &&
      other.value == value;

  @override
  int get hashCode => Object.hash(start, end, value);

  @override
  String toString() => 'ParsedToken($start, $end, $value)';
}

/// Single place that knows the inline syntaxes of Cephal:
/// `[[Note Title]]`, `#tag` / `#topic/subtopic` and `((block-id))`.
class BlockParser {
  BlockParser._();

  static final _linkPattern = RegExp(r'\[\[([^\]\n]+)\]\]');

  // A tag starts at the beginning of the text or after a non-word character,
  // contains letters, digits, `_`, `-`, and `/` between segments.
  static final _tagPattern = RegExp(
    r'(?<![\w/])#([\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*)',
    unicode: true,
  );

  static final _blockRefPattern = RegExp(r'\(\(([A-Za-z0-9-]+)\)\)');

  /// Every `[[...]]` span in [text], in order.
  static List<ParsedToken> parseLinks(String text) => _tokens(_linkPattern, text);

  /// Note titles referenced by `[[...]]` in [text], trimmed, in order, with
  /// duplicates preserved. Empty titles are skipped.
  static List<String> extractLinkTitles(String text) =>
      parseLinks(text)
          .map((t) => t.value.trim())
          .where((t) => t.isNotEmpty)
          .toList();

  /// The title of the `[[...]]` span that contains [offset], or null.
  static String? linkTitleAtOffset(String text, int offset) {
    for (final token in parseLinks(text)) {
      if (offset > token.start && offset <= token.end) return token.value;
    }
    return null;
  }

  /// Every `#tag` span in [text], in order. [ParsedToken.value] has no `#`.
  static List<ParsedToken> parseTags(String text) => _tokens(_tagPattern, text);

  /// Distinct tags in [text], lower-cased, in order of first appearance.
  static List<String> extractTags(String text) {
    final seen = <String>{};
    return [
      for (final token in parseTags(text))
        if (seen.add(token.value.toLowerCase())) token.value.toLowerCase(),
    ];
  }

  /// Every `((block-id))` span in [text], in order.
  static List<ParsedToken> parseBlockRefs(String text) =>
      _tokens(_blockRefPattern, text);

  /// Distinct block ids referenced by `((...))` in [text].
  static List<String> extractBlockRefIds(String text) =>
      parseBlockRefs(text).map((t) => t.value).toSet().toList();

  /// Returns [text] with every `[[oldTitle]]` replaced by `[[newTitle]]`
  /// (titles compared case-insensitively, ignoring surrounding spaces).
  static String renameLink(String text, String oldTitle, String newTitle) {
    final old = oldTitle.trim().toLowerCase();
    return text.replaceAllMapped(_linkPattern, (m) {
      return m.group(1)!.trim().toLowerCase() == old ? '[[$newTitle]]' : m[0]!;
    });
  }

  static List<ParsedToken> _tokens(RegExp pattern, String text) => [
    for (final m in pattern.allMatches(text))
      ParsedToken(m.start, m.end, m.group(1)!),
  ];
}
