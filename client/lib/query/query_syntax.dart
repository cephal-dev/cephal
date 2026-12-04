/// The text of a query block (FR-8.6), read into a [ParsedQuery].
///
/// The syntax is GitHub's and Gmail's search syntax, extended with the words
/// of a query: terms separated by spaces must all match, `-` before a term
/// leaves out what matches it, `OR` keeps what matches either of its two
/// sides and binds tighter than the spaces, parentheses group terms, and
/// dates and numbers compare with `>`, `>=`, `<`, `<=` and `a..b` ranges
/// (`*` for an open end).
library;

/// What a query lists.
enum QueryKind {
  /// Notes (the default).
  notes,

  /// To-do items (`is:task`, `is:open`, `is:done`, or a `due:` term).
  tasks,

  /// The matching blocks themselves (`is:block`).
  blocks,
}

/// Why a query cannot run. [detail] is the word at fault, when there is one.
enum QueryErrorKind {
  empty,
  unclosedQuote,
  unbalancedParentheses,
  emptyGroup,
  danglingOr,
  unknownIs,
  badDate,
  badDue,
  badComparison,
  badSort,
  sortNeedsTasks,
  badLimit,
  badView,
  boardNotYet,
  optionPlacement,
  negatedKind,
  mixedKinds,
  blockNeedsTerm,
}

class QueryError {
  const QueryError(this.kind, [this.detail = '']);
  final QueryErrorKind kind;
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is QueryError && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);

  @override
  String toString() => 'QueryError(${kind.name}, $detail)';
}

class QueryException implements Exception {
  const QueryException(this.error);
  final QueryError error;

  @override
  String toString() => error.toString();
}

// -----------------------------------------------------------------------------
// Values: what follows `key:`
// -----------------------------------------------------------------------------

/// A day, `YYYY-MM-DD`, as a number that orders like the date (20261224).
class QueryDay implements Comparable<QueryDay> {
  const QueryDay(this.year, this.month, this.day);

  factory QueryDay.of(DateTime t) => QueryDay(t.year, t.month, t.day);

  final int year;
  final int month;
  final int day;

  int get key => year * 10000 + month * 100 + day;

  DateTime get start => DateTime(year, month, day);

  QueryDay plusDays(int days) => QueryDay.of(DateTime(year, month, day + days));

  static final _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// The day [text] names, or null when it is not a real date.
  static QueryDay? tryParse(String text) {
    final m = _pattern.firstMatch(text.trim());
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final t = DateTime(y, mo, d);
    if (t.year != y || t.month != mo || t.day != d) return null;
    return QueryDay(y, mo, d);
  }

  /// The day at the start of [text] (`2026-12-24` or `2026-12-24 14:30`).
  static QueryDay? leading(String text) {
    final t = text.trim();
    if (t.length < 10) return null;
    if (t.length > 10 && !RegExp(r'^[ T]').hasMatch(t.substring(10))) {
      return null;
    }
    return tryParse(t.substring(0, 10));
  }

  @override
  int compareTo(QueryDay other) => key.compareTo(other.key);

  @override
  bool operator ==(Object other) => other is QueryDay && other.key == key;

  @override
  int get hashCode => key;

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

enum CompareOp { gt, ge, lt, le }

/// One side of a comparison or a range: a day, a number, or text.
class QueryOperand {
  QueryOperand(this.text)
    : day = QueryDay.tryParse(text),
      number = _number(text);

  final String text;
  final QueryDay? day;
  final double? number;

  static double? _number(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  /// How [value] (a property value) compares with this operand: as days when
  /// both are dates, as numbers when both are numbers, as text otherwise.
  int compareWith(String value) {
    final d = day;
    if (d != null) {
      final v = QueryDay.leading(value);
      if (v != null) return v.compareTo(d);
    }
    final n = number;
    if (n != null) {
      final v = _number(value);
      if (v != null) return v.compareTo(n);
    }
    return value.trim().toLowerCase().compareTo(text.toLowerCase());
  }
}

/// A test on a value: what `key:...` asks of it.
sealed class ValueTest {
  const ValueTest();

  /// Reads the part after `key:`. Plain text is [Contains]; `>x`, `>=x`,
  /// `<x`, `<=x` are [Compare]; `a..b`, `a..*`, `*..b` are [Within].
  /// [word] is the whole term, for the error.
  static ValueTest parse(String value, String word) {
    for (final (prefix, op) in const [
      ('>=', CompareOp.ge),
      ('<=', CompareOp.le),
      ('>', CompareOp.gt),
      ('<', CompareOp.lt),
    ]) {
      if (value.startsWith(prefix)) {
        final rest = value.substring(prefix.length).trim();
        if (rest.isEmpty) {
          throw QueryException(QueryError(QueryErrorKind.badComparison, word));
        }
        return Compare(op, QueryOperand(rest));
      }
    }
    final dots = value.indexOf('..');
    if (dots >= 0) {
      final from = value.substring(0, dots).trim();
      final to = value.substring(dots + 2).trim();
      if (from.isEmpty || to.isEmpty || (from == '*' && to == '*')) {
        throw QueryException(QueryError(QueryErrorKind.badComparison, word));
      }
      return Within(
        from == '*' ? null : QueryOperand(from),
        to == '*' ? null : QueryOperand(to),
      );
    }
    return Contains(value);
  }
}

/// The value contains the text (any case); empty text: the property is there.
class Contains extends ValueTest {
  const Contains(this.text);
  final String text;
}

class Compare extends ValueTest {
  const Compare(this.op, this.operand);
  final CompareOp op;
  final QueryOperand operand;
}

/// Between two values, both ends included; a null end is open.
class Within extends ValueTest {
  const Within(this.from, this.to);
  final QueryOperand? from;
  final QueryOperand? to;
}

extension ValueTestMatch on ValueTest {
  /// Whether a property [value] passes.
  bool matches(String value) => switch (this) {
    Contains(:final text) =>
      text.isEmpty || value.toLowerCase().contains(text.toLowerCase()),
    Compare(:final op, :final operand) => _holds(
      op,
      operand.compareWith(value),
    ),
    Within(:final from, :final to) =>
      (from == null || from.compareWith(value) >= 0) &&
          (to == null || to.compareWith(value) <= 0),
  };

  static bool _holds(CompareOp op, int c) => switch (op) {
    CompareOp.gt => c > 0,
    CompareOp.ge => c >= 0,
    CompareOp.lt => c < 0,
    CompareOp.le => c <= 0,
  };
}

// -----------------------------------------------------------------------------
// Dates: `created:`, `modified:`, `due:`
// -----------------------------------------------------------------------------

/// A test on a date.
sealed class DateTest {
  const DateTest();

  /// Reads the part after `created:` / `modified:` / `due:`: a day, a
  /// comparison, a range, or `30d` (in the last 30 days, not for `due:`).
  static DateTest parse(String value, String word, {required bool due}) {
    final relative = RegExp(r'^(\d+)d$').firstMatch(value);
    if (relative != null && !due) {
      final days = int.parse(relative[1]!);
      if (days == 0) {
        throw QueryException(QueryError(QueryErrorKind.badDate, word));
      }
      return LastDays(days);
    }
    QueryDay dayOf(String text) =>
        QueryDay.tryParse(text) ??
        (throw QueryException(QueryError(QueryErrorKind.badDate, word)));
    final test = ValueTest.parse(value, word);
    return switch (test) {
      Contains(:final text) =>
        text.isEmpty
            ? throw QueryException(QueryError(QueryErrorKind.badDate, word))
            : OnDay(dayOf(text)),
      Compare(:final op, :final operand) => DayCompare(op, dayOf(operand.text)),
      Within(:final from, :final to) => DayRange(
        from == null ? null : dayOf(from.text),
        to == null ? null : dayOf(to.text),
      ),
    };
  }

  /// Whether [day] passes, at [now] (for [LastDays]).
  bool matches(QueryDay day, {required DateTime now}) => switch (this) {
    OnDay(day: final d) => day == d,
    DayCompare(:final op, day: final d) => ValueTestMatch._holds(
      op,
      day.compareTo(d),
    ),
    DayRange(:final from, :final to) =>
      (from == null || day.compareTo(from) >= 0) &&
          (to == null || day.compareTo(to) <= 0),
    LastDays(:final days) =>
      day.compareTo(QueryDay.of(now).plusDays(1 - days)) >= 0,
  };
}

class OnDay extends DateTest {
  const OnDay(this.day);
  final QueryDay day;
}

class DayCompare extends DateTest {
  const DayCompare(this.op, this.day);
  final CompareOp op;
  final QueryDay day;
}

class DayRange extends DateTest {
  const DayRange(this.from, this.to);
  final QueryDay? from;
  final QueryDay? to;
}

/// Today and the [days] - 1 days before it.
class LastDays extends DateTest {
  const LastDays(this.days);
  final int days;
}

enum DateField { created, modified }

enum DueWord { today, week, overdue, none }

// -----------------------------------------------------------------------------
// The expression
// -----------------------------------------------------------------------------

sealed class QueryExpr {
  const QueryExpr();
}

/// Every part must match (the spaces).
class AllOf extends QueryExpr {
  const AllOf(this.parts);
  final List<QueryExpr> parts;
}

/// One part at least must match (`OR`).
class AnyOf extends QueryExpr {
  const AnyOf(this.parts);
  final List<QueryExpr> parts;
}

/// What does not match [part] (`-`).
class NoneOf extends QueryExpr {
  const NoneOf(this.part);
  final QueryExpr part;
}

/// Matches everything: `is:task` and `is:block` choose what is listed and
/// keep it all.
class Everything extends QueryExpr {
  const Everything();
}

/// A word, searched as the search bar does (a prefix of a word).
class WordTerm extends QueryExpr {
  const WordTerm(this.word);
  final String word;
}

/// `"exact phrase"`.
class PhraseTerm extends QueryExpr {
  const PhraseTerm(this.phrase);
  final String phrase;
}

/// `#tag`, lower case, without `#`; its nested tags match too.
class TagTerm extends QueryExpr {
  const TagTerm(this.tag);
  final String tag;
}

/// `key:value`, `key:` (has it) and comparisons on a property value.
class PropertyTerm extends QueryExpr {
  const PropertyTerm(this.key, this.test);
  final String key;
  final ValueTest test;
}

/// `created:...` / `modified:...`.
class DateTerm extends QueryExpr {
  const DateTerm(this.field, this.test);
  final DateField field;
  final DateTest test;
}

/// `due:` with a date, a comparison or a range.
class DueTerm extends QueryExpr {
  const DueTerm(this.test);
  final DateTest test;
}

/// `due:today`, `due:week`, `due:overdue`, `due:none`.
class DueWordTerm extends QueryExpr {
  const DueWordTerm(this.word);
  final DueWord word;
}

/// `in:"Folder"`: the notes of that folder and its sub-folders.
class InTerm extends QueryExpr {
  const InTerm(this.folder);
  final String folder;
}

/// `is:open` (true) or `is:done` (false).
class StateTerm extends QueryExpr {
  const StateTerm({required this.done});
  final bool done;
}

// -----------------------------------------------------------------------------
// The query
// -----------------------------------------------------------------------------

enum SortField { title, created, modified, due }

class SortKey {
  const SortKey(this.field, {required this.descending});
  final SortField field;
  final bool descending;

  @override
  bool operator ==(Object other) =>
      other is SortKey &&
      other.field == field &&
      other.descending == descending;

  @override
  int get hashCode => Object.hash(field, descending);

  @override
  String toString() => 'sort:${field.name}-${descending ? 'desc' : 'asc'}';
}

class ParsedQuery {
  const ParsedQuery({
    required this.kind,
    required this.filter,
    this.sort = const [],
    this.limit,
    this.group,
    this.show = const [],
  });

  final QueryKind kind;

  /// What an item must match; [Everything] for a query of options only.
  final QueryExpr filter;

  /// In the order typed; empty for the default order of [kind].
  final List<SortKey> sort;
  final int? limit;

  /// `group:` and `show:`, kept for boards (FR-8.8).
  final String? group;
  final List<String> show;

  /// Reads [text]; throws a [QueryException] that says what is wrong.
  static ParsedQuery parse(String text) => _Parser(text).parse();

  /// [parse], or the error.
  static (ParsedQuery?, QueryError?) tryParse(String text) {
    try {
      return (parse(text), null);
    } on QueryException catch (e) {
      return (null, e.error);
    }
  }
}

// -----------------------------------------------------------------------------
// Reading
// -----------------------------------------------------------------------------

enum _TokenType { open, close, or, term }

class _Token {
  const _Token(this.type, [this.text = '', this.negated = false]);
  final _TokenType type;

  /// The term as typed, without its `-`.
  final String text;
  final bool negated;

  String get typed => negated ? '-$text' : text;
}

/// Words that are not property keys.
const _reserved = {
  'is',
  'due',
  'in',
  'created',
  'modified',
  'sort',
  'limit',
  'view',
  'group',
  'show',
};

const _options = {'sort', 'limit', 'view', 'group', 'show'};

class _Parser {
  _Parser(this.source);

  final String source;
  late final List<_Token> _tokens;
  var _at = 0;

  final _sort = <SortKey>[];
  int? _limit;
  String? _group;
  final _show = <String>[];
  var _tasks = false;
  var _blocks = false;
  var _due = false;

  ParsedQuery parse() {
    _tokens = _tokenize(source);
    if (_tokens.isEmpty)
      throw const QueryException(QueryError(QueryErrorKind.empty));
    final parts = <QueryExpr>[];
    while (_at < _tokens.length) {
      if (_tokens[_at].type == _TokenType.close) {
        throw const QueryException(
          QueryError(QueryErrorKind.unbalancedParentheses),
        );
      }
      final part = _orGroup(depth: 0);
      if (part != null) parts.add(part);
    }
    if (_tasks && _blocks) {
      throw const QueryException(QueryError(QueryErrorKind.mixedKinds));
    }
    final kind =
        _blocks
            ? QueryKind.blocks
            : _tasks || _due
            ? QueryKind.tasks
            : QueryKind.notes;
    if (kind != QueryKind.tasks && _sort.any((s) => s.field == SortField.due)) {
      throw const QueryException(
        QueryError(QueryErrorKind.sortNeedsTasks, 'sort:due'),
      );
    }
    final filter = switch (parts.length) {
      0 => const Everything(),
      1 => parts.single,
      _ => AllOf(parts),
    };
    if (kind == QueryKind.blocks && !_narrows(filter)) {
      throw const QueryException(QueryError(QueryErrorKind.blockNeedsTerm));
    }
    return ParsedQuery(
      kind: kind,
      filter: filter,
      sort: List.unmodifiable(_sort),
      limit: _limit,
      group: _group,
      show: List.unmodifiable(_show),
    );
  }

  /// Whether every block [e] keeps holds one of its words, phrases or tags:
  /// a query of blocks needs one, or it would list every block of the
  /// workspace (the engine reads only the blocks those terms find).
  static bool _narrows(QueryExpr e) => switch (e) {
    AllOf(:final parts) => parts.any(_narrows),
    AnyOf(:final parts) => parts.every(_narrows),
    WordTerm() || PhraseTerm() || TagTerm() => true,
    _ => false,
  };

  /// Terms joined by `OR`; null for an option (`sort:` ...), which matches
  /// nothing and is no term.
  QueryExpr? _orGroup({required int depth}) {
    final first = _unary(depth: depth);
    if (_at >= _tokens.length || _tokens[_at].type != _TokenType.or) {
      return first;
    }
    final parts = <QueryExpr>[];
    if (first == null) {
      throw QueryException(
        QueryError(QueryErrorKind.optionPlacement, _tokens[_at - 1].typed),
      );
    }
    parts.add(first);
    while (_at < _tokens.length && _tokens[_at].type == _TokenType.or) {
      _at++;
      if (_at >= _tokens.length ||
          _tokens[_at].type == _TokenType.close ||
          _tokens[_at].type == _TokenType.or) {
        throw const QueryException(QueryError(QueryErrorKind.danglingOr));
      }
      final next = _unary(depth: depth);
      if (next == null) {
        throw QueryException(
          QueryError(QueryErrorKind.optionPlacement, _tokens[_at - 1].typed),
        );
      }
      parts.add(next);
    }
    return AnyOf(parts);
  }

  QueryExpr? _unary({required int depth}) {
    final token = _tokens[_at];
    switch (token.type) {
      case _TokenType.or:
        throw const QueryException(QueryError(QueryErrorKind.danglingOr));
      case _TokenType.close:
        throw const QueryException(
          QueryError(QueryErrorKind.unbalancedParentheses),
        );
      case _TokenType.open:
        _at++;
        final parts = <QueryExpr>[];
        while (true) {
          if (_at >= _tokens.length) {
            throw const QueryException(
              QueryError(QueryErrorKind.unbalancedParentheses),
            );
          }
          if (_tokens[_at].type == _TokenType.close) {
            _at++;
            break;
          }
          final part = _orGroup(depth: depth + 1);
          if (part != null) parts.add(part);
        }
        if (parts.isEmpty) {
          throw const QueryException(QueryError(QueryErrorKind.emptyGroup));
        }
        final group = parts.length == 1 ? parts.single : AllOf(parts);
        return token.negated ? NoneOf(group) : group;
      case _TokenType.term:
        _at++;
        final term = _term(token, depth: depth);
        if (term == null) return null;
        return token.negated ? NoneOf(term) : term;
    }
  }

  QueryExpr? _term(_Token token, {required int depth}) {
    final text = token.text;
    if (text.startsWith('"')) return _phraseOrWord(_unquote(text));
    if (text.length > 1 && text.startsWith('#')) {
      return TagTerm(text.substring(1).toLowerCase());
    }
    final colon = text.indexOf(':');
    final key = colon > 0 ? text.substring(0, colon) : '';
    if (colon <= 0 ||
        text.startsWith('//', colon + 1) ||
        key.contains('"') ||
        key.contains('#') ||
        key.contains('(') ||
        key.contains(')')) {
      return WordTerm(text);
    }
    final value = _unquote(text.substring(colon + 1));
    final name = key.toLowerCase();
    if (!_reserved.contains(name)) {
      return PropertyTerm(key, ValueTest.parse(value, token.typed));
    }

    if (_options.contains(name)) {
      if (token.negated || depth > 0) {
        throw QueryException(
          QueryError(QueryErrorKind.optionPlacement, token.typed),
        );
      }
      _option(name, value, token.typed);
      return null;
    }

    switch (name) {
      case 'is':
        switch (value.toLowerCase()) {
          case 'task':
          case 'block':
            if (token.negated) {
              throw QueryException(
                QueryError(QueryErrorKind.negatedKind, token.typed),
              );
            }
            if (value.toLowerCase() == 'task') {
              _tasks = true;
            } else {
              _blocks = true;
            }
            return const Everything();
          case 'open':
            _tasks = true;
            return const StateTerm(done: false);
          case 'done':
            _tasks = true;
            return const StateTerm(done: true);
          default:
            throw QueryException(
              QueryError(QueryErrorKind.unknownIs, token.typed),
            );
        }
      case 'due':
        _due = true;
        final word = DueWord.values.asNameMap()[value.toLowerCase()];
        if (word != null) return DueWordTerm(word);
        if (value.isEmpty) {
          throw QueryException(QueryError(QueryErrorKind.badDue, token.typed));
        }
        try {
          return DueTerm(DateTest.parse(value, token.typed, due: true));
        } on QueryException {
          throw QueryException(QueryError(QueryErrorKind.badDue, token.typed));
        }
      case 'created':
      case 'modified':
        return DateTerm(
          name == 'created' ? DateField.created : DateField.modified,
          DateTest.parse(value, token.typed, due: false),
        );
      case 'in':
        if (value.trim().isEmpty) return WordTerm(text);
        return InTerm(value.trim());
    }
    return WordTerm(text);
  }

  static QueryExpr _phraseOrWord(String text) {
    final t = text.trim();
    return t.contains(RegExp(r'\s')) ? PhraseTerm(t) : WordTerm(t);
  }

  void _option(String name, String value, String typed) {
    switch (name) {
      case 'sort':
        final m = RegExp(
          r'^(title|created|modified|due)(?:-(asc|desc))?$',
        ).firstMatch(value.toLowerCase());
        if (m == null) {
          throw QueryException(QueryError(QueryErrorKind.badSort, typed));
        }
        final field = SortField.values.byName(m[1]!);
        final descending =
            m[2] == null
                ? field == SortField.created || field == SortField.modified
                : m[2] == 'desc';
        _sort.add(SortKey(field, descending: descending));
      case 'limit':
        final n = int.tryParse(value);
        if (n == null || n <= 0) {
          throw QueryException(QueryError(QueryErrorKind.badLimit, typed));
        }
        _limit = n;
      case 'view':
        switch (value.toLowerCase()) {
          case 'list':
            break;
          case 'board':
            throw QueryException(QueryError(QueryErrorKind.boardNotYet, typed));
          default:
            throw QueryException(QueryError(QueryErrorKind.badView, typed));
        }
      case 'group':
        _group = value;
      case 'show':
        _show.addAll(
          value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
        );
    }
  }

  static String _unquote(String text) {
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      return text.substring(1, text.length - 1);
    }
    return text;
  }

  static List<_Token> _tokenize(String source) {
    final tokens = <_Token>[];
    var i = 0;
    bool space(int at) => RegExp(r'\s').hasMatch(source[at]);
    while (i < source.length) {
      if (space(i)) {
        i++;
        continue;
      }
      var negated = false;
      if (source[i] == '-' &&
          i + 1 < source.length &&
          !space(i + 1) &&
          source[i + 1] != '-') {
        negated = true;
        i++;
      }
      if (source[i] == '(') {
        tokens.add(_Token(_TokenType.open, '(', negated));
        i++;
        continue;
      }
      if (source[i] == ')') {
        tokens.add(const _Token(_TokenType.close, ')'));
        i++;
        continue;
      }
      final start = i;
      var quoted = false;
      while (i < source.length) {
        final c = source[i];
        if (c == '"') {
          quoted = !quoted;
        } else if (!quoted && (space(i) || c == ')' || c == '(')) {
          break;
        }
        i++;
      }
      if (quoted) {
        throw const QueryException(QueryError(QueryErrorKind.unclosedQuote));
      }
      final text = source.substring(start, i);
      if (text.isEmpty) continue;
      if (text == 'OR' && !negated) {
        tokens.add(const _Token(_TokenType.or, 'OR'));
      } else {
        tokens.add(_Token(_TokenType.term, text, negated));
      }
    }
    return tokens;
  }
}
