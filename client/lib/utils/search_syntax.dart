import 'package:Cephal/query/query_syntax.dart';

/// The query syntax of FR-8.6 in the text of the home search bar, once tags
/// and properties have become chips: `-word`, `"exact phrase"`, `OR`,
/// parentheses, `created:` / `modified:` with a date, a comparison, a range
/// or `30d`, and the tags and properties written inside a group.
///
/// Text without any of these is plain words, searched as before. Text with
/// them is read as a query of notes: the notes it keeps limit the search,
/// and its words not excluded are what the full-text search looks for.
class SearchSyntax {
  SearchSyntax._();

  /// The query's own words, which the search bar does not take: written
  /// there they are plain text.
  static const _queryOnly = {
    'is',
    'due',
    'in',
    'sort',
    'limit',
    'view',
    'group',
    'show',
  };

  static final _space = RegExp(r'\s+');

  /// Whether [text] uses more than plain words.
  static bool isStructured(String text) {
    for (final word in text.trim().split(_space)) {
      if (word.isEmpty) continue;
      if (word == 'OR' ||
          word.contains('(') ||
          word.contains(')') ||
          word.contains('"') ||
          (word.length > 1 && word.startsWith('-') && word[1] != '-')) {
        return true;
      }
      final colon = word.indexOf(':');
      if (colon > 0) {
        final key = word.substring(0, colon).toLowerCase();
        if (key == 'created' || key == 'modified') return true;
      }
    }
    return false;
  }

  /// [text] read as a query of notes, or null when it is plain words or
  /// does not read (a parenthesis still open: the search goes on as plain
  /// words meanwhile). [keys] are the property keys in use, lower case: a
  /// `key:value` of another key is plain text, as in the search bar. A tag
  /// still being typed at the end is left out until it is finished.
  static ParsedQuery? parse(String text, {Set<String> keys = const {}}) {
    if (!isStructured(text)) return null;
    final words = text.split(RegExp(r'(?<=\s)|(?=\s)'));
    // The word being typed at the end: a tag there is not one yet.
    if (!RegExp(r'\s$').hasMatch(text) && words.isNotEmpty) {
      final last = words.last;
      if (RegExp(r'^-?\(*#').hasMatch(last)) words.removeLast();
    }
    final source = words.map((w) => _plain(w, keys)).join();
    if (source.trim().isEmpty) return null;
    final (query, _) = ParsedQuery.tryParse(source);
    if (query == null || query.kind != QueryKind.notes) return null;
    if (query.filter is Everything) return null;
    return query;
  }

  /// [word] quoted when the search bar does not read it as a query term:
  /// one of the query's own words, or a property no note has.
  static String _plain(String word, Set<String> keys) {
    final m = RegExp(
      r'^(-?\(*)([^\s#:"()\-][^\s#:"()]*):(.*)$',
    ).firstMatch(word);
    if (m == null || m[3]!.startsWith('//')) return word;
    final key = m[2]!.toLowerCase();
    if (key == 'created' || key == 'modified') return word;
    if (!_queryOnly.contains(key) && keys.contains(key)) return word;
    // Closing parentheses stay outside the quotes.
    final rest = '${m[2]}:${m[3]}';
    final close = RegExp(r'\)*$').firstMatch(rest)![0]!;
    final inner = rest.substring(0, rest.length - close.length);
    return '${m[1]}"${inner.replaceAll('"', '')}"$close';
  }

  /// The words and phrases [query] looks for and does not exclude: what the
  /// full-text search shows, any of them in a block.
  static List<String> wantedWords(ParsedQuery query) {
    final found = <String>[];
    void walk(QueryExpr e) {
      switch (e) {
        case AllOf(:final parts) || AnyOf(:final parts):
          parts.forEach(walk);
        case WordTerm(:final word):
          found.add(word);
        case PhraseTerm(:final phrase):
          found.add(phrase);
        default:
          break;
      }
    }

    walk(query.filter);
    return found;
  }
}
