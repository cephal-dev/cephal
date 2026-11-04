/// Reads the raw text of the home search bar, where `#tag` words are turned
/// into tag filters (FR-6.5) and the rest is a full-text query.
class SearchTokens {
  SearchTokens._();

  static bool _endsWithSpace(String q) => RegExp(r'\s$').hasMatch(q);

  static bool _isTag(String token) => token.length > 1 && token.startsWith('#');

  /// The words to search for: every `#...` word is left out.
  static String text(String query) => query
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.startsWith('#'))
      .join(' ');

  /// The tag being typed (without `#`), or null when the cursor is not on a
  /// `#word`. A lone `#` gives an empty prefix.
  static String? typingTag(String query) {
    if (query.isEmpty || _endsWithSpace(query)) return null;
    final last = query.split(RegExp(r'\s+')).last;
    return last.startsWith('#') ? last.substring(1).toLowerCase() : null;
  }

  /// The tag just finished with a space or a tab (without `#`), or null.
  static String? finishedTag(String query) {
    if (!_endsWithSpace(query)) return null;
    final words = query.trim().split(RegExp(r'\s+'));
    final last = words.last;
    return _isTag(last) ? last.substring(1).toLowerCase() : null;
  }

  /// [query] without its last word, keeping a trailing space when text is left
  /// so the user can go on typing.
  static String dropLastWord(String query) {
    final trimmed = query.trimRight();
    final cut = trimmed.lastIndexOf(RegExp(r'\s'));
    return cut < 0 ? '' : '${trimmed.substring(0, cut).trimRight()} ';
  }
}
