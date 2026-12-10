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
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lists of to-dos and their filter: ticked ones hidden or moved to the
/// bottom (FR-3.32).
late Database db;

const todo = BlockType.todoItem;
const done = BlockType.todoDone;
const text = BlockType.paragraph;
const list = BlockType.todoList;

/// A block of the pure tests: its id, parent and type.
class _B {
  _B(this.id, this.parent, this.type);
  final String id;
  String parent;
  final BlockType type;
  @override
  String toString() => '$id<$parent';
}

/// [arrangeTodoLists] on [blocks], as `id<parent` strings; new lists are
/// `L1`, `L2`... and say which list they replace part of.
List<String> _arrange(List<_B> blocks) {
  var made = 0;
  final from = <String, String?>{};
  final out = arrangeTodoLists<_B>(
    blocks,
    root: 'n',
    id: (b) => b.id,
    parent: (b) => b.parent,
    type: (b) => b.type,
    isTodo: (b) => b.type == todo || b.type == done,
    setParent: (b, p) => b.parent = p,
    newList: (p, _, f) {
      final id = 'L${++made}';
      from[id] = f?.id;
      return _B(id, p, list);
    },
  );
  return [
    for (final b in out)
      from.containsKey(b.id) && from[b.id] != null
          ? '${b.id}<${b.parent} from ${from[b.id]}'
          : '$b',
  ];
}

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

/// Courses: a paragraph, two to-do lists apart.
BlockNode _note() {
  final note = _node('n', BlockType.note, 'Courses', 0);
  note.children!.addAll([
    _node('t', BlockType.heading1, 'Courses', 0),
    _node('p', text, 'Marché', 1),
    _node('a', done, 'pain', 2),
    _node('b', todo, 'lait', 3),
    _node('c', done, 'oeufs', 4),
    _node('d', todo, 'riz', 5),
    _node('q', text, 'Bricolage', 6),
    _node('e', done, 'vis', 7),
    _node('f', todo, 'colle', 8),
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

/// The list blocks of the note, in order.
List<BlockNode> _lists(BlockNode note) => [
  for (final b in note.children!)
    if (b.type == list) b,
];

/// The texts of the blocks under [listId].
List<String> _items(BlockNode note, String listId) => [
  for (final b in note.children!)
    if (b.parentId == listId) b.blockContent.content ?? '',
];

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.controller!.text == label,
);

/// Puts the caret in [label]'s block, at [offset] (its end by default).
Future<void> _caret(WidgetTester tester, String label, {int? offset}) async {
  await tester.tap(_field(label));
  await tester.pump();
  tester
      .widget<TextField>(_field(label))
      .controller!
      .selection = TextSelection.collapsed(offset: offset ?? label.length);
  await tester.pump();
}

/// Chooses [item] (`todo-hide-done` or `todo-done-last`) in the menu of
/// [listId], from the caret in its first item.
Future<void> _choose(
  WidgetTester tester,
  BlockNode note,
  String listId,
  String item,
) async {
  final first = note.children!.firstWhere((b) => b.parentId == listId);
  await _caret(tester, first.blockContent.content!);
  await tester.tap(find.byKey(ValueKey('todo-view-$listId')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('$item-$listId')));
  await tester.pumpAndSettle();
}

Future<void> _tick(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('todo-$id')));
  await tester.pump();
  await tester.pump();
}

/// Ctrl+Z, or Ctrl+Shift+Z for [redo].
Future<void> _undo(WidgetTester tester, {bool redo = false}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (redo) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
  if (redo) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester, rounds: 3);
}

bool _barShown(WidgetTester tester, String listId) =>
    tester
        .widget<Visibility>(
          find.ancestor(
            of: find.byKey(ValueKey('todo-view-$listId')),
            matching: find.byType(Visibility),
          ),
        )
        .visible;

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

  group('arrangeTodoLists', () {
    test('each run of to-dos gets its list; the title stays out', () {
      expect(
        _arrange([
          _B('t', 'n', text),
          _B('a', 'n', todo),
          _B('b', 'n', done),
          _B('p', 'n', text),
          _B('c', 'n', todo),
        ]),
        ['t<n', 'L1<n', 'a<L1', 'b<L1', 'p<n', 'L2<n', 'c<L2'],
      );
    });

    test('a list keeps its id; to-dos next to it join it', () {
      expect(
        _arrange([
          _B('t', 'n', text),
          _B('x', 'n', todo),
          _B('L', 'n', list),
          _B('a', 'L', todo),
          _B('y', 'n', todo),
        ]),
        ['t<n', 'L<n', 'x<L', 'a<L', 'y<L'],
      );
    });

    test('two lists that meet become the first one', () {
      expect(
        _arrange([
          _B('t', 'n', text),
          _B('L', 'n', list),
          _B('a', 'L', todo),
          _B('M', 'n', list),
          _B('b', 'M', todo),
        ]),
        ['t<n', 'L<n', 'a<L', 'b<L'],
      );
    });

    test('a paragraph leaves its list, which goes on after it', () {
      expect(
        _arrange([
          _B('t', 'n', text),
          _B('L', 'n', list),
          _B('a', 'L', todo),
          _B('p', 'L', text),
          _B('b', 'L', todo),
        ]),
        ['t<n', 'L<n', 'a<L', 'p<n', 'L1<n from L', 'b<L1'],
      );
    });

    test('an empty list goes; nested to-dos get their own list', () {
      expect(
        _arrange([
          _B('t', 'n', text),
          _B('E', 'n', list),
          _B('a', 'n', todo),
          _B('a1', 'a', todo),
          _B('a2', 'a', text),
        ]),
        ['t<n', 'L1<n', 'a<L1', 'L2<a', 'a1<L2', 'a2<a'],
      );
    });
  });

  test('withDoneLast moves the ticked items of the list only', () {
    final rows = [
      ('a', done, 1),
      ('a-list', list, 2),
      ('a1', done, 3),
      ('a2', todo, 3),
      ('b', todo, 1),
      ('c', done, 1),
    ];
    expect(
      [
        for (final r in withDoneLast(
          rows,
          depth: (r) => r.$3,
          type: (r) => r.$2,
        ))
          r.$1,
      ],
      // a keeps a to-do under it: not done; its own list is left as it is.
      ['a', 'a-list', 'a1', 'a2', 'b', 'c'],
    );
  });

  test('the view is read back as written', () {
    const view = TodoView(hideDone: true, doneLast: true);
    expect(TodoView.decode(view.encode()), view);
    expect(const TodoView().encode(), isNull);
  });

  test('Markdown does not see the list block', () {
    final note = [
      _node('t', BlockType.heading1, 'Courses', 0),
      _node('L', list, '', 1),
      _node('a', todo, 'lait', 0, parent: 'L'),
      _node('b', done, 'pain', 1, parent: 'L'),
    ];
    expect(
      MarkdownExporter.note(note),
      '# Courses\n\n- [ ] lait\n- [x] pain\n',
    );
  });

  testWidgets('a note opens with its to-dos in lists, saved', (tester) async {
    final note = _note();
    await _open(tester, note);
    final lists = _lists(note);
    expect(lists, hasLength(2));
    expect(_items(note, lists[0].id), ['pain', 'lait', 'oeufs', 'riz']);
    expect(_items(note, lists[1].id), ['vis', 'colle']);
    // Drawn as before: one field per item, the bar has none.
    expect(_shown(tester), [
      'Courses',
      'Marché',
      'pain',
      'lait',
      'oeufs',
      'riz',
      'Bricolage',
      'vis',
      'colle',
    ]);
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await _close(tester);
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      rows = await db.query(
        'block',
        where: 'parent_id = ?',
        whereArgs: [lists[0].id],
      );
    });
    expect(rows, hasLength(4));
  });

  testWidgets('the filter shows with the caret in its list', (tester) async {
    final note = _note();
    await _open(tester, note);
    final lists = _lists(note);
    expect(_barShown(tester, lists[0].id), isFalse);
    await _caret(tester, 'lait');
    expect(_barShown(tester, lists[0].id), isTrue);
    expect(_barShown(tester, lists[1].id), isFalse);
    await _close(tester);
  });

  testWidgets('one list hides its ticked to-dos, the other not', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);
    final first = _lists(note)[0].id;
    await _choose(tester, note, first, 'todo-hide-done');
    expect(_shown(tester), [
      'Courses',
      'Marché',
      'lait',
      'riz',
      'Bricolage',
      'vis',
      'colle',
    ]);
    expect(find.byKey(ValueKey('todo-hidden-$first')), findsOneWidget);
    // Still in the note; the filter stays shown while it is on.
    expect(note.children!.length, 11);
    await tester.tap(find.text('Bricolage'));
    await tester.pump();
    expect(_barShown(tester, first), isTrue);

    await _tick(tester, 'b');
    await tester.pump();
    expect(_shown(tester), isNot(contains('lait')));
    await _close(tester);
  });

  testWidgets('ticked to-dos go to the bottom of their list', (tester) async {
    final note = _note();
    await _open(tester, note);
    final first = _lists(note)[0].id;
    await _choose(tester, note, first, 'todo-done-last');
    expect(_items(note, first), ['lait', 'riz', 'pain', 'oeufs']);
    await _tick(tester, 'b');
    expect(_items(note, first), ['riz', 'lait', 'pain', 'oeufs']);
    // The other list is as it was.
    expect(_items(note, _lists(note)[1].id), ['vis', 'colle']);
    await _close(tester);
  });

  testWidgets('the view stays with its list', (tester) async {
    final note = _note();
    await _open(tester, note);
    final first = _lists(note)[0].id;
    await _choose(tester, note, first, 'todo-hide-done');
    // The autosave runs 2 s after a change.
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester, rounds: 40);
    await _close(tester);

    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      rows = await db.query(
        'block_property',
        where: 'key = ?',
        whereArgs: [BlockPropertyDatabase.keyTodoView],
      );
    });
    expect(rows.single['block_id'], first);
    expect(rows.single['value'], 'hide');

    await _open(tester, note);
    expect(_shown(tester), isNot(contains('pain')));
    expect(_shown(tester), contains('vis'));
    expect(
      tester
          .state<RichTextEditorState>(find.byType(RichTextEditor))
          .todoViewOf(first),
      const TodoView(hideDone: true),
    );
    await _close(tester);
  });

  testWidgets('Enter on an empty last to-do leaves the list', (tester) async {
    final note = _note();
    await _open(tester, note);
    await _caret(tester, 'colle');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester, rounds: 2);
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester, rounds: 2);
    final last = note.children!.last;
    expect(last.type, text);
    expect(last.parentId, 'n');
    expect(_items(note, _lists(note)[1].id), ['vis', 'colle']);
    await _close(tester);
  });

  testWidgets('a to-do typed between two lists joins them', (tester) async {
    final note = _note();
    await _open(tester, note);
    final first = _lists(note)[0].id;
    await _caret(tester, 'Bricolage', offset: 0);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '[ ] Bricolage',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await _settle(tester, rounds: 3);
    expect(_lists(note), hasLength(1));
    expect(_items(note, first), [
      'pain',
      'lait',
      'oeufs',
      'riz',
      'Bricolage',
      'vis',
      'colle',
    ]);
    await _close(tester);
  });

  testWidgets('the first to-do moves up out of its list', (tester) async {
    final note = _note();
    await _open(tester, note);
    await _caret(tester, 'vis');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await _settle(tester, rounds: 3);
    // Above "Bricolage", at the end of the first list.
    expect(_shown(tester), [
      'Courses',
      'Marché',
      'pain',
      'lait',
      'oeufs',
      'riz',
      'vis',
      'Bricolage',
      'colle',
    ]);
    expect(_items(note, _lists(note)[0].id).last, 'vis');
    await _close(tester);
  });

  testWidgets('Backspace at the start of a list merges above it', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);
    await _caret(tester, 'vis', offset: 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await _settle(tester, rounds: 3);
    expect(_shown(tester), contains('Bricolagevis'));
    expect(_items(note, _lists(note)[1].id), ['colle']);
    await _close(tester);
  });

  testWidgets('going to a hidden to-do shows it', (tester) async {
    final note = _note();
    await _open(tester, note);
    await _choose(tester, note, _lists(note)[0].id, 'todo-hide-done');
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

  testWidgets('undo takes back a move to the bottom, with the tick', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);
    final first = _lists(note)[0].id;
    await _choose(tester, note, first, 'todo-done-last');
    await _settle(tester, rounds: 2);
    await _tick(tester, 'b');
    await _settle(tester, rounds: 2);
    expect(_items(note, first), ['riz', 'lait', 'pain', 'oeufs']);
    await _caret(tester, 'riz');
    await _undo(tester);
    expect(_items(note, first), ['lait', 'riz', 'pain', 'oeufs']);
    expect(note.children!.firstWhere((b) => b.id == 'b').type, todo);
    await _close(tester);
  });

  testWidgets('undo splits two lists joined by a to-do, redo joins them', (
    tester,
  ) async {
    final note = _note();
    await _open(tester, note);
    final ids = [for (final l in _lists(note)) l.id];
    await _caret(tester, 'Bricolage', offset: 0);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '[ ] Bricolage',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await _settle(tester, rounds: 3);
    expect(_lists(note), hasLength(1));

    await _undo(tester);
    expect([for (final l in _lists(note)) l.id], ids);
    expect(note.children!.firstWhere((b) => b.id == 'q').type, text);
    expect(_items(note, ids[1]), ['vis', 'colle']);
    // Taking it back does not group the blocks again by itself.
    await _settle(tester, rounds: 3);
    expect(_lists(note), hasLength(2));

    await _undo(tester, redo: true);
    expect(_lists(note), hasLength(1));
    expect(_items(note, ids[0]), contains('Bricolage'));
    await _close(tester);
  });

  testWidgets('a to-do dragged into another list joins it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final note = _note();
    await _open(tester, note);
    final lists = [for (final l in _lists(note)) l.id];
    // The handle on the row of "vis".
    final row = tester.getCenter(_field('vis')).dy;
    final handles = find.byIcon(Icons.drag_handle);
    final at = [
      for (var k = 0; k < handles.evaluate().length; k++)
        tester.getCenter(handles.at(k)),
    ].firstWhere((c) => (c.dy - row).abs() < 12);
    final gesture = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(tester.getCenter(_field('oeufs')));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await _settle(tester, rounds: 6);
    expect(_items(note, lists[0]), ['pain', 'lait', 'vis', 'oeufs', 'riz']);
    expect(_items(note, lists[1]), ['colle']);
    await _close(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
