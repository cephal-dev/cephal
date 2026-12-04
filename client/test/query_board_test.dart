import 'package:Cephal/query/query_board.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/utils/task_due.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

/// 2026-12-04 at noon: the "now" of every test.
final now = DateTime(2026, 12, 4, 12);

Future<void> _row(
  String id,
  String type,
  String content, {
  String? parentId,
  double order = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content, id],
  );
}

/// A note with its title and (type, text) blocks `id-1`..., tags indexed.
Future<void> _note(
  String id,
  String title,
  List<(String, String)> blocks,
) async {
  await _row(id, 'note', title);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < blocks.length; i++) {
    final blockId = '$id-${i + 1}';
    await _row(
      blockId,
      blocks[i].$1,
      blocks[i].$2,
      parentId: id,
      order: i + 1.0,
    );
    for (final m in RegExp(r'#([\w/]+)').allMatches(blocks[i].$2)) {
      await db.insert('block_tags', {
        'block_id': blockId,
        'tag': m[1]!.toLowerCase(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }
}

Future<void> _prop(String id, String key, String value) =>
    BlockPropertyDatabase.setValue(db, id, key, value);

Future<String> _text(String blockId) async =>
    (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [blockId],
        )).single['content']
        as String;

Future<(ParsedQuery, Board)> _board(
  String text, {
  BoardLayout layout = const BoardLayout(),
}) async {
  final query = ParsedQuery.parse(text);
  final result = await QueryEngine(db, now: () => now).run(query);
  final board = await QueryBoard(
    db,
    now: () => now,
  ).build(query, result, layout: layout);
  return (query, board);
}

/// Each column's id and its cards' ids.
Map<String, List<String>> _columns(Board board) => {
  for (final c in board.columns) c.id: [for (final card in c.cards) card.id],
};

BoardColumn _column(Board board, String id) =>
    board.columns.firstWhere((c) => c.id == id);

BoardCard _card(Board board, String id) =>
    board.columns.expand((c) => c.cards).firstWhere((card) => card.id == id);

/// Moves the card [cardId] of the board of [text] to the column [to].
Future<Future<void> Function()> _move(
  String text,
  String cardId,
  String to,
) async {
  final (query, board) = await _board(text);
  return QueryBoard(db, now: () => now).move(
    query.group!,
    _card(board, cardId),
    board.columnOf(cardId)!,
    _column(board, to),
  );
}

void main() {
  sqfliteFfiInit();

  group('syntax', () {
    QueryError? error(String text) => ParsedQuery.tryParse(text).$2;

    test('view:board and its columns', () {
      final notes = ParsedQuery.parse('view:board group:Status show:a,b');
      expect(notes.view, QueryView.board);
      expect(notes.group, const PropertyGroup('status'));
      expect(notes.show, ['a', 'b']);
      expect(
        ParsedQuery.parse('is:task view:board').group,
        const StateGroup(),
        reason: 'tasks are grouped by state by default',
      );
      expect(
        ParsedQuery.parse('is:task view:board group:due').group,
        const DueGroup(),
      );
      expect(
        ParsedQuery.parse('view:board group:#Project/').group,
        const TagGroup('project'),
      );
      expect(ParsedQuery.parse('group:status').group, isNull, reason: 'list');
      expect(
        ParsedQuery.parse('view:board view:list group:x').view,
        QueryView.list,
      );
    });

    test('what a board cannot be', () {
      expect(error('view:board')!.kind, QueryErrorKind.boardNeedsGroup);
      expect(
        error('view:board group:state'),
        const QueryError(QueryErrorKind.groupNeedsTasks, 'group:state'),
      );
      expect(
        error('#a is:block view:board')!.kind,
        QueryErrorKind.boardOfBlocks,
      );
      expect(
        error('view:board group:x show:a,b,c,d')!.kind,
        QueryErrorKind.showTooMany,
      );
      expect(error('view:board group:#')!.kind, QueryErrorKind.badGroup);
      expect(error('view:board group:in')!.kind, QueryErrorKind.badGroup);
      expect(error('group:')!.kind, QueryErrorKind.badGroup);
    });
  });

  group('layout', () {
    BoardColumn column(String value, List<String> cards) => BoardColumn(
      BoardColumnKind.value,
      value: value,
      cards: [
        for (final id in cards)
          BoardCard(
            hit: NoteHit(
              noteId: id,
              noteTitle: id,
              folderTitle: null,
              created: now,
              modified: now,
            ),
          ),
      ],
    );

    test('what the layout names comes first, the rest in its order', () {
      final columns = [
        column('a', ['1', '2', '3']),
        column('b', []),
        column('c', ['4']),
      ];
      const layout = BoardLayout(
        columns: ['v:c', 'v:a'],
        cards: {
          'v:a': ['3', '1'],
        },
      );
      final arranged = Board.arrange(columns, layout);
      expect([for (final c in arranged) c.id], ['v:c', 'v:a', 'v:b']);
      expect([for (final c in arranged[1].cards) c.id], ['3', '1', '2']);
    });

    test('moves, kept as JSON, and pruned', () {
      var layout = const BoardLayout();
      layout = layout.withCardAt('2', 'v:b', 0, ['5']);
      layout = layout.withCardAt('2', 'v:a', 1, ['1', '2', '3']);
      expect(layout.cards, {
        'v:b': ['5'],
        'v:a': ['1', '2', '3'],
      }, reason: 'taken out of the column it was in');
      layout = layout.withColumnAt('v:b', 0, ['v:a', 'v:b']);
      expect(layout.columns, ['v:b', 'v:a']);
      expect(BoardLayout.decode(layout.encode()), layout);
      expect(BoardLayout.decode('not json'), const BoardLayout());

      final kept = layout.keeping({'v:a'}, {'1', '3'});
      expect(kept.columns, ['v:a']);
      expect(kept.cards, {
        'v:a': ['1', '3'],
      });
    });

    test('the column of a due date', () {
      TaskDue due(String text) => TaskDue.parse('x @$text')!;
      expect(QueryBoard.dueColumn(null, now), BoardColumnKind.none);
      expect(
        QueryBoard.dueColumn(due('2026-12-01'), now),
        BoardColumnKind.overdue,
      );
      expect(
        QueryBoard.dueColumn(due('2026-12-04 09:00'), now),
        BoardColumnKind.overdue,
        reason: 'its time has passed',
      );
      expect(
        QueryBoard.dueColumn(due('2026-12-04'), now),
        BoardColumnKind.today,
      );
      expect(
        QueryBoard.dueColumn(due('2026-12-10'), now),
        BoardColumnKind.week,
      );
      expect(
        QueryBoard.dueColumn(due('2026-12-11'), now),
        BoardColumnKind.later,
      );
    });

    test('a tag written or taken out', () {
      expect(
        QueryBoard.retag('ship it #p/todo now', 'p/todo', 'p/doing'),
        'ship it #p/doing now',
      );
      expect(QueryBoard.retag('ship it', null, 'p/doing'), 'ship it #p/doing');
      expect(QueryBoard.retag('ship #p/todo/x it', 'p/todo', null), 'ship it');
    });
  });

  group('on the database', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: BlockDatabase.schemaVersion,
          onCreate: BlockDatabase.onCreate,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      BlockDatabase.useDatabaseForTesting(db);
    });

    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    test('a property: one column per value in use, and "No value"', () async {
      await _note('a', 'Alpha', [('paragraph', 'book')]);
      await _note('b', 'Beta', [('paragraph', 'book')]);
      await _note('c', 'Gamma', [('paragraph', 'book')]);
      await _note('d', 'Delta', [('paragraph', 'other')]);
      await _prop('a', 'status', 'Reading');
      await _prop('b', 'Status', 'reading');
      await _prop('c', 'status', 'done');
      await _prop('d', 'status', 'abandoned');
      await _note('e', 'Epsilon', [('paragraph', 'book')]);
      await _prop('a', 'owner', 'Ann');

      final (_, board) = await _board(
        'book view:board group:status show:owner sort:title',
      );
      expect(_columns(board), {
        'v:abandoned': <String>[],
        'v:done': ['c'],
        'v:reading': ['a', 'b'],
        'none': ['e'],
      });
      expect(_card(board, 'a').shown, [('owner', 'Ann')]);
      expect(_card(board, 'b').shown, isEmpty);
    });

    test('moving a note writes its property, and undoes', () async {
      await _note('a', 'Alpha', []);
      await _note('b', 'Beta', []);
      await _prop('a', 'Status', 'todo');
      await _prop('b', 'status', 'done');
      const text = 'view:board group:status';

      final undo = await _move(text, 'a', 'v:done');
      expect(await BlockPropertyDatabase.getValue(db, 'a', 'Status'), 'done');
      await undo();
      expect(await BlockPropertyDatabase.getValue(db, 'a', 'Status'), 'todo');

      final clear = await _move(text, 'a', 'none');
      expect(await BlockPropertyDatabase.getValue(db, 'a', 'Status'), isNull);
      await clear();
      expect(await BlockPropertyDatabase.getValue(db, 'a', 'Status'), 'todo');
    });

    test('tasks by state, and ticked by a move', () async {
      await _note('w', 'Work', [('todoItem', 'write'), ('todoDone', 'read')]);
      const text = 'is:task view:board';
      final (_, board) = await _board(text);
      expect(_columns(board), {
        'todo': ['w-1'],
        'done': ['w-2'],
      });

      final undo = await _move(text, 'w-1', 'done');
      var rows = await db.query('block', where: 'id = ?', whereArgs: ['w-1']);
      expect(rows.single['type'], 'todoDone');
      await undo();
      rows = await db.query('block', where: 'id = ?', whereArgs: ['w-1']);
      expect(rows.single['type'], 'todoItem');
    });

    test('tasks by due date, and dated by a move', () async {
      await _note('w', 'Work', [
        ('todoItem', 'late @2026-12-01'),
        ('todoItem', 'now @2026-12-04'),
        ('todoItem', 'soon @2026-12-06 14:30'),
        ('todoItem', 'far @2027-01-10'),
        ('todoItem', 'whenever'),
      ]);
      const text = 'is:task view:board group:due show:due';
      final (_, board) = await _board(text);
      expect(_columns(board), {
        'overdue': ['w-1'],
        'today': ['w-2'],
        'week': ['w-3'],
        'later': ['w-4'],
        'none': ['w-5'],
      });
      expect(_column(board, 'overdue').acceptsCards, isFalse);
      expect(_card(board, 'w-3').shown, [('due', '2026-12-06 14:30')]);

      var undo = await _move(text, 'w-5', 'today');
      expect(await _text('w-5'), 'whenever @2026-12-04');
      await undo();
      expect(await _text('w-5'), 'whenever');

      undo = await _move(text, 'w-3', 'later');
      expect(await _text('w-3'), 'soon @2026-12-11 14:30', reason: 'its hour');
      await undo();
      await _move(text, 'w-1', 'none');
      expect(await _text('w-1'), 'late');
    });

    test('notes by child tag, retagged by a move', () async {
      await _note('a', 'Alpha', [('paragraph', 'start #p/todo here')]);
      await _note('b', 'Beta', [('paragraph', 'going #p/doing/fast')]);
      await _note('c', 'Gamma', [('paragraph', 'in #p only')]);
      const text = 'view:board group:#p';
      final (_, board) = await _board(text);
      expect(_columns(board), {
        'v:p/doing': ['b'],
        'v:p/todo': ['a'],
        'none': ['c'],
      });

      var undo = await _move(text, 'a', 'v:p/doing');
      expect(await _text('a-1'), 'start #p/doing here');
      await undo();
      expect(await _text('a-1'), 'start #p/todo here');

      // A note without the tag gets it in a paragraph at its end.
      undo = await _move(text, 'c', 'v:p/todo');
      final added = await db.rawQuery(
        "SELECT b.id, b.\"order\" AS ord, bc.content FROM block b "
        "JOIN block_content bc ON bc.block_id = b.id "
        "WHERE b.parent_id = 'c' AND b.type = 'paragraph' AND b.id != 'c-1'",
      );
      expect(added.single['content'], '#p/todo');
      expect(added.single['ord'], 2);
      expect(_columns((await _board(text)).$2)['v:p/todo'], contains('c'));
      await undo();
      expect(
        await db.query(
          'block',
          where: 'id = ?',
          whereArgs: [added.single['id']],
        ),
        isEmpty,
      );

      await _move(text, 'b', 'none');
      expect(await _text('b-1'), 'going');
    });

    test("tasks by child tag: their own tag first", () async {
      await _note('w', 'Work', [
        ('todoItem', 'one #p/todo'),
        ('todoItem', 'two'),
      ]);
      const text = 'is:task view:board group:#p';
      final (_, board) = await _board(text);
      expect(_columns(board), {
        'v:p/todo': ['w-1'],
        'none': ['w-2'],
      });
      await _move(text, 'w-2', 'v:p/todo');
      expect(await _text('w-2'), 'two #p/todo');
      await _move(text, 'w-1', 'none');
      expect(await _text('w-1'), 'one');
    });

    test('the layout is kept on a saved query block only', () async {
      await _note('q', 'Board', [('query', 'view:board group:status')]);
      final boards = QueryBoard(db);
      const layout = BoardLayout(columns: ['none']);
      expect(await boards.saveLayout('q-1', layout), isTrue);
      expect(await boards.layoutOf('q-1'), layout);
      expect(await boards.saveLayout('not-saved', layout), isFalse);
      expect(
        await BlockPropertyDatabase.userValues(db, 'q-1'),
        isEmpty,
        reason: 'an internal property',
      );
    });
  });
}
