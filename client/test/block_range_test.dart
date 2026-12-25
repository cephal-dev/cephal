import 'package:Cephal/editor/block_range.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Selecting text over several blocks (FR-3.34).
late Database db;
String? clipboard;

BlockNode _node(
  String id,
  BlockType type,
  String text,
  double order, {
  String parent = 'n',
}) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : parent,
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

List<BlockNode> _plain() => [
  _node('t', BlockType.heading1, 'Plan', 0),
  _node('a', BlockType.paragraph, 'alpha one', 1),
  _node('b', BlockType.paragraph, 'beta two', 2),
  _node('c', BlockType.paragraph, 'gamma three', 3),
  _node('d', BlockType.paragraph, 'delta four', 4),
];

List<String> _tree(BlockNode note) {
  final depth = <String, int>{};
  return [
    for (final b in note.children!)
      () {
        final d = b.parentId == 'n' ? 0 : (depth[b.parentId] ?? 90) + 1;
        depth[b.id] = d;
        return '${b.blockContent.content}@$d';
      }(),
  ];
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool control = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

RichTextEditorState _editor(WidgetTester tester) =>
    tester.state<RichTextEditorState>(find.byType(RichTextEditor));

EditorBlock _block(WidgetTester tester, String id) =>
    _editor(tester).editorBlocks.firstWhere((b) => b.node.id == id);

/// Where the caret at [offset] of a block is on screen.
Offset _at(WidgetTester tester, String id, int offset) {
  final render = _block(tester, id).renderEditable!;
  return render.localToGlobal(
    render.getLocalRectForCaret(TextPosition(offset: offset)).center,
  );
}

/// What is selected, as `id:text` per block.
List<String> _selected(WidgetTester tester) => [
  for (final p in _editor(tester).rangeParts)
    '${p.block.node.id}:${p.block.text.substring(p.start, p.end)}',
];

Future<void> _drag(
  WidgetTester tester,
  String from,
  int a,
  String to,
  int b,
) async {
  final start = _at(tester, from, a);
  final end = _at(tester, to, b);
  final mouse = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
  await tester.pump();
  for (var i = 1; i <= 6; i++) {
    await mouse.moveTo(Offset.lerp(start, end, i / 6)!);
    await tester.pump();
  }
  await mouse.up();
  await tester.pump();
  await tester.pump();
}

final _desktop = TargetPlatformVariant.only(TargetPlatform.linux);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    clipboard = null;
    RangeCopy.last = null;
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  Future<BlockNode> open(WidgetTester tester, [List<BlockNode>? blocks]) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        if (call.method == 'Clipboard.getData') {
          return clipboard == null ? null : {'text': clipboard};
        }
        if (call.method == 'Clipboard.hasStrings') {
          return {'value': clipboard != null};
        }
        return null;
      },
    );
    final note = _node('n', BlockType.note, 'Plan', 0);
    note.children!.addAll(blocks ?? _plain());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: note),
      ),
    );
    await settle(tester);
    return note;
  }

  test('a slice of styled text keeps its styles whole', () {
    expect(InlineStyles.slice('a **bold words** b', 9, 18), '**words** b');
    expect(InlineStyles.slice('a **bold words** b', 0, 8), 'a **bold**');
    expect(InlineStyles.slice('a **bold words** b', 9, 11), '**wo**');
    expect(InlineStyles.slice('a **bold** b', 3, 12), '**bold** b');
    expect(InlineStyles.slice('a **bold** b', 0, 4), 'a ');
    expect(InlineStyles.slice('a **bold** b', 9, 12), ' b');
    expect(InlineStyles.slice('no style', 3, 8), 'style');
  });

  testWidgets('dragging the mouse selects over blocks, both ways', (
    tester,
  ) async {
    await open(tester);
    await _drag(tester, 'a', 6, 'c', 5);
    expect(_selected(tester), ['a:one', 'b:beta two', 'c:gamma']);

    await _drag(tester, 'c', 5, 'a', 6);
    expect(_selected(tester), ['a:one', 'b:beta two', 'c:gamma']);

    // Inside one block the field's own selection is left alone.
    await _drag(tester, 'b', 0, 'b', 4);
    expect(_selected(tester), isEmpty);
    expect(_block(tester, 'b').selection.textInside('beta two'), 'beta');

    // A click ends it.
    await _drag(tester, 'a', 6, 'c', 5);
    await tester.tapAt(_at(tester, 'd', 2), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_selected(tester), isEmpty);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('Shift+click extends to another block', (tester) async {
    await open(tester);
    await tester.tapAt(_at(tester, 'a', 6), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    _block(tester, 'a').selection = const TextSelection.collapsed(offset: 6);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(_at(tester, 'c', 5), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_selected(tester), ['a:one', 'b:beta two', 'c:gamma']);
    await tester.tapAt(_at(tester, 'b', 4), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(_selected(tester), ['a:one', 'b:beta']);
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('Shift with the arrows goes into the next block and back', (
    tester,
  ) async {
    await open(tester);
    await tester.tapAt(_at(tester, 'a', 8), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    _block(tester, 'a').selection = const TextSelection.collapsed(offset: 9);
    await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(_selected(tester), ['a:', 'b:']);
    await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(_selected(tester), ['a:', 'b:b']);
    await _key(
      tester,
      LogicalKeyboardKey.arrowRight,
      shift: true,
      control: true,
    );
    expect(_selected(tester), ['a:', 'b:beta']);
    await _key(tester, LogicalKeyboardKey.arrowDown, shift: true);
    expect(_selected(tester).length, 3);
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
    expect(_selected(tester), isEmpty, reason: 'back in its own block');
    expect(_block(tester, 'a').selection.baseOffset, 9);

    // An arrow alone leaves the caret at an end.
    await _key(tester, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_selected(tester), isEmpty);
    expect(_block(tester, 'b').focusNode.hasFocus, isTrue);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('copies the selection as Markdown, its ends cut', (tester) async {
    final note = await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      _node('a', BlockType.paragraph, 'some **bold words**', 1),
      _node('b', BlockType.heading2, 'Part', 2),
      _node('c', BlockType.listItem, 'item', 3),
      _node('d', BlockType.listItem, 'last item', 4),
    ]);
    final before = _tree(note);
    await _drag(tester, 'a', 12, 'd', 4);
    await _key(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard, '**words**\n\n## Part\n\n- item\n- last');
    expect(_tree(note), before);
    expect(_selected(tester), isNotEmpty, reason: 'still selected');
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('Backspace joins the two ends, in one step to undo', (
    tester,
  ) async {
    final note = await open(tester);
    final before = _tree(note);
    await _drag(tester, 'a', 6, 'c', 6);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_tree(note), ['Plan@0', 'alpha three@0', 'delta four@0']);
    expect(_block(tester, 'a').selection.baseOffset, 6);
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_tree(note), before);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('typing and Enter take the place of the selection', (
    tester,
  ) async {
    final note = await open(tester);
    await _drag(tester, 'a', 6, 'c', 6);
    await _key(tester, LogicalKeyboardKey.keyX);
    expect(_tree(note)[1], 'alpha three@0');
    expect(_block(tester, 'a').selection.baseOffset, 6);
    await _key(tester, LogicalKeyboardKey.keyZ, control: true);

    await _drag(tester, 'a', 6, 'c', 6);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_tree(note), ['Plan@0', 'alpha @0', 'three@0', 'delta four@0']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('text that comes without a key replaces it too', (tester) async {
    final note = await open(tester);
    await _drag(tester, 'a', 6, 'c', 6);
    // The field sees its own part replaced, as from an emoji picker.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'alpha 🙂',
        selection: TextSelection.collapsed(offset: 8),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(_tree(note), ['Plan@0', 'alpha 🙂three@0', 'delta four@0']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('cut then paste puts the same blocks back', (tester) async {
    final note = await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      _node('a', BlockType.paragraph, 'alpha one', 1),
      _node('b', BlockType.listItem, 'beta', 2),
      _node('b1', BlockType.listItem, 'under', 0, parent: 'b'),
      _node('c', BlockType.paragraph, 'gamma three', 3),
    ]);
    final before = _tree(note);
    await _drag(tester, 'a', 6, 'c', 6);
    await _key(tester, LogicalKeyboardKey.keyX, control: true);
    expect(_tree(note), ['Plan@0', 'alpha three@0']);
    expect(clipboard, contains('- beta'));

    final a = _block(tester, 'a');
    a.controller.value = TextEditingValue(
      text: 'alpha ${clipboard!}three',
      selection: TextSelection.collapsed(offset: 6 + clipboard!.length),
    );
    await tester.pump();
    await tester.pump();
    // Set by hand the formatters do not see it: through the field.
    await _key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_tree(note), ['Plan@0', 'alpha three@0']);
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: 'alpha ${clipboard!}three',
        selection: TextSelection.collapsed(offset: 6 + clipboard!.length),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(_tree(note), before);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('pasting over a selection', (tester) async {
    final note = await open(tester);
    clipboard = 'X';
    await _drag(tester, 'a', 6, 'c', 6);
    await _key(tester, LogicalKeyboardKey.keyV, control: true);
    expect(_tree(note), ['Plan@0', 'alpha Xthree@0', 'delta four@0']);
    await _key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_tree(note).length, 5, reason: 'one step');
    clipboard = '- one\n- two';
    await _drag(tester, 'b', 0, 'c', 11);
    await _key(tester, LogicalKeyboardKey.keyV, control: true);
    expect(_tree(note), [
      'Plan@0',
      'alpha one@0',
      'one@0',
      'two@0',
      'delta four@0',
    ]);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('what is nested and not selected stays', (tester) async {
    final note = await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      _node('a', BlockType.paragraph, 'alpha one', 1),
      _node('b', BlockType.paragraph, 'beta two', 2),
      _node('b1', BlockType.paragraph, 'child', 0, parent: 'b'),
      _node('c', BlockType.paragraph, 'gamma', 3),
    ]);
    await _drag(tester, 'a', 5, 'b', 4);
    await _key(tester, LogicalKeyboardKey.delete);
    expect(_tree(note), ['Plan@0', 'alpha two@0', 'child@1', 'gamma@0']);

    await _key(tester, LogicalKeyboardKey.keyZ, control: true);
    // From the title, which holds no block.
    await _drag(tester, 't', 4, 'b', 8);
    await _key(tester, LogicalKeyboardKey.delete);
    expect(_tree(note), ['Plan@0', 'child@0', 'gamma@0']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('a whole folded block takes what it hides', (tester) async {
    final note = await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      _node('a', BlockType.paragraph, 'alpha one', 1),
      _node('b', BlockType.paragraph, 'beta', 2),
      _node('b1', BlockType.paragraph, 'hidden', 0, parent: 'b'),
      _node('c', BlockType.paragraph, 'gamma three', 3),
    ]);
    _editor(tester).toggleFold(_block(tester, 'b'));
    await tester.pump();
    await _drag(tester, 'a', 6, 'c', 6);
    expect(_selected(tester), contains('b1:hidden'));
    await _key(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard, contains('hidden'));
    await _key(tester, LogicalKeyboardKey.delete);
    expect(_tree(note), ['Plan@0', 'alpha three@0']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('a query is selected whole', (tester) async {
    final note = await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      _node('a', BlockType.paragraph, 'alpha one', 1),
      _node('q', BlockType.query, 'is:task', 2),
      _node('c', BlockType.paragraph, 'gamma three', 3),
    ]);
    await _drag(tester, 'a', 6, 'c', 6);
    expect(_selected(tester), ['a:one', 'q:is:task', 'c:gamma ']);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_tree(note), ['Plan@0', 'alpha three@0']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('bold goes on each block, then off', (tester) async {
    final note = await open(tester);
    await _drag(tester, 'a', 6, 'c', 5);
    await _key(tester, LogicalKeyboardKey.keyB, control: true);
    expect(_tree(note).sublist(1, 4), [
      'alpha **one**@0',
      '**beta two**@0',
      '**gamma** three@0',
    ]);
    expect(_selected(tester), isNotEmpty);
    await _key(tester, LogicalKeyboardKey.keyB, control: true);
    expect(_tree(note).sublist(1, 4), [
      'alpha one@0',
      'beta two@0',
      'gamma three@0',
    ]);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('Tab nests and Ctrl+Shift+arrows move what is selected', (
    tester,
  ) async {
    final note = await open(tester);
    await _drag(tester, 'b', 0, 'c', 5);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_tree(note), [
      'Plan@0',
      'alpha one@0',
      'beta two@1',
      'gamma three@1',
      'delta four@0',
    ]);
    expect(_selected(tester), ['b:beta two', 'c:gamma']);
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(_tree(note)[2], 'beta two@0');
    expect(_tree(note)[3], 'gamma three@0');
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true, control: true);
    expect(_tree(note), [
      'Plan@0',
      'beta two@0',
      'gamma three@0',
      'alpha one@0',
      'delta four@0',
    ]);
    expect(_selected(tester), ['b:beta two', 'c:gamma']);
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('the note scrolls while the mouse is held at its edge', (
    tester,
  ) async {
    await open(tester, [
      _node('t', BlockType.heading1, 'Plan', 0),
      for (var i = 1; i <= 80; i++)
        _node('p$i', BlockType.paragraph, 'line $i', i.toDouble()),
    ]);
    final start = _at(tester, 'p1', 0);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(start + const Offset(0, 100));
    await tester.pump();
    await mouse.moveTo(Offset(start.dx, 599));
    for (var i = 0; i < 400; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await mouse.up();
    await tester.pump();
    await tester.pump();
    expect(_selected(tester).length, greaterThan(70));
    await _key(tester, LogicalKeyboardKey.keyC, control: true);
    expect(clipboard, startsWith('line 1'));
    expect(clipboard, contains('line 60'));
    await closeApp(tester);
  }, variant: _desktop);

  testWidgets('a finger does not select over blocks', (tester) async {
    await open(tester);
    final touch = await tester.startGesture(_at(tester, 'a', 2));
    await touch.moveTo(_at(tester, 'c', 5));
    await tester.pump();
    await touch.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_selected(tester), isEmpty);
    await closeApp(tester);
  });

  testWidgets('the menu of a right click is about the selection', (
    tester,
  ) async {
    final note = await open(tester);
    await _drag(tester, 'a', 6, 'c', 6);
    await tester.tapAt(
      _at(tester, 'b', 3),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(_selected(tester), isNotEmpty);
    await tester.tap(find.text('Cut'));
    await tester.pump();
    await tester.pump();
    expect(_tree(note), ['Plan@0', 'alpha three@0', 'delta four@0']);
    expect(clipboard, 'one\n\nbeta two\n\ngamma');
    await closeApp(tester);
  }, variant: _desktop);
}
