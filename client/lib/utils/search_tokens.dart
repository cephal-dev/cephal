/// Reads the raw text of the home search bar, where `#tag` words are turned
/// into tag filters (FR-6.5), `key:value` words into property filters
/// (FR-2.9), and the rest is a full-text query.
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

  // ---------------------------------------------------------------------------
  // Property filters (FR-2.9): `key:value`, `key:"two words"`, `key:`
  // ---------------------------------------------------------------------------

  static const _key = r'([^\s#:"]+)';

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
