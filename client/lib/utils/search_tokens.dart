/// Reads the raw text of the home search bar, where `#tag` words are turned
/// into tag filters (FR-6.5), `key:value` words into property filters
/// (FR-2.9), and the rest is a full-text query. A `-` before a tag or a
/// property excludes it (FR-8.6); see `SearchSyntax` for the rest of the
/// query syntax in the text.
class SearchTokens {
  SearchTokens._();

  static bool _endsWithSpace(String q) => RegExp(r'\s$').hasMatch(q);

  static bool _isTag(String token) => token.length > 1 && token.startsWith('#');

  /// The words to search for: every `#...` word is left out, and so are the
  /// excluded words and `OR` of a query that does not read yet.
  static String text(String query) => query
      .split(RegExp(r'\s+'))
      .where(
        (w) =>
            w.isNotEmpty &&
            !w.startsWith('#') &&
            !(w.length > 1 && w.startsWith('-')) &&
            w != 'OR',
      )
      .join(' ');

  /// The tag being typed (without `#` and a `-` before it), or null when the
  /// cursor is not on a `#word`. A lone `#` gives an empty prefix.
  static String? typingTag(String query) {
    if (query.isEmpty || _endsWithSpace(query)) return null;
    // A `-` or parentheses before the `#` are no part of the tag.
    final last = query
        .split(RegExp(r'\s+'))
        .last
        .replaceFirst(RegExp(r'^-?\(*'), '');
    return last.startsWith('#') ? last.substring(1).toLowerCase() : null;
  }

  /// The tag just finished with a space after a `-` (without `-#`), or null.
  static String? finishedExcludedTag(String query) {
    if (!_endsWithSpace(query)) return null;
    final last = query.trim().split(RegExp(r'\s+')).last;
    return last.startsWith('-') && _isTag(last.substring(1))
        ? last.substring(2).toLowerCase()
        : null;
  }

  /// Whether the last word, finished or being typed, starts with `-`.
  static bool lastExcluded(String query) {
    final words = query.trim().split(RegExp(r'\s+'));
    return words.last.startsWith('-');
  }

  /// Whether the last word may become a chip: not when it follows `OR` or
  /// sits in an open parenthesis, where it belongs to the text's query.
  static bool chipAllowed(String query) {
    final words = query.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return false;
    final last = words.last;
    if (last.startsWith('(') || last.startsWith('-(')) return false;
    if (words.length > 1 && words[words.length - 2] == 'OR') return false;
    final before = query.trimRight();
    final rest = before.substring(0, before.length - last.length);
    return '('.allMatches(rest).length <= ')'.allMatches(rest).length;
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

  // ---------------------------------------------------------------------------
  // Property filters (FR-2.9): `key:value`, `key:"two words"`, `key:`
  // ---------------------------------------------------------------------------

  /// A key, after an optional `-` and opening parentheses (no part of it).
  static const _key = r'-?\(*([^\s#:"()\-][^\s#:"()]*)';

  /// A property filter at the end of the query, being typed: the value may
  /// be empty, and a quoted value may hold spaces.
  static final _typingProperty = RegExp(
    '(?:^|\\s)$_key:(?:"([^"]*)|([^\\s"]*))\$',
  );

  /// A property filter finished with a space or a tab.
  static final _finishedProperty = RegExp(
    '(?:^|\\s)$_key:(?:"([^"]*)"|([^\\s"]*))\\s\$',
  );

  static ({String key, String value, int start})? _property(
    RegExp pattern,
    String query,
  ) {
    final m = pattern.firstMatch(query);
    if (m == null) return null;
    // The match may start with the space before the key.
    final start = m.start + (m.group(0)!.startsWith(RegExp(r'\s')) ? 1 : 0);
    return (key: m[1]!, value: (m[2] ?? m[3] ?? '').trim(), start: start);
  }

  /// The property filter being typed: its key and the value typed so far, or
  /// null when the cursor is not on a `key:` word.
  static ({String key, String value})? typingProperty(String query) {
    final p = _property(_typingProperty, query);
    return p == null ? null : (key: p.key, value: p.value);
  }

  /// The property filter just finished with a space or a tab, or null. An
  /// empty value stands for "has the property".
  static ({String key, String value})? finishedProperty(String query) {
    final p = _property(_finishedProperty, query);
    return p == null ? null : (key: p.key, value: p.value);
  }

  /// [query] without the property filter at its end (finished or being
  /// typed), keeping a trailing space when text is left.
  static String dropProperty(String query) {
    final p =
        _property(_finishedProperty, query) ??
        _property(_typingProperty, query);
    if (p == null) return query;
    final rest = query.substring(0, p.start).trimRight();
    return rest.isEmpty ? '' : '$rest ';
  }
}
