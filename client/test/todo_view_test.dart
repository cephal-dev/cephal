import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/editor/todo_view.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Ticked to-dos hidden, or moved to the bottom of their list (FR-3.32).
late Database db;

const open_ = BlockType.todoItem;
const done = BlockType.todoDone;
const text = BlockType.paragraph;

/// `withDoneLast` on (name, type, depth) rows, giving the names.
List<String> _sorted(List<(String, BlockType, int)> rows) => [
  for (final r in withDoneLast(rows, depth: (r) => r.$3, type: (r) => r.$2))
    r.$1,
];

BlockNode _node(
  String id,
  BlockType type,
  String content,
  double order, {
  String parent = 'n',
}) {
  final now = DateTime(2026);
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : parent,
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: content,
      createdAt: now,
      updatedAt: now,
    ),
    children: type == BlockType.note ? [] : null,
    createdAt: now,
    updatedAt: now,
  );
}

BlockNode _note() {
  final note = _node('n', BlockType.note, 'Courses', 0);
  note.children!.addAll([
    _node('t', BlockType.heading1, 'Courses', 0),
    _node('a', done, 'pain', 1),
    _node('b', open_, 'lait', 2),
    _node('c', done, 'oeufs', 3),
    _node('d', open_, 'riz', 4),
    _node('p', text, 'fin', 5),
  ]);
  return note;
}

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

List<String> _shown(WidgetTester tester) => [
  for (final f in tester.widgetList<TextField>(find.byType(TextField)))
    f.controller!.text,
];

Future<void> _open(WidgetTester tester, BlockNode note) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: note),
    ),
  );
  await _settle(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

Future<void> _choose(WidgetTester tester, String item) async {
  await tester.tap(find.byKey(const ValueKey('todo-view')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(item)));
  await tester.pumpAndSettle();
}

/// Ticks or unticks the to-do whose text is [label].
Future<void> _tick(WidgetTester tester, String label) async {
  final index = _shown(tester)
      .skip(1)
      .where((t) => t != 'fin')
      .toList()
      .indexOf(label);
  await tester.tap(find.byType(Checkbox).at(index));
  await tester.pump();
  await tester.pump();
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

  group('withDoneLast', () {
    test('moves ticked to-dos down within each list', () {
      expect(
        _sorted([
          ('a', done, 0),
          ('b', open_, 0),
          ('c', done, 0),
          ('d', open_, 0),
          ('title', text, 0),
          ('e', done, 0),
          ('f', open_, 0),
        ]),
        ['b', 'd', 'a', 'c', 'title', 'f', 'e'],
      );
    });

    test('a block moves with what is under it; nested lists sort too', () {
      expect(
        _sorted([
          ('a', done, 0),
          ('a1', text, 1),
          ('b', open_, 0),
          ('b1', done, 1),
          ('b2', open_, 1),
        ]),
        ['b', 'b2', 'b1', 'a', 'a1'],
      );
    });

    test('a ticked to-do with an unticked one under it stays up', () {
      expect(
        _sorted([
          ('a', done, 0),
          ('a1', open_, 1),
          ('b', done, 0),
          ('c', open_, 0),
        ]),
        ['a', 'a1', 'c', 'b'],
      );
    });
  });

  test('the view is read back as written', () {
    const view = TodoView(hideDone: true, doneLast: true);
    expect(TodoView.decode(view.encode()), view);
    expect(const TodoView().encode(), isNull);
    expect(TodoView.decode(null), const TodoView());
  });

  testWidgets('ticked to-dos hide and show again, without leaving the note', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);

    await _choose(tester, 'todo-hide-done');
    expect(_shown(tester), ['Courses', 'lait', 'riz', 'fin']);
    expect(note.children!.length, 6);

    // One ticked now goes too.
    await _tick(tester, 'lait');
    expect(_shown(tester), ['Courses', 'riz', 'fin']);

    await _choose(tester, 'todo-hide-done');
    expect(_shown(tester), ['Courses', 'pain', 'lait', 'oeufs', 'riz', 'fin']);
    await _close(tester);
  });

  testWidgets('ticked to-dos move to the bottom, then as they are ticked', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);

    await _choose(tester, 'todo-done-last');
    expect(_shown(tester), ['Courses', 'lait', 'riz', 'pain', 'oeufs', 'fin']);

    await _tick(tester, 'lait');
    expect(_shown(tester), ['Courses', 'riz', 'lait', 'pain', 'oeufs', 'fin']);

    await _tick(tester, 'oeufs');
    expect(_shown(tester), ['Courses', 'riz', 'oeufs', 'lait', 'pain', 'fin']);

    // The orders follow what is shown.
    final orders = [for (final b in note.children!) b.order];
    expect(orders, [...orders]..sort());
    await _close(tester);
  });

  testWidgets('the choice is saved with the note', (tester) async {
    await _open(tester, _note());
    await _choose(tester, 'todo-hide-done');
    await _choose(tester, 'todo-done-last');
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await _close(tester);

    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      rows = await db.query(
        'block_property',
        where: 'block_id = ? AND key = ?',
        whereArgs: ['n', BlockPropertyDatabase.keyTodoView],
      );
    });
    expect(rows.single['value'], 'hide,bottom');

    await _open(tester, _note());
    expect(_shown(tester), isNot(contains('pain')));
    expect(
      tester.state<RichTextEditorState>(find.byType(RichTextEditor)).todoView,
      const TodoView(hideDone: true, doneLast: true),
    );
    await _close(tester);
  });

  testWidgets('going to a hidden to-do shows it', (tester) async {
    await _open(tester, _note());
    await _choose(tester, 'todo-hide-done');
    final state = tester.state<RichTextEditorState>(
      find.byType(RichTextEditor),
    );
    // Not awaited: it waits for frames, which only the pumps below draw.
    state.scrollToBlock('c');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_shown(tester), contains('oeufs'));
    expect(_shown(tester), isNot(contains('pain')));
    await _close(tester);
  });

  testWidgets('a note without to-dos has no button', (tester) async {
    final note = _node('n', BlockType.note, 'Texte', 0);
    note.children!.add(_node('t', BlockType.heading1, 'Texte', 0));
    await _open(tester, note);
    expect(find.byKey(const ValueKey('todo-view')), findsNothing);
    await _close(tester);
  });
}
