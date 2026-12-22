import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/note_history.dart';
import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

late Database db;

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'n',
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

Future<void> _ctrl(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump();
}

List<String> _texts(WidgetTester tester) => [
  for (final f in tester.widgetList<TextField>(find.byType(TextField)))
    f.controller!.text,
];

TextEditingController _field(WidgetTester tester, int i) =>
    tester.widget<TextField>(find.byType(TextField).at(i)).controller!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  Future<BlockNode> open(WidgetTester tester) async {
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'one word', 1));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await settle(tester);
    return node;
  }

  IconButton button(WidgetTester tester, String key) =>
      tester.widget<IconButton>(find.byKey(ValueKey(key)));

  testWidgets('typing, Enter and a type change are undone and redone', (
    tester,
  ) async {
    final note = await open(tester);
    expect(button(tester, 'undo').onPressed, isNull);

    await tester.tap(find.text('one word'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(1), 'one word more');
    await tester.pump();
    expect(button(tester, 'undo').onPressed, isNotNull);

    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(_texts(tester), ['Plan', 'one word']);
    expect(button(tester, 'redo').onPressed, isNotNull);
    await _ctrl(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(_texts(tester), ['Plan', 'one word more']);

    // Enter in the middle: the block is cut and the rest goes to a new one.
    // Undone, it is one block again, in one step.
    final field = _field(tester, 1);
    field.selection = const TextSelection.collapsed(offset: 3);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(_texts(tester), ['Plan', 'one', ' word more']);

    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(_texts(tester), ['Plan', 'one word more']);
    // Ctrl+Y redoes too.
    await _ctrl(tester, LogicalKeyboardKey.keyY);
    expect(_texts(tester), ['Plan', 'one', ' word more']);

    // `# ` turns the block into a heading; undone, it is a paragraph again.
    await tester.tap(find.text(' word more'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(2), '# ');
    await tester.pump();
    await tester.pump();
    expect(note.children![2].type, BlockType.heading1);

    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(_texts(tester), ['Plan', 'one', ' word more']);
    expect(note.children![2].type, BlockType.paragraph);

    // The buttons of the bar do the same.
    await tester.tap(find.byKey(const ValueKey('undo')));
    await tester.pump();
    await tester.pump();
    expect(_texts(tester), ['Plan', 'one word more']);
    await tester.tap(find.byKey(const ValueKey('redo')));
    await tester.pump();
    await tester.pump();
    expect(_texts(tester), ['Plan', 'one', ' word more']);

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 8);
  });

  testWidgets('a deleted block comes back with its id', (tester) async {
    final note = await open(tester);
    await tester.tap(find.text('one word'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(tester, rounds: 4);
    expect(_texts(tester), ['Plan']);

    await tester.tap(find.byKey(const ValueKey('undo')));
    await tester.pump();
    await tester.pump();
    expect(_texts(tester), ['Plan', '']);
    await tester.tap(find.byKey(const ValueKey('undo')));
    await tester.pump();
    await tester.pump();
    expect(_texts(tester), ['Plan', 'one word']);
    // The same block, so references and links to it still hold.
    expect([for (final c in note.children!) c.id], ['n-t', 'n-1']);
    expect(note.children![1].blockContent.id, 'c-n-1');

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 8);
  });

  testWidgets('a key looks at its block only, a heading at the outline too '
      '(FR-15.1)', (tester) async {
    final history = NoteHistory();
    final outline = NoteOutline();
    addTearDown(history.dispose);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'one', 1))
      ..add(_node('n-2', BlockType.heading2, 'Then', 2))
      ..add(_node('n-3', BlockType.paragraph, 'three', 3));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: RichTextEditor(node: node, history: history, outline: outline),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('one'));
    await tester.pump();
    final before = history.current!.blocks;

    await tester.enterText(find.byType(TextField).at(1), 'one more');
    await tester.pump();
    final after = history.current!.blocks;
    expect([for (final b in after) b.text], ['Plan', 'one more', 'Then', 'three']);
    for (final i in [0, 2, 3]) {
      expect(after[i], same(before[i]), reason: 'block $i was not looked at');
    }

    // The caret alone copies nothing.
    _field(tester, 1).selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    expect(history.current!.blocks, same(after));
    expect(history.current!.selection!.baseOffset, 2);

    await tester.enterText(find.byType(TextField).at(2), 'Next');
    await tester.pump();
    expect([for (final h in outline.headings) h.text], ['Next']);

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 8);
  });
}
