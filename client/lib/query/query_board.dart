import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:sqflite/sqflite.dart';

/// What a column of a board holds (FR-8.8).
enum BoardColumnKind {
  /// A value of the property, or a child tag ([BoardColumn.value]).
  value,

  /// No value, no tag, or no date.
  none,
  todo,
  done,
  overdue,
  today,
  week,
  later,
}

/// One card: a note, or a task, of the query's result.
class BoardCard {
  const BoardCard({required this.hit, this.shown = const []});

  final QueryHit hit;

  /// What `show:` asks for, as (key, value), in the order typed; a key
  /// without a value is left out.
  final List<(String, String)> shown;

  /// The note's id, or the task's block id.
  String get id => switch (hit) {
    TaskHit(:final blockId) => blockId,
    BlockHit(:final blockId) => blockId,
    _ => hit.noteId,
  };
}

class BoardColumn {
  BoardColumn(this.kind, {this.value, List<BoardCard>? cards})
    : cards = cards ?? [];

  final BoardColumnKind kind;

  /// The property's value as first written, or the child tag (lower case,
  /// `project/doing`).
  final String? value;
  final List<BoardCard> cards;

  /// Kept in the board's layout: `v:<value>` for a value, the kind's name
  /// otherwise.
  String get id =>
      kind == BoardColumnKind.value ? 'v:${value!.toLowerCase()}' : kind.name;

  /// A card cannot be made overdue.
  bool get acceptsCards => kind != BoardColumnKind.overdue;
}

/// The order the user gave a board: its columns, and the cards inside each.
/// Kept in the query block's property [BlockPropertyDatabase.keyBoard]; what
/// it does not name keeps its own order, after what it names.
class BoardLayout {
  const BoardLayout({this.columns = const [], this.cards = const {}});

  final List<String> columns;
  final Map<String, List<String>> cards;

  static BoardLayout decode(String? text) {
    if (text == null || text.isEmpty) return const BoardLayout();
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return BoardLayout(
        columns: [
          ...(json['columns'] as List? ?? const []).whereType<String>(),
        ],
        cards: {
          for (final e in (json['cards'] as Map? ?? const {}).entries)
            if (e.key is String && e.value is List)
              e.key as String: [...(e.value as List).whereType<String>()],
        },
      );
    } on Object {
      return const BoardLayout();
    }
  }

  String encode() => jsonEncode({'columns': columns, 'cards': cards});

  bool get isEmpty => columns.isEmpty && cards.isEmpty;

  /// [order], the columns as shown, with [column] moved to [index].
  BoardLayout withColumnAt(String column, int index, List<String> order) {
    final columns = [...order]..remove(column);
    columns.insert(index.clamp(0, columns.length), column);
    return BoardLayout(columns: columns, cards: cards);
  }

  /// [card] put at [index] of [column], whose cards are shown in [order];
  /// taken out of any other column.
  BoardLayout withCardAt(
    String card,
    String column,
    int index,
    List<String> order,
  ) {
    final cards = {
      for (final e in this.cards.entries)
        e.key: [
          for (final id in e.value)
            if (id != card) id,
        ],
    };
    final list = [...order]..remove(card);
    list.insert(index.clamp(0, list.length), card);
    cards[column] = list;
    return BoardLayout(columns: columns, cards: cards);
  }

  /// Without the columns and cards no longer on the board.
  BoardLayout keeping(Set<String> columnIds, Set<String> cardIds) =>
      BoardLayout(
        columns: [
          for (final c in columns)
            if (columnIds.contains(c)) c,
        ],
        cards: {
          for (final e in cards.entries)
            if (columnIds.contains(e.key))
              e.key: [
                for (final id in e.value)
                  if (cardIds.contains(id)) id,
              ],
        }..removeWhere((_, v) => v.isEmpty),
      );

  @override
  bool operator ==(Object other) =>
      other is BoardLayout && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// A query's result as columns of cards (FR-8.8).
class Board {
  const Board(this.columns);

  final List<BoardColumn> columns;

  BoardColumn? columnOf(String cardId) {
    for (final c in columns) {
      if (c.cards.any((card) => card.id == cardId)) return c;
    }
    return null;
  }

  /// [columns] in the order of [layout]: the columns it names first, the
  /// others after in their own order; inside each column, likewise.
  static List<BoardColumn> arrange(
    List<BoardColumn> columns,
    BoardLayout layout,
  ) {
    final rank = {for (final (i, id) in layout.columns.indexed) id: i};
    final sorted = [...columns.indexed]..sort((a, b) {
      final ra = rank[a.$2.id], rb = rank[b.$2.id];
      if (ra != null && rb != null) return ra.compareTo(rb);
      if (ra != null) return -1;
      if (rb != null) return 1;
      return a.$1.compareTo(b.$1);
    });
    return [
      for (final (_, column) in sorted)
        BoardColumn(
          column.kind,
          value: column.value,
          cards: _arrangeCards(column.cards, layout.cards[column.id]),
        ),
    ];
  }

  static List<BoardCard> _arrangeCards(
    List<BoardCard> cards,
    List<String>? order,
  ) {
    if (order == null || order.isEmpty) return [...cards];
    final rank = {for (final (i, id) in order.indexed) id: i};
    final sorted = [...cards.indexed]..sort((a, b) {
      final ra = rank[a.$2.id], rb = rank[b.$2.id];
      if (ra != null && rb != null) return ra.compareTo(rb);
      if (ra != null) return -1;
      if (rb != null) return 1;
      return a.$1.compareTo(b.$1);
    });
    return [for (final (_, card) in sorted) card];
  }
}

/// Builds boards and writes the moves of their cards into the notes.
class QueryBoard {
  QueryBoard(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DatabaseExecutor db;
  final DateTime Function() _now;

  // ---------------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------------

  Future<BoardLayout> layoutOf(String queryBlockId) async => BoardLayout.decode(
    await BlockPropertyDatabase.getValue(
      db,
      queryBlockId,
      BlockPropertyDatabase.keyBoard,
    ),
  );

  /// Keeps [layout] on the query block; false while the block is not saved
  /// yet (the caller keeps it and tries again after a save).
  Future<bool> saveLayout(String queryBlockId, BoardLayout layout) async {
    final rows = await db.query(
      'block',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [queryBlockId],
    );
    if (rows.isEmpty) return false;
    if (layout.isEmpty) {
      await BlockPropertyDatabase.deleteValue(
        db,
        queryBlockId,
        BlockPropertyDatabase.keyBoard,
      );
    } else {
      await BlockPropertyDatabase.setValue(
        db,
        queryBlockId,
        BlockPropertyDatabase.keyBoard,
        layout.encode(),
      );
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Columns
  // ---------------------------------------------------------------------------

  /// The board of [result], which [query] (a board) computed, in the order
  /// of [layout].
  Future<Board> build(
    ParsedQuery query,
    QueryResult result, {
    BoardLayout layout = const BoardLayout(),
  }) async {
    final group = query.group ?? const StateGroup();
    final hits = result.hits;
    final shown = await _shown(query, hits);
    BoardCard card(QueryHit hit) =>
        BoardCard(hit: hit, shown: shown[_cardId(hit)] ?? const []);

    switch (group) {
      case StateGroup():
        final todo = BoardColumn(BoardColumnKind.todo);
        final done = BoardColumn(BoardColumnKind.done);
        for (final hit in hits) {
          ((hit is TaskHit && hit.done) ? done : todo).cards.add(card(hit));
        }
        return Board(Board.arrange([todo, done], layout));

      case DueGroup():
        final columns = {
          for (final kind in const [
            BoardColumnKind.overdue,
            BoardColumnKind.today,
            BoardColumnKind.week,
            BoardColumnKind.later,
            BoardColumnKind.none,
          ])
            kind: BoardColumn(kind),
        };
        for (final hit in hits) {
          columns[dueColumn(hit is TaskHit ? hit.due : null, _now())]!.cards
              .add(card(hit));
        }
        return Board(Board.arrange(columns.values.toList(), layout));

      case PropertyGroup(:final key):
        final values = await _propertyValues(key);
        final columns = <String, BoardColumn>{};
        for (final value in _sortValues(values.values.toSet())) {
          columns.putIfAbsent(
            value.toLowerCase(),
            () => BoardColumn(BoardColumnKind.value, value: value),
          );
        }
        final none = BoardColumn(BoardColumnKind.none);
        for (final hit in hits) {
          final value = values[hit.noteId]?.toLowerCase();
          (value == null ? none : columns[value]!).cards.add(card(hit));
        }
        return Board(Board.arrange([...columns.values, none], layout));

      case TagGroup(:final tag):
        final children = await _childTags(tag);
        final arranged = Board.arrange([
          for (final child in children)
            BoardColumn(BoardColumnKind.value, value: child),
          BoardColumn(BoardColumnKind.none),
        ], layout);
        final holders = <String, Set<String>>{
          for (final child in children)
            child:
                result.kind == QueryKind.tasks
                    ? await QueryEngine(db).tagBlocks(child)
                    : await TagDatabase.noteIdsForTags(db, [child]),
        };
        final byId = {for (final c in arranged) c.id: c};
        final none = arranged.firstWhere((c) => c.kind == BoardColumnKind.none);
        final order = [
          for (final c in arranged)
            if (c.kind == BoardColumnKind.value) c.value!,
        ];
        for (final hit in hits) {
          final id = _cardId(hit);
          // A task's own tag comes before one it takes from above.
          final own =
              hit is TaskHit
                  ? BlockParser.extractTags(hit.text)
                  : const <String>[];
          String? chosen;
          for (final child in order) {
            if (own.any((t) => BlockParser.isSameOrChildTag(t, child))) {
              chosen = child;
              break;
            }
          }
          chosen ??= order.cast<String?>().firstWhere(
            (child) => holders[child]!.contains(id),
            orElse: () => null,
          );
          final column =
              chosen == null ? none : byId['v:${chosen.toLowerCase()}']!;
          column.cards.add(card(hit));
        }
        // The cards were added after the arrangement: order them again.
        return Board(Board.arrange(arranged, layout));
    }
  }

  static String _cardId(QueryHit hit) => BoardCard(hit: hit).id;

  /// The column of a task due at [due], seen at [now]: a date passed is
  /// overdue (a task done then too, crossed out).
  static BoardColumnKind dueColumn(TaskDue? due, DateTime now) {
    if (due == null) return BoardColumnKind.none;
    final today = QueryDay.of(now);
    final day = QueryDay.of(due.date);
    if (due.isOverdue(now) || day.compareTo(today) < 0) {
      return BoardColumnKind.overdue;
    }
    if (day == today) return BoardColumnKind.today;
    if (day.compareTo(today.plusDays(6)) <= 0) return BoardColumnKind.week;
    return BoardColumnKind.later;
  }

  /// The value of [key] (any case) for every note that has it.
  Future<Map<String, String>> _propertyValues(String key) async {
    if (BlockPropertyDatabase.internalKeys.contains(key.toLowerCase())) {
      return {};
    }
    final rows = await db.rawQuery(
      'SELECT block_id, value FROM block_property WHERE key = ? COLLATE NOCASE',
      [key],
    );
    return {
      for (final r in rows)
        if (((r['value'] as String?) ?? '').trim() case final v
            when v.isNotEmpty)
          r['block_id'] as String: v,
    };
  }

  /// Numbers in their order when every value is one, text otherwise.
  static List<String> _sortValues(Set<String> values) {
    final list = values.toList();
    double? number(String v) => double.tryParse(v.replaceAll(',', '.'));
    if (list.every((v) => number(v) != null)) {
      list.sort((a, b) => number(a)!.compareTo(number(b)!));
    } else {
      list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return list;
  }

  /// The child tags of [tag] in use, one level down (`project/doing` for
  /// `#project/doing/today`), in alphabetical order.
  Future<List<String>> _childTags(String tag) async {
    final rows = await db.rawQuery(
      r"SELECT DISTINCT tag FROM block_tags WHERE tag LIKE ? ESCAPE '\'",
      ['${_escapeLike(tag)}/%'],
    );
    final children = <String>{};
    for (final r in rows) {
      final rest = (r['tag'] as String).substring(tag.length + 1);
      final first = rest.split('/').first;
      if (first.isNotEmpty) children.add('$tag/$first');
    }
    return children.toList()..sort();
  }

  static String _escapeLike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  /// What `show:` asks of each card, by card id.
  Future<Map<String, List<(String, String)>>> _shown(
    ParsedQuery query,
    List<QueryHit> hits,
  ) async {
    if (query.show.isEmpty || hits.isEmpty) return const {};
    final properties = <String, Map<String, String>>{};
    for (final key in query.show) {
      final lower = key.toLowerCase();
      if (lower == 'created' || lower == 'modified') continue;
      if (lower == 'due' && query.kind == QueryKind.tasks) continue;
      properties[lower] = await _propertyValues(key);
    }
    return {
      for (final hit in hits)
        _cardId(hit): [
          for (final key in query.show)
            if (_shownValue(key, hit, properties) case final v?) (key, v),
        ],
    };
  }

  static String? _shownValue(
    String key,
    QueryHit hit,
    Map<String, Map<String, String>> properties,
  ) {
    switch (key.toLowerCase()) {
      case 'due' when hit is TaskHit:
        final due = hit.due;
        return due == null
            ? null
            : TaskDue.format(due.date, withTime: due.hasTime);
      case 'created' when hit is NoteHit:
        return TaskDue.format(hit.created);
      case 'modified' when hit is NoteHit:
        return TaskDue.format(hit.modified);
      case 'created' || 'modified':
        return null;
    }
    return properties[key.toLowerCase()]?[hit.noteId];
  }

  // ---------------------------------------------------------------------------
  // Moves
  // ---------------------------------------------------------------------------

  /// Writes into [card]'s note what putting it in [to] means under [group]:
  /// the property's value, the check state, the due date or the tag.
  /// Returns what undoes it.
  Future<Future<void> Function()> move(
    BoardGroup group,
    BoardCard card,
    BoardColumn from,
    BoardColumn to,
  ) async {
    final hit = card.hit;
    switch (group) {
      case PropertyGroup(:final key):
        return _setProperty(
          hit.noteId,
          key,
          to.kind == BoardColumnKind.value ? to.value : null,
        );
      case StateGroup():
        if (hit is! TaskHit) return _nothing;
        final done = to.kind == BoardColumnKind.done;
        await TaskService.instance.setDone(hit.blockId, done);
        return () => TaskService.instance.setDone(hit.blockId, hit.done);
      case DueGroup():
        if (hit is! TaskHit) return _nothing;
        final text = await _textOf(hit.blockId);
        if (text == null) return _nothing;
        final due = TaskDue.parse(text);
        final after = TaskDue.withDue(
          text,
          _dueFor(to.kind, due),
          withTime:
              due != null && due.hasTime && to.kind != BoardColumnKind.today,
        );
        return _rewrite({hit.blockId: (text, after)});
      case TagGroup():
        final old = from.kind == BoardColumnKind.value ? from.value : null;
        final wanted = to.kind == BoardColumnKind.value ? to.value : null;
        if (hit is TaskHit) {
          final text = await _textOf(hit.blockId);
          if (text == null) return _nothing;
          return _rewrite({hit.blockId: (text, retag(text, old, wanted))});
        }
        return _retagNote(hit.noteId, old, wanted);
    }
  }

  static Future<void> _nothing() async {}

  /// The day a task gets in a column of `group:due`.
  DateTime? _dueFor(BoardColumnKind kind, TaskDue? current) {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime at(DateTime day) =>
        current != null && current.hasTime
            ? DateTime(
              day.year,
              day.month,
              day.day,
              current.date.hour,
              current.date.minute,
            )
            : day;
    return switch (kind) {
      BoardColumnKind.today => today,
      BoardColumnKind.week => at(today.add(const Duration(days: 1))),
      BoardColumnKind.later => at(today.add(const Duration(days: 7))),
      _ => null,
    };
  }

  Future<Future<void> Function()> _setProperty(
    String noteId,
    String key,
    String? value,
  ) async {
    final rows = await db.rawQuery(
      'SELECT key, value FROM block_property '
      'WHERE block_id = ? AND key = ? COLLATE NOCASE',
      [noteId, key],
    );
    final usedKey = rows.isEmpty ? key : rows.first['key'] as String;
    final before = rows.isEmpty ? null : rows.first['value'] as String;
    Future<void> write(String? v) async {
      if (v == null) {
        await BlockPropertyDatabase.deleteValue(db, noteId, usedKey);
      } else {
        await BlockPropertyDatabase.setValue(db, noteId, usedKey, v);
      }
    }

    await write(value);
    return () => write(before);
  }

  Future<String?> _textOf(String blockId) async {
    final rows = await db.query(
      'block_content',
      columns: ['content'],
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    return rows.isEmpty ? null : (rows.first['content'] as String?) ?? '';
  }

  /// [text] with the tag [old] replaced by [wanted]: renamed where it is
  /// written, [wanted] added at the end when [old] was not there, [old]
  /// taken out when [wanted] is null.
  static String retag(String text, String? old, String? wanted) {
    final has =
        old != null &&
        BlockParser.extractTags(
          text,
        ).any((t) => BlockParser.isSameOrChildTag(t, old));
    if (has) {
      return wanted == null
          ? _dropTag(text, old)
          : BlockParser.renameTag(text, old, wanted);
    }
    if (wanted == null) return text;
    final trimmed = text.trimRight();
    return trimmed.isEmpty ? '#$wanted' : '$trimmed #$wanted';
  }

  /// [text] without the `#tag` (and nested) tokens, and a space beside each.
  static String _dropTag(String text, String tag) {
    var out = text;
    for (final token in BlockParser.parseTags(text).reversed) {
      if (!BlockParser.isSameOrChildTag(token.value.toLowerCase(), tag)) {
        continue;
      }
      var from = token.start, to = token.end;
      if (from > 0 && out[from - 1] == ' ') {
        from--;
      } else if (to < out.length && out[to] == ' ') {
        to++;
      }
      out = out.replaceRange(from, to, '');
    }
    return out;
  }

  /// A note moved between columns of `group:#tag`: the blocks holding the old
  /// tag get the new one (its title left as it is); a note without it gets a
  /// paragraph with the new tag at its end.
  Future<Future<void> Function()> _retagNote(
    String noteId,
    String? old,
    String? wanted,
  ) async {
    final changes = <String, (String, String)>{};
    if (old != null) {
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT DISTINCT bc.block_id AS id, bc.content AS content
        FROM note_blocks nb
        CROSS JOIN block b ON b.id = nb.id
        JOIN block_content bc ON bc.block_id = b.id
        JOIN block_tags t ON t.block_id = b.id
        WHERE (t.tag = ? OR t.tag LIKE ? ESCAPE '\\')
          AND NOT ${NoteTreeSql.isTitle('b')}
        ''',
        [noteId, old, '${_escapeLike(old)}/%'],
      );
      for (final r in rows) {
        final before = (r['content'] as String?) ?? '';
        final after =
            wanted == null
                ? _dropTag(before, old)
                : BlockParser.renameTag(before, old, wanted);
        if (after != before) changes[r['id'] as String] = (before, after);
      }
    }
    String? added;
    if (wanted != null && changes.isEmpty) {
      added = await _addParagraph(noteId, '#$wanted');
    }
    final undoText = await _rewrite(changes);
    if (added == null) return undoText;
    RefactoringEvents.emit(NotesRefactored(changed: {noteId}));
    final id = added;
    return () async {
      await undoText();
      await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
        id,
      ]);
      await db.delete('block_tags', where: 'block_id = ?', whereArgs: [id]);
      await db.delete('block_content', where: 'block_id = ?', whereArgs: [id]);
      await db.delete('block', where: 'id = ?', whereArgs: [id]);
      RefactoringEvents.emit(NotesRefactored(changed: {noteId}));
    };
  }

  /// Adds a paragraph [text] after the last top-level block of [noteId].
  Future<String> _addParagraph(String noteId, String text) async {
    final rows = await db.rawQuery(
      'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
      [noteId],
    );
    final block = BlockFactory.create(
      type: BlockType.paragraph,
      parent: noteId,
      order: ((rows.first['m'] as num?)?.toDouble() ?? 0) + 1,
    );
    final content = BlockContentFactory.create(
      blockId: block.id,
      content: text,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('block', {
      'id': block.id,
      'parent_id': noteId,
      'type': block.type.name,
      'order': block.order,
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('block_content', {
      'id': content.id,
      'block_id': block.id,
      'content': text,
      'created_at': now,
      'updated_at': now,
    });
    await db.rawInsert(
      'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
      [text, block.id],
    );
    await TagDatabase.syncTags(db, {block.id: BlockParser.extractTags(text)});
    return block.id;
  }

  /// Writes the texts of [changes] (block id → before, after) as a save
  /// would, and tells open editors. Returns what writes them back.
  Future<Future<void> Function()> _rewrite(
    Map<String, (String, String)> changes,
  ) async {
    Future<void> write(bool forward) async {
      if (changes.isEmpty) return;
      for (final e in changes.entries) {
        await BlockReferenceDatabase.updateTextIn(
          db,
          e.key,
          forward ? e.value.$2 : e.value.$1,
        );
      }
      for (final e in changes.entries) {
        BlockTextEvents.emit(
          BlockTextChanged(e.key, forward ? e.value.$2 : e.value.$1),
        );
      }
    }

    await write(true);
    return () => write(false);
  }
}
