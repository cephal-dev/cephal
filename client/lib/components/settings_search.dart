/// Finding a setting by its words (FR-14.6): every word of the query must
/// start a word of the setting's text, accents and case left aside, so
/// "verr" finds "Verrouillage" and "theme" finds "Thème".
class SettingsSearch {
  SettingsSearch._();

  static const _accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'å': 'a', //
    'ç': 'c',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'î': 'i', 'ï': 'i', 'í': 'i', 'ì': 'i',
    'ô': 'o', 'ö': 'o', 'ó': 'o', 'ò': 'o', 'õ': 'o',
    'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
    'ÿ': 'y', 'ñ': 'n', 'œ': 'oe', 'æ': 'ae',
  };

  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// [text] in lower case, without accents.
  static String fold(String text) {
    final lower = text.toLowerCase();
    final out = StringBuffer();
    for (final rune in lower.runes) {
      final c = String.fromCharCode(rune);
      out.write(_accents[c] ?? c);
    }
    return out.toString();
  }

  /// The words of [text], folded.
  static List<String> words(String text) => [
    for (final m in _word.allMatches(fold(text))) m.group(0)!,
  ];

  /// Whether each word of [query] starts a word of [text]; false for an
  /// empty query.
  static bool matches(String query, String text) {
    final wanted = words(query);
    if (wanted.isEmpty) return false;
    final have = words(text);
    return wanted.every((w) => have.any((h) => h.startsWith(w)));
  }
}
