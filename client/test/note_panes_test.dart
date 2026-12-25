import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Two notes side by side (FR-4.12).
late Database db;

/// A saved note `id` with its title block and one paragraph `id-1`.
Future<BlockNode> _savedNote(String id, String title, String text) async {
  await insertBlock(db, id, 'note', title);
  await insertBlock(db, '$id-t', 'heading1', title, parentId: id, order: 0);
  await insertBlock(db, '$id-1', 'paragraph', text, parentId: id, order: 1);
  final note = blockNode(id, BlockType.note, title, 0);
  note.children!
    ..add(blockNode('$id-t', BlockType.heading1, title, 0))
    ..add(blockNode('$id-1', BlockType.paragraph, text, 1));
  return note;
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<String?> _text(String blockId) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
  return rows.single['content'] as String?;
}

NotePanesState _panes(WidgetTester tester) =>
    tester.state<NotePanesState>(find.byType(NotePanes));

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

  Future<void> wide(WidgetTester tester, [double width = 1300]) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Note A on its own page, then B opened beside it.
  Future<void> openSideBySide(WidgetTester tester) async {
    late BlockNode a;
    await tester.runAsync(() async {
      a = await _savedNote('a', 'Alpha', 'alpha text');
      await _savedNote('b', 'Beta', 'beta text');
      await _savedNote('c', 'Gamma', 'gamma text');
    });
    await tester.pumpWidget(
      _app(Builder(builder: (context) => const Scaffold())),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(NotePanes.single(a));
    await settleUntil(tester, () => OpenEditors.current?.noteId == 'a');
    OpenEditors.current!.openBeside('b');
    await settleUntil(
      tester,
      () => find.byType(NotePanes).evaluate().isNotEmpty,
    );
    // The page transition ends.
    await settle(tester, rounds: 12);
  }

  testWidgets('a note opens beside another, each in a full editor', (
    tester,
  ) async {
    await wide(tester);
    await openSideBySide(tester);

    expect(_panes(tester).noteIds, ['a', 'b']);
    expect(_panes(tester).activeIndex, 1);
    expect(find.byType(Editor), findsNWidgets(2));
    expect(find.byKey(const ValueKey('close-pane')), findsNWidgets(2));
    expect(find.byKey(const ValueKey('pane-divider')), findsOneWidget);
    // Each editor lays itself out for its half of the window.
    final paneWidth = tester.getSize(find.byType(Editor).first).width;
    expect(paneWidth, lessThan(700));

    // The same note is never shown twice: asking again focuses its pane.
    final left =
        tester.state<State<Editor>>(find.byType(Editor).first) as OpenEditor;
    left.openBeside('b');
    await settle(tester);
    expect(_panes(tester).noteIds, ['a', 'b']);
    expect(_panes(tester).activeIndex, 1);

    // Another note replaces the one of the other pane.
    left.openBeside('c');
    await settleUntil(tester, () => _panes(tester).noteIds.last == 'c');
    expect(_panes(tester).noteIds, ['a', 'c']);

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 4);
  });

  testWidgets('closing a pane saves it and leaves the other note alone', (
    tester,
  ) async {
    await wide(tester);
    await openSideBySide(tester);

    // Type in the pane of B, then close it at once (no autosave yet).
    await tester.tap(find.text('beta text'));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'beta edited',
        selection: TextSelection.collapsed(offset: 11),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('close-pane')).last);
    await settleUntil(tester, () => find.byType(NotePanes).evaluate().isEmpty);

    expect(find.byType(NotePanes), findsNothing);
    expect(find.byType(Editor), findsOneWidget);
    expect(OpenEditors.current?.noteId, 'a');
    await tester.runAsync(() async {
      expect(await _text('b-1'), 'beta edited');
    });

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 4);
  });

  testWidgets('a refactoring first saves the other open editors', (
    tester,
  ) async {
    await wide(tester);
    await openSideBySide(tester);
    await tester.tap(find.text('beta text'));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'beta typed',
        selection: TextSelection.collapsed(offset: 10),
      ),
    );
    await tester.pump();
    final left = tester.state<State<Editor>>(find.byType(Editor).first);
    await tester.runAsync(() => OpenEditors.saveOthers(left as OpenEditor));
    await tester.runAsync(() async {
      expect(await _text('b-1'), 'beta typed');
    });
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 4);
  });

  testWidgets('a narrower window keeps the note in use, the other one back', (
    tester,
  ) async {
    await wide(tester);
    await openSideBySide(tester);
    expect(_panes(tester).activeIndex, 1);

    tester.view.physicalSize = const Size(900, 800);
    await settleUntil(tester, () => find.byType(NotePanes).evaluate().isEmpty);
    await settle(tester);
    expect(find.byType(NotePanes), findsNothing);
    expect(OpenEditors.current?.noteId, 'b');

    // Back: the other note.
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.maybePop();
    await settleUntil(tester, () => OpenEditors.current?.noteId == 'a');
    expect(OpenEditors.current?.noteId, 'a');

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 4);
  });

  testWidgets('on a narrow window, beside opens the note on its own', (
    tester,
  ) async {
    await wide(tester, 900);
    late BlockNode a;
    await tester.runAsync(() async {
      a = await _savedNote('a', 'Alpha', 'alpha text');
      await _savedNote('b', 'Beta', 'beta text');
    });
    await tester.pumpWidget(_app(const Scaffold()));
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(NotePanes.single(a));
    await settleUntil(tester, () => OpenEditors.current?.noteId == 'a');
    OpenEditors.current!.openBeside('b');
    await settleUntil(tester, () => OpenEditors.current?.noteId == 'b');
    expect(find.byType(NotePanes), findsNothing);
    expect(OpenEditors.current?.noteId, 'b');
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 4);
  });

  testWidgets('Shift+Enter in the note switcher asks for beside', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _savedNote('a', 'Alpha', 'alpha text');
    });
    SwitcherPick? picked;
    var done = false;
    await tester.pumpWidget(
      _app(
        Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    picked = await NoteSwitcher.pick(context);
                    done = true;
                  },
                  child: const Text('go'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settleUntil(tester, () => find.text('Alpha').evaluate().isNotEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settleUntil(tester, () => done);
    expect(picked?.id, 'a');
    expect(picked?.beside, isTrue);
  });
}
