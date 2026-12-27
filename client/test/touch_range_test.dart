import 'package:Cephal/editor/block_range.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/editor/widgets/range_bar.dart';
import 'package:Cephal/editor/widgets/range_handles.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Selecting text over several blocks with a finger (FR-3.34).
late Database db;
String? clipboard;

List<BlockNode> _plain() => [
  blockNode('t', BlockType.heading1, 'Plan', 0, parentId: 'n'),
  blockNode('a', BlockType.paragraph, 'alpha one', 1, parentId: 'n'),
  blockNode('b', BlockType.paragraph, 'beta two', 2, parentId: 'n'),
  blockNode('c', BlockType.paragraph, 'gamma three', 3, parentId: 'n'),
  blockNode('d', BlockType.paragraph, 'delta four', 4, parentId: 'n'),
];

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

List<String> _texts(BlockNode note) => [
  for (final b in note.children!) b.blockContent.content ?? '',
];

/// A finger on the handle at an end of what the field [id] has selected.
Offset _fieldHandle(WidgetTester tester, String id, {required bool start}) {
  final block = _block(tester, id);
  final render = block.renderEditable!;
  final points = render.getEndpointsForSelection(block.selection);
  final p = render.localToGlobal((start ? points.first : points.last).point);
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  if (ios) {
    return start
        ? p - Offset(0, render.preferredLineHeight + 4)
        : p + const Offset(0, 4);
  }
  return p + Offset(start ? -11 : 11, 11);
}

/// A finger on a handle of the selection over several blocks.
Offset _rangeHandle(WidgetTester tester, {required bool start}) {
  final parts = _editor(tester).rangeParts;
  final part = start ? parts.first : parts.last;
  final render = part.block.renderEditable!;
  final caret = render.getLocalRectForCaret(
    TextPosition(offset: start ? part.start : part.end),
  );
  final ios = defaultTargetPlatform == TargetPlatform.iOS;
  if (ios) {
    return render.localToGlobal(
      start
          ? caret.topCenter - const Offset(0, 4)
          : caret.bottomCenter + const Offset(0, 4),
    );
  }
  return render.localToGlobal(caret.bottomCenter) +
      Offset(start ? -11 : 11, 11);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Moves a finger from [from] by [by], little by little.
Future<TestGesture> _slide(
  WidgetTester tester,
  Offset from,
  Offset by, {
  bool up = true,
}) async {
  final finger = await tester.startGesture(from);
  await tester.pump();
  for (var i = 1; i <= 8; i++) {
    await finger.moveTo(from + by * (i / 8));
    await tester.pump(const Duration(milliseconds: 16));
  }
  if (up) {
    await finger.up();
    await _frames(tester);
  }
  return finger;
}

final _phones = TargetPlatformVariant(const {
  TargetPlatform.android,
  TargetPlatform.iOS,
});
final _android = TargetPlatformVariant.only(TargetPlatform.android);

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
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    final note = blockNode('n', BlockType.note, 'Plan', 0);
    note.children = blocks ?? _plain();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: note),
      ),
    );
    await settle(tester);
    // On a phone a note opens at its end (FR-3.31).
    tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(RichTextEditor),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    return note;
  }

  /// A long press on a word, in a field that has not the focus.
  Future<void> selectWord(WidgetTester tester, String id, int offset) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.longPressAt(_at(tester, id, offset));
    await tester.pumpAndSettle();
    expect(_block(tester, id).selection.isCollapsed, isFalse);
  }

  /// The words from `one` in a to `gamma` in c.
  Future<void> selectOver(WidgetTester tester) async {
    await selectWord(tester, 'a', 7);
    await _slide(
      tester,
      _fieldHandle(tester, 'a', start: false),
      _at(tester, 'c', 5) - _at(tester, 'a', 9),
    );
    expect(_selected(tester), ['a:one', 'b:beta two', 'c:gamma']);
  }

  testWidgets('a handle dragged out of its block goes on in the next ones', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(RangeBar), findsNothing);
    await selectOver(tester);
    expect(find.byType(RangeHandles), findsOneWidget);
    expect(find.byType(RangeBar), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-voice')), findsNothing);
    // The menu of the field is not there as well.
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('the start handle goes up', (tester) async {
    await open(tester);
    await selectWord(tester, 'c', 8);
    await _slide(
      tester,
      _fieldHandle(tester, 'c', start: true),
      _at(tester, 'a', 6) - _at(tester, 'c', 6),
    );
    expect(_selected(tester), ['a:one', 'b:beta two', 'c:gamma three']);
    // What is typed takes the place of it, from its first block.
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('its own handles move either end, past each other too', (
    tester,
  ) async {
    await open(tester);
    await selectOver(tester);
    await _slide(
      tester,
      _rangeHandle(tester, start: false),
      _at(tester, 'd', 5) - _at(tester, 'c', 5),
    );
    expect(_selected(tester), [
      'a:one',
      'b:beta two',
      'c:gamma three',
      'd:delta',
    ]);
    await _slide(
      tester,
      _rangeHandle(tester, start: true),
      _at(tester, 'b', 5) - _at(tester, 'a', 6),
    );
    expect(_selected(tester), ['b:two', 'c:gamma three', 'd:delta']);
    await _slide(
      tester,
      _rangeHandle(tester, start: false),
      _at(tester, 'a', 6) - _at(tester, 'd', 5),
    );
    expect(_selected(tester), ['a:one', 'b:beta ']);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('a handle brought back in one block gives it to the field', (
    tester,
  ) async {
    await open(tester);
    await selectOver(tester);
    await _slide(
      tester,
      _rangeHandle(tester, start: false),
      _at(tester, 'a', 8) - _at(tester, 'c', 5),
    );
    expect(_selected(tester), isEmpty);
    final a = _block(tester, 'a');
    expect(a.selection.textInside(a.text), 'on');
    expect(find.byType(RangeBar), findsNothing);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    // Its handle goes over the blocks again.
    await _slide(
      tester,
      _fieldHandle(tester, 'a', start: false),
      _at(tester, 'b', 4) - _at(tester, 'a', 8),
    );
    expect(_selected(tester), ['a:one', 'b:beta']);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('a long press then a slide selects from the word, both ways', (
    tester,
  ) async {
    await open(tester);
    Future<void> hold(String from, int a, String to, int b) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      final start = _at(tester, from, a), end = _at(tester, to, b);
      final finger = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 1; i <= 6; i++) {
        await finger.moveTo(Offset.lerp(start, end, i / 6)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await _frames(tester);
    }

    await hold('b', 2, 'c', 5);
    expect(_selected(tester), ['b:beta two', 'c:gamma']);
    expect(find.byType(RangeBar), findsOneWidget);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    await tester.tapAt(_at(tester, 'd', 3));
    await _frames(tester);
    await hold('b', 2, 'a', 6);
    expect(_selected(tester), ['a:one', 'b:beta']);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('a tap ends it, scrolling does not', (tester) async {
    await open(tester, [
      ..._plain(),
      for (var i = 0; i < 40; i++)
        blockNode(
          'l$i',
          BlockType.paragraph,
          'line $i',
          5.0 + i,
          parentId: 'n',
        ),
    ]);
    await selectOver(tester);
    await tester.dragFrom(_at(tester, 'l8', 3), const Offset(0, -80));
    await _frames(tester);
    expect(_selected(tester), hasLength(3));
    expect(find.byType(RangeBar), findsOneWidget);
    await tester.tapAt(_at(tester, 'l9', 3));
    await _frames(tester);
    expect(_selected(tester), isEmpty);
    expect(find.byType(RangeBar), findsNothing);
    expect(find.byKey(const ValueKey('editor-voice')), findsOneWidget);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('a finger that scrolls selects nothing', (tester) async {
    await open(tester, [
      ..._plain(),
      for (var i = 0; i < 40; i++)
        blockNode(
          'l$i',
          BlockType.paragraph,
          'line $i',
          5.0 + i,
          parentId: 'n',
        ),
    ]);
    await tester.dragFrom(_at(tester, 'l8', 3), const Offset(0, -120));
    await _frames(tester);
    expect(_selected(tester), isEmpty);
    // Nor next to a word selected in its block.
    await selectWord(tester, 'l8', 1);
    await tester.dragFrom(_at(tester, 'l12', 3), const Offset(0, -60));
    await _frames(tester);
    expect(_selected(tester), isEmpty);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('the note scrolls while a handle is held at its edge', (
    tester,
  ) async {
    await open(tester, [
      ..._plain(),
      for (var i = 0; i < 60; i++)
        blockNode(
          'l$i',
          BlockType.paragraph,
          'line $i',
          5.0 + i,
          parentId: 'n',
        ),
    ]);
    await selectWord(tester, 'a', 7);
    final from = _fieldHandle(tester, 'a', start: false);
    final bottom = tester.getRect(find.byType(RichTextEditor)).bottom;
    final finger = await _slide(
      tester,
      from,
      Offset(-60, bottom + 20 - from.dy),
      up: false,
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await _frames(tester);
    final parts = _selected(tester);
    expect(parts.first, 'a:one');
    expect(parts.length, greaterThan(30));
    // The end just let go is in sight, with its handle.
    final last = _editor(tester).rangeParts.last.block;
    final row = last.row!;
    expect(
      row.localToGlobal(Offset(0, row.size.height)).dy,
      lessThan(tester.getRect(find.byType(RichTextEditor)).bottom),
    );
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('sliding a handle to the right does not close the note', (
    tester,
  ) async {
    await open(tester);
    await selectOver(tester);
    await _slide(
      tester,
      _rangeHandle(tester, start: true),
      const Offset(150, 2),
    );
    expect(find.byType(RichTextEditor), findsOneWidget);
    expect(_selected(tester), ['a:', 'b:beta two', 'c:gamma']);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('the bar cuts, copies, pastes and deletes', (tester) async {
    final note = await open(tester);
    await selectOver(tester);
    await tester.tap(find.text('Copy'));
    await _frames(tester);
    expect(clipboard, 'one\n\nbeta two\n\ngamma');
    expect(_selected(tester), isEmpty);
    expect(find.byType(RangeBar), findsNothing);
    expect(_texts(note), hasLength(5));

    await selectOver(tester);
    await tester.tap(find.text('Cut'));
    await _frames(tester);
    expect(_texts(note), ['Plan', 'alpha  three', 'delta four']);
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);

    await selectWord(tester, 'a', 2);
    await _slide(
      tester,
      _fieldHandle(tester, 'a', start: false),
      _at(tester, 'd', 5) - _at(tester, 'a', 5),
    );
    expect(_selected(tester), ['a:alpha  three', 'd:delta']);
    await tester.tap(find.text('Paste'));
    await _frames(tester);
    expect(_texts(note), ['Plan', 'one', 'beta two', 'gamma four']);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('Delete joins the two ends', (tester) async {
    final note = await open(tester);
    await selectOver(tester);
    await tester.tap(find.text('Delete'));
    await _frames(tester);
    expect(_texts(note), ['Plan', 'alpha  three', 'delta four']);
    expect(find.byType(RangeBar), findsNothing);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('the styles go on each block, and the selection stays', (
    tester,
  ) async {
    final note = await open(tester);
    await selectOver(tester);
    await tester.tap(find.text('Style'));
    await tester.pump();
    await tester.tap(find.text('Bold'));
    await _frames(tester);
    expect(_texts(note).sublist(1, 4), [
      'alpha **one**',
      '**beta two**',
      '**gamma** three',
    ]);
    expect(_selected(tester), hasLength(3));
    await tester.tap(find.text('Bold'));
    await _frames(tester);
    expect(_texts(note)[2], 'beta two');
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('the first letter typed on Android is kept', (tester) async {
    final note = await open(tester);
    await selectOver(tester);
    // The keyboard replaces the part of the field, the word being composed.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'alpha x',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 6, end: 7),
      ),
    );
    await _frames(tester);
    expect(_texts(note), ['Plan', 'alpha x three', 'delta four']);
    expect(_block(tester, 'a').selection.baseOffset, 7);
    await closeApp(tester);
  }, variant: _android);

  testWidgets('the keyboard, once hidden, stays hidden', (tester) async {
    final note = await open(tester);
    await selectOver(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await _frames(tester);
    expect(_selected(tester), hasLength(3));
    await tester.dragFrom(_at(tester, 'd', 3), const Offset(0, 60));
    await _frames(tester);
    await _slide(
      tester,
      _rangeHandle(tester, start: false),
      _at(tester, 'd', 5) - _at(tester, 'c', 5),
    );
    expect(_selected(tester), hasLength(4));
    expect(
      _editor(tester).editorBlocks.any((b) => b.focusNode.hasFocus),
      isFalse,
    );
    // Its actions still work, and the caret comes back where they leave it.
    await tester.tap(find.text('Delete'));
    await _frames(tester);
    expect(_texts(note), ['Plan', 'alpha  four']);
    expect(_block(tester, 'a').focusNode.hasFocus, isTrue);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('a tap that ends it follows no link', (tester) async {
    await open(tester, [
      ..._plain(),
      blockNode('e', BlockType.paragraph, 'see [[Other]]', 5, parentId: 'n'),
    ]);
    await selectOver(tester);
    await tester.tapAt(_at(tester, 'e', 8));
    await _frames(tester);
    expect(_selected(tester), isEmpty);
    expect(find.byType(Editor), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await closeApp(tester);
  }, variant: _phones);

  testWidgets('every action shows on a small phone, in French, big text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 600),
            textScaler: TextScaler.linear(1.8),
          ),
          child: Scaffold(bottomNavigationBar: RangeBar(editor: () => null)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Couper', 'Copier', 'Coller', 'Supprimer', 'Style']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('Style'));
    await tester.pump();
    for (final label in ['Gras', 'Italique', 'Barré', 'Surligné', 'Code']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
