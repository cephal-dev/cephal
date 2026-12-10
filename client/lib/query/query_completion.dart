import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/property_search.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/query/query_syntax.dart';

/// What the word under the caret of a query is (FR-8.6).
enum CompletionKind {
  /// `#ta`: a tag.
  tag,

  /// `st`: one of the query's words (`is:`, `due:` ...) or a property key.
  word,

  /// `key:va`: a value of the key.
  value,
}

/// The word of a query being typed at the caret: [start] to [end] is what a
/// suggestion replaces (a leading `-` stays), [typed] what is written of it
/// before the caret.
class CompletionSlot {
  const CompletionSlot({
    required this.kind,
    required this.start,
    required this.end,
    required this.typed,
    this.key,
  });

  final CompletionKind kind;
  final int start;
  final int end;

  /// For a tag, without `#`; for a value, without the key, its `:` and an
  /// opening quote.
  final String typed;

  /// For a value: the key as typed.
  final String? key;

  /// The word at [caret] of [text], or null where nothing is completed: in a
  /// quoted phrase, after a comparison sign, on a link, on `OR`, or between
  /// words.
  static CompletionSlot? at(String text, int caret) {
    if (caret < 0 || caret > text.length) return null;
    final word = _wordAt(text, caret);
    if (word == null) return null;
    final (start, end) = word;
    final typed = text.substring(start, caret);
    if (typed.isEmpty || typed.startsWith('"') || typed == 'OR') return null;

    if (typed.startsWith('#')) {
      final tag = typed.substring(1);
      if (tag.contains(RegExp(r'[#"()]'))) return null;
      return CompletionSlot(
        kind: CompletionKind.tag,
        start: start,
        end: end,
        typed: tag,
      );
    }
    final colon = typed.indexOf(':');
    if (colon < 0) {
      if (typed.contains(RegExp(r'["()]'))) return null;
      return CompletionSlot(
        kind: CompletionKind.word,
        start: start,
        end: end,
        typed: typed,
      );
    }
    final key = typed.substring(0, colon);
    var value = typed.substring(colon + 1);
    if (key.isEmpty ||
        key.contains(RegExp(r'[#"()]')) ||
        value.startsWith('//')) {
      return null;
    }
    if (value.startsWith('"')) value = value.substring(1);
    // A comparison or a range is the user's own.
    if (value.startsWith(RegExp(r'[<>]')) || value.contains('..')) return null;
    if (value.contains('"')) return null;
    return CompletionSlot(
      kind: CompletionKind.value,
      start: start,
      end: end,
      typed: value,
      key: key,
    );
  }

  /// The bounds of the word of [text] holding [caret], read as the query's
  /// parser reads words: spaces and parentheses end one outside quotes, a
  /// leading `-` is not part of it. Null when [caret] is between words.
  static (int, int)? _wordAt(String text, int caret) {
    bool space(int at) => RegExp(r'\s').hasMatch(text[at]);
    var i = 0;
    while (i < text.length) {
      if (space(i) || text[i] == '(' || text[i] == ')') {
        i++;
        continue;
      }
      if (text[i] == '-' && i + 1 < text.length && !space(i + 1)) i++;
      final start = i;
      var quoted = false;
      while (i < text.length) {
        final c = text[i];
        if (c == '"') {
          quoted = !quoted;
        } else if (!quoted && (space(i) || c == '(' || c == ')')) {
          break;
        }
        i++;
      }
      if (caret >= start && caret <= i && i > start) return (start, i);
      if (start >= caret) return null;
    }
    return null;
  }
}

/// A completion offered for a [CompletionSlot].
class QuerySuggestion {
  const QuerySuggestion({
    required this.label,
    required this.insert,
    this.hint,
    this.finished = true,
  });

  /// What the list shows.
  final String label;

  /// The word that replaces the slot.
  final String insert;

  /// Which of the query's words it is ([QueryHint]), for a line of help.
  final QueryHint? hint;

  /// A whole term: a space follows it. A key or `is:` waits for its value.
  final bool finished;

  @override
  bool operator ==(Object other) =>
      other is QuerySuggestion && other.insert == insert;

  @override
  int get hashCode => insert.hashCode;

  @override
  String toString() => insert;
}

/// The help shown beside a suggested word.
enum QueryHint {
  kind,
  due,
  folder,
  root,
  created,
  modified,
  sort,
  limit,
  property,
  view,
  group,
  show,
}

/// Where the suggestions come from: the workspace, or a fake in tests.
abstract class CompletionSource {
  /// Tags starting with [prefix], most used first.
  Future<List<String>> tags(String prefix);

  /// The user's property keys, most used first.
  Future<List<String>> keys();

  /// The key in use that is [key] without case, or null.
  Future<String?> existingKey(String key);

  /// Values of [key] holding [typed], most used first.
  Future<List<String>> values(String key, String typed);

  /// The titles of the folders.
  Future<List<String>> folders();
}

/// The workspace's tags, properties and folders.
class DatabaseCompletionSource implements CompletionSource {
  const DatabaseCompletionSource();

  @override
  Future<List<String>> tags(String prefix) =>
      TagDatabase.instance.searchTags(prefix);

  @override
  Future<List<String>> keys() => PropertySearch.keys();

  @override
  Future<String?> existingKey(String key) => PropertySearch.existingKey(key);

  @override
  Future<List<String>> values(String key, String typed) =>
      PropertySearch.values(key, typed: typed);

  @override
  Future<List<String>> folders() async {
    final db = await BlockDatabase.instance.database;
    final rows = await db.rawQuery(
      '''
      SELECT DISTINCT c.content AS title
      FROM block b JOIN block_content c ON c.block_id = b.id
      WHERE b.type = ? AND c.content IS NOT NULL AND c.content != ''
      ORDER BY c.content COLLATE NOCASE
      ''',
      [BlockType.folder.name],
    );
    return [for (final r in rows) r['title'] as String];
  }
}

/// The autocompletion of a query (FR-8.6): tags, property keys and values,
/// and the query's own words.
class QueryCompletion {
  QueryCompletion([this.source = const DatabaseCompletionSource()]);

  final CompletionSource source;

  /// How many suggestions are offered at most.
  static const limit = 8;

  /// The query's words that take a value, with their help.
  static const words = {
    'is': QueryHint.kind,
    'due': QueryHint.due,
    'in': QueryHint.folder,
    'created': QueryHint.created,
    'modified': QueryHint.modified,
    'sort': QueryHint.sort,
    'limit': QueryHint.limit,
    'view': QueryHint.view,
    'group': QueryHint.group,
    'show': QueryHint.show,
  };

  /// Words that are no property keys.
  static const _reserved = words;

  static const _is = ['task', 'open', 'done', 'block'];
  static const _due = ['today', 'week', 'overdue', 'none'];
  static const _dates = ['7d', '30d', '365d'];
  static const _sortFields = ['title', 'created', 'modified', 'due'];

  /// Every word of the query, offered while nothing is typed yet.
  static List<QuerySuggestion> get commands => [
    for (final MapEntry(:key, :value) in words.entries)
      QuerySuggestion(
        label: '$key:',
        insert: '$key:',
        hint: value,
        finished: false,
      ),
  ];

  /// The suggestions for [slot], without the one already written whole.
  Future<List<QuerySuggestion>> suggest(CompletionSlot slot) async {
    final found = switch (slot.kind) {
      CompletionKind.tag => await _tags(slot.typed),
      CompletionKind.word => await _words(slot.typed),
      CompletionKind.value => await _values(slot.key!, slot.typed),
    };
    final written = switch (slot.kind) {
      CompletionKind.tag => '#${slot.typed}',
      CompletionKind.word => slot.typed,
      CompletionKind.value => '${slot.key}:${slot.typed}',
    };
    return [
      for (final s in found)
        if (s.insert.toLowerCase() != written.toLowerCase()) s,
    ].take(limit).toList();
  }

  Future<List<QuerySuggestion>> _tags(String typed) async => [
    for (final tag in await source.tags(typed.toLowerCase()))
      QuerySuggestion(label: '#$tag', insert: '#$tag'),
  ];

  Future<List<QuerySuggestion>> _words(String typed) async {
    final wanted = typed.toLowerCase();
    return [
      for (final MapEntry(:key, :value) in words.entries)
        if (key.startsWith(wanted))
          QuerySuggestion(
            label: '$key:',
            insert: '$key:',
            hint: value,
            finished: false,
          ),
      for (final key in await _keys(wanted))
        QuerySuggestion(
          label: '$key:',
          insert: '$key:',
          hint: QueryHint.property,
          finished: false,
        ),
    ];
  }

  Future<List<QuerySuggestion>> _values(String key, String typed) async {
    final wanted = typed.toLowerCase();
    List<QuerySuggestion> fixed(Iterable<String> values) => [
      for (final v in values)
        if (v.startsWith(wanted)) QuerySuggestion(label: v, insert: '$key:$v'),
    ];

    switch (key.toLowerCase()) {
      case 'is':
        return fixed(_is);
      case 'due':
        return fixed(_due);
      case 'created':
      case 'modified':
        return fixed(_dates);
      case 'sort':
        // The fields, then their two directions once one is chosen.
        final field = _sortFields.where((f) => wanted.startsWith(f)).toList();
        return fixed(
          field.isEmpty
              ? _sortFields
              : ['${field.first}-asc', '${field.first}-desc'],
        );
      case 'in':
        final folders = [
          for (final title in await source.folders())
            if (title.toLowerCase().contains(wanted))
              QuerySuggestion(
                label: title,
                // Without quotes, `root` is not a folder's name.
                insert:
                    title.toLowerCase() == InRootTerm.word
                        ? '$key:"$title"'
                        : '$key:${_quoted(title)}',
              ),
        ]..sort((a, b) {
          // What starts with the typed text comes first.
          final aStarts = a.label.toLowerCase().startsWith(wanted);
          final bStarts = b.label.toLowerCase().startsWith(wanted);
          return aStarts == bStarts ? 0 : (aStarts ? -1 : 1);
        });
        return [
          if (InRootTerm.word.startsWith(wanted))
            QuerySuggestion(
              label: InRootTerm.word,
              insert: '$key:${InRootTerm.word}',
              hint: QueryHint.root,
            ),
          ...folders,
        ];
      case 'view':
        return fixed(const ['list', 'board']);
      case 'group':
        // A tag's children, the tasks' columns, or a property.
        if (typed.startsWith('#')) {
          return [
            for (final tag in await source.tags(wanted.substring(1)))
              QuerySuggestion(label: '#$tag', insert: '$key:#$tag'),
          ];
        }
        return [
          ...fixed(const ['state', 'due']),
          for (final k in await _keys(wanted))
            QuerySuggestion(label: k, insert: '$key:$k'),
        ];
      case 'show':
        // The last of a list: `show:due,ow`.
        final comma = typed.lastIndexOf(',');
        final done = typed.substring(0, comma + 1);
        final last = wanted.substring(comma + 1);
        final chosen = {
          for (final s in done.toLowerCase().split(','))
            if (s.isNotEmpty) s,
        };
        return [
          for (final k in [
            ...['due', 'created', 'modified'].where((w) => w.startsWith(last)),
            ...await _keys(last),
          ])
            if (!chosen.contains(k.toLowerCase()))
              QuerySuggestion(label: k, insert: '$key:$done$k'),
        ];
      case 'limit':
        return const [];
    }
    final existing = await source.existingKey(key);
    if (existing == null) return const [];
    return [
      for (final v in await source.values(existing, typed))
        QuerySuggestion(label: v, insert: '$key:${_quoted(v)}'),
    ];
  }

  /// The property keys starting with [wanted] that a query can name.
  Future<List<String>> _keys(String wanted) async => [
    for (final key in await source.keys())
      if (key.toLowerCase().startsWith(wanted) &&
          !_reserved.containsKey(key.toLowerCase()) &&
          !key.contains(RegExp(r'[\s#:"(),]')))
        key,
  ];

  static String _quoted(String value) =>
      value.contains(RegExp(r'[\s()]')) ? '"$value"' : value;

  /// [text] with [suggestion] in place of [slot], and where the caret goes:
  /// after the word, and after the space that follows a finished one.
  static (String, int) apply(
    String text,
    CompletionSlot slot,
    QuerySuggestion suggestion,
  ) {
    final before = text.substring(0, slot.start) + suggestion.insert;
    var after = text.substring(slot.end);
    if (!suggestion.finished) return (before + after, before.length);
    if (after.isEmpty || !after.startsWith(RegExp(r'\s'))) after = ' $after';
    return (before + after, before.length + 1);
  }
}
