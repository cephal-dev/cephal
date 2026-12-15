import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/query/query_completion.dart';
import 'package:Cephal/query/query_guide.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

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

/// A saved note [id] with its title and (type, text) blocks `id-1`...
Future<void> _saved(
  String id,
  String title,
  List<(String, String)> blocks,
) async {
  await _row(id, 'note', title);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < blocks.length; i++) {
    await _row(
      '$id-${i + 1}',
      blocks[i].$1,
      blocks[i].$2,
      parentId: id,
      order: i + 1.0,
    );
  }
}

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'q',
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: text,
      createdAt: now,
      updatedAt: now,
    ),
    children: type == BlockType.note ? [] : null,
    createdAt: now,
    updatedAt: now,
  );
}

/// The note `q`, titled Board, holding [blocks] (saved too).
Future<BlockNode> _queryNote(List<(BlockType, String)> blocks) async {
  await _saved('q', 'Board', [for (final b in blocks) (b.$1.name, b.$2)]);
  final note = _node('q', BlockType.note, 'Board', 0);
  note.children!.add(_node('q-t', BlockType.heading1, 'Board', 0));
  for (var i = 0; i < blocks.length; i++) {
    note.children!.add(
      _node('q-${i + 1}', blocks[i].$1, blocks[i].$2, i + 1.0),
    );
  }
  return note;
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _open(WidgetTester tester, BlockNode node) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: node),
    ),
  );
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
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

  testWidgets('the result is drawn under the query and follows its text', (
    tester,
  ) async {
    late BlockNode note;
    await tester.runAsync(() async {
      await _saved('a', 'Alpha', [('paragraph', 'green tea')]);
      await _saved('b', 'Beta', [('paragraph', 'black coffee')]);
      note = await _queryNote([(BlockType.query, 'tea OR coffee sort:title')]);
    });
    await _open(tester, note);

    expect(find.text('2 results'), findsOneWidget);
    expect(find.byKey(const ValueKey('query-hit-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('query-hit-b')), findsOneWidget);
    // The query's own note is not in it, though its text holds the words.
    expect(find.byKey(const ValueKey('query-hit-q')), findsNothing);

    await tester.tap(find.byType(TextField).at(1));
    await _type(tester, 'coffee');
    await _settle(tester);
    expect(find.text('1 result'), findsOneWidget);
    expect(find.byKey(const ValueKey('query-hit-a')), findsNothing);

    await _type(tester, 'is:nothing');
    await _settle(tester);
    expect(
      find.text('is:nothing: use is:task, is:open, is:done or is:block.'),
      findsOneWidget,
    );
    await _finish(tester);
  });

  testWidgets('ticking a task of the result updates its note', (tester) async {
    late BlockNode note;
    await tester.runAsync(() async {
      await _saved('w', 'Work', [('todoItem', 'send the report')]);
      note = await _queryNote([(BlockType.query, 'is:task')]);
    });
    await _open(tester, note);

    expect(find.text('send the report'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('query-todo-w-1')));
    await _settle(tester);

    late String type;
    await tester.runAsync(() async {
      final rows = await db.query('block', where: 'id = ?', whereArgs: ['w-1']);
      type = rows.single['type'] as String;
    });
    expect(type, 'todoDone');
    expect(
      tester
          .widget<Checkbox>(find.byKey(const ValueKey('query-todo-w-1')))
          .value,
      isTrue,
    );
    await _finish(tester);
  });

  testWidgets('```query then Enter makes a query block', (tester) async {
    late BlockNode note;
    await tester.runAsync(
      () async => note = await _queryNote([(BlockType.paragraph, '')]),
    );
    await _open(tester, note);

    await tester.tap(find.byType(TextField).at(1));
    await _type(tester, '```');
    expect(note.children![1].type, BlockType.code);
    await _type(tester, 'query');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);

    expect(note.children![1].type, BlockType.query);
    expect(note.children![1].blockContent.content, '');
    expect(find.byKey(const ValueKey('query-error')), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('the word typed is completed from the keyboard', (tester) async {
    late BlockNode note;
    await tester.runAsync(
      () async => note = await _queryNote([(BlockType.query, '')]),
    );
    await _open(tester, note);
    final query = note.children![1];

    await tester.tap(find.byType(TextField).at(1));
    await _type(tester, 'i');
    await _settle(tester, rounds: 3);
    expect(find.byKey(const ValueKey('query-suggestion-is:')), findsOneWidget);
    expect(find.byKey(const ValueKey('query-suggestion-in:')), findsOneWidget);
    expect(find.text('a folder and its sub-folders'), findsOneWidget);

    // Down to in:, back up to is:, then Tab takes it and waits for a value.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _settle(tester, rounds: 3);
    expect(query.blockContent.content, 'is:');
    expect(
      find.byKey(const ValueKey('query-suggestion-is:open')),
      findsOneWidget,
    );

    await _type(tester, 'is:o');
    await _settle(tester, rounds: 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(query.blockContent.content, 'is:open ');
    expect(note.children!.length, 2, reason: 'Enter made no new block');
    expect(find.byKey(const ValueKey('query-suggestions')), findsNothing);

    // Escape puts the list away until the text changes.
    await _type(tester, 'is:open du');
    await _settle(tester, rounds: 3);
    expect(find.byKey(const ValueKey('query-suggestions')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const ValueKey('query-suggestions')), findsNothing);
    await _type(tester, 'is:open due');
    await _settle(tester, rounds: 3);
    expect(find.byKey(const ValueKey('query-suggestions')), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('a tag of the workspace is suggested and taken by a tap', (
    tester,
  ) async {
    late BlockNode note;
    await tester.runAsync(() async {
      await _saved('a', 'Alpha', [('paragraph', 'green tea #drinks')]);
      await db.insert('block_tags', {'block_id': 'a-1', 'tag': 'drinks'});
      note = await _queryNote([(BlockType.query, '')]);
    });
    await _open(tester, note);

    await tester.tap(find.byType(TextField).at(1));
    await _type(tester, '#dr');
    await _settle(tester, rounds: 3);
    await tester.tap(find.byKey(const ValueKey('query-suggestion-#drinks')));
    await _settle(tester);

    expect(note.children![1].blockContent.content, '#drinks ');
    expect(find.byKey(const ValueKey('query-hit-a')), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('a card dragged to another column writes the note, and undoes', (
    tester,
  ) async {
    late BlockNode note;
    await tester.runAsync(() async {
      await _saved('a', 'Alpha', []);
      await _saved('b', 'Beta', []);
      await BlockPropertyDatabase.setValue(db, 'a', 'status', 'todo');
      await BlockPropertyDatabase.setValue(db, 'b', 'status', 'done');
      note = await _queryNote([(BlockType.query, 'view:board group:status')]);
    });
    await _open(tester, note);

    expect(find.byKey(const ValueKey('query-board')), findsOneWidget);
    expect(find.text('No value'), findsOneWidget);
    final card = find.byKey(const ValueKey('board-card-a'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-v:todo')),
        matching: card,
      ),
      findsOneWidget,
    );

    // A long press picks the card up (as on phones), then it is dropped.
    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(
      tester.getBottomLeft(find.byKey(const ValueKey('board-column-v:done'))) +
          const Offset(20, -10),
    );
    await tester.pump();
    await gesture.up();
    await _settle(tester);

    Future<String?> status() async {
      String? value;
      await tester.runAsync(
        () async =>
            value = await BlockPropertyDatabase.getValue(db, 'a', 'status'),
      );
      return value;
    }

    expect(await status(), 'done');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-v:done')),
        matching: find.byKey(const ValueKey('board-card-a')),
      ),
      findsOneWidget,
    );
    expect(find.text('Moved to done'), findsOneWidget);
    late String? layout;
    await tester.runAsync(
      () async =>
          layout = await BlockPropertyDatabase.getValue(
            db,
            'q-1',
            BlockPropertyDatabase.keyBoard,
          ),
    );
    expect(layout, contains('"v:done":["b","a"]'));

    await tester.tap(find.byKey(const ValueKey('board-undo')));
    await _settle(tester);
    expect(await status(), 'todo');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('board-column-v:todo')),
        matching: find.byKey(const ValueKey('board-card-a')),
      ),
      findsOneWidget,
    );
    await _finish(tester);
  });

  testWidgets('an empty query lists every command', (tester) async {
    late BlockNode note;
    await tester.runAsync(
      () async => note = await _queryNote([(BlockType.query, '')]),
    );
    await _open(tester, note);
    final query = note.children![1];

    await tester.tap(find.byType(TextField).at(1));
    await _settle(tester, rounds: 3);
    for (final command in QueryCompletion.commands) {
      expect(
        find.byKey(ValueKey('query-suggestion-${command.insert}')),
        findsOneWidget,
      );
    }
    // No line is chosen: Tab takes nothing until the down arrow.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _settle(tester, rounds: 3);
    expect(query.blockContent.content, '');

    await tester.tap(find.byType(TextField).at(1));
    await _settle(tester, rounds: 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester, rounds: 3);
    expect(query.blockContent.content, 'is:');
    await _finish(tester);
  });

  testWidgets('an example of the help becomes the query', (tester) async {
    late BlockNode note;
    await tester.runAsync(
      () async => note = await _queryNote([(BlockType.query, 'tea')]),
    );
    await _open(tester, note);

    await tester.tap(find.byKey(const ValueKey('query-help-button')));
    await _settle(tester, rounds: 3);
    // The help now opens with a paragraph: the example may be below.
    final example = find.byKey(const ValueKey('query-example-modified:7d'));
    await tester.ensureVisible(example);
    await tester.pump();
    await tester.tap(example);
    await _settle(tester);

    expect(find.byKey(const ValueKey('query-help')), findsNothing);
    expect(note.children![1].blockContent.content, 'modified:7d');
    await _finish(tester);
  });

  test('every example of the help is a valid query', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    for (final example in queryExamples(l10n)) {
      expect(
        ParsedQuery.tryParse(example.code).$2,
        isNull,
        reason: example.code,
      );
    }
  });

  test('every term of the syntax guide is a valid query', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    // The options of the last group need others (a board needs a group).
    final groups = queryGuide(l10n);
    for (final group in groups.take(groups.length - 1)) {
      for (final entry in group.entries) {
        for (final term in entry.code.split('  ')) {
          expect(ParsedQuery.tryParse(term).$2, isNull, reason: term);
        }
      }
    }
  });

  test('a query goes to Markdown as a fenced block and comes back', () {
    final note = _node('n', BlockType.note, 'N', 0);
    final blocks = [
      _node('t', BlockType.heading1, 'N', 0),
      _node('x', BlockType.query, '#idea is:block', 1),
    ];
    note.children!.addAll(blocks);
    final md = MarkdownExporter.note(blocks);
    expect(md, contains('```query\n#idea is:block\n```'));

    final parsed = MarkdownParser.parse(md);
    expect([
      for (final b in parsed.blocks) (b.type, b.text),
    ], contains((BlockType.query, '#idea is:block')));
  });
}
