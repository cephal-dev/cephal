/// Find and replace inside the open note (FR-3.23): the text side, without
/// any widget, so that it can be tested on its own.
library;

/// One occurrence of the searched text: in the block at [block] (its index in
/// the list of texts searched), from [start] to [end].
class FindMatch {
  const FindMatch(this.block, this.start, this.end);

  final int block;
  final int start;
  final int end;

  /// Comes before [other] in reading order.
  bool isBefore(int otherBlock, int otherOffset) =>
      block < otherBlock || (block == otherBlock && start < otherOffset);

  @override
  bool operator ==(Object other) =>
      other is FindMatch &&
      other.block == block &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(block, start, end);

  @override
  String toString() => 'FindMatch($block, $start, $end)';
}

class FindReplace {
  FindReplace._();

  /// The pattern for [query]: matched literally, never as a regular
  /// expression. Null for an empty query, which matches nothing.
  static RegExp? _pattern(String query, bool caseSensitive) =>
      query.isEmpty
          ? null
          : RegExp(RegExp.escape(query), caseSensitive: caseSensitive);

  /// Every occurrence of [query] in [texts], in reading order. Occurrences do
  /// not overlap: "aa" is found once in "aaa".
  static List<FindMatch> find(
    List<String> texts,
    String query, {
    bool caseSensitive = false,
  }) {
    final pattern = _pattern(query, caseSensitive);
    if (pattern == null) return const [];
    return [
      for (var i = 0; i < texts.length; i++)
        for (final m in pattern.allMatches(texts[i]))
          if (m.end > m.start) FindMatch(i, m.start, m.end),
    ];
  }

  /// [text] with the occurrence [match] replaced by [replacement].
  static String replaceOne(String text, FindMatch match, String replacement) =>
      text.replaceRange(match.start, match.end, replacement);

  /// [text] with every occurrence of [query] replaced. The replacement is
  /// taken as it is: `$1` or `\` in it are not special.
  static String replaceAll(
    String text,
    String query,
    String replacement, {
    bool caseSensitive = false,
  }) {
    final pattern = _pattern(query, caseSensitive);
    if (pattern == null) return text;
    return text.replaceAllMapped(pattern, (_) => replacement);
  }

  /// The index in [matches] to show after the list changed: the first match
  /// at or after [block] / [offset], wrapping to the first one. -1 when there
  /// is none.
  static int indexFrom(List<FindMatch> matches, int block, int offset) {
    if (matches.isEmpty) return -1;
    for (var i = 0; i < matches.length; i++) {
      if (!matches[i].isBefore(block, offset)) return i;
    }
    return 0;
  }
}
