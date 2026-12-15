import 'dart:convert';

import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _row(
  String id,
  String type,
  String? content, {
  String? parentId,
  double order = 1,
  int updatedAt = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': updatedAt,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': updatedAt,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content ?? '', id],
  );
}

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: null,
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

/// A saved note `id` with a title block and the paragraphs `id-1`, `id-2`...
Future<BlockNode> _savedNote(String id, String title, List<String> text) async {
  await _row(id, 'note', title);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0);
  final note = _node(id, BlockType.note, title, 0);
  note.children!.add(_node('$id-t', BlockType.heading1, title, 0));
  for (var i = 0; i < text.length; i++) {
    final child = '$id-${i + 1}';
    await _row(child, 'paragraph', text[i], parentId: id, order: i + 1.0);
    note.children!.add(_node(child, BlockType.paragraph, text[i], i + 1.0));
  }
  return note;
}

Future<void> _settle(WidgetTester tester, {int rounds = 20}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _settleUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 200,
}) async {
  for (var i = 0; i < maxRounds && !done(); i++) {
    await _settle(tester, rounds: 1);
  }
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

Future<List<String>> _texts(String noteId) async {
  final rows = await db.rawQuery(
    '''SELECT bc.content AS content FROM block b
       JOIN block_content bc ON bc.block_id = b.id
       WHERE b.parent_id = ? ORDER BY b."order"''',
    [noteId],
  );
  return [for (final r in rows) r['content'] as String? ?? ''];
}

/// Types into the focused field. `enterText` waits for the app to be idle,
/// and the search it starts runs real database I/O outside the test clock.
Future<void> _type(WidgetTester tester, String text) async =>
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );

final linux = TargetPlatformVariant.only(TargetPlatform.linux);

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

  group('note switcher search (FR-3.19)', () {
    test('exact, then start, then word start, then inside', () async {
      await _row('comparison', 'note', 'Comparison', updatedAt: 1);
      await _row('trip', 'note', 'Trip to Paris', updatedAt: 2);
      await _row('paris-trip', 'note', 'Paris trip', updatedAt: 3);
      await _row('paris', 'note', 'Paris', updatedAt: 4);
      await _row('folder', 'folder', 'Travel');
      await _row('rome', 'note', 'Rome', parentId: 'folder', updatedAt: 5);

      final found = await NoteSwitcherSearch.find(db, 'PARIS');
      expect(
        [for (final n in found) n.id],
        ['paris', 'paris-trip', 'trip', 'comparison'],
      );

      // Nothing typed: the notes changed last, with their folder.
      final recent = await NoteSwitcherSearch.find(db, '');
      expect(recent.first.id, 'rome');
      expect(recent.first.folder, 'Travel');
      expect(recent.map((n) => n.id), isNot(contains('folder')));
    });

    test('an alias finds its note, and says so', () async {
      await _row('lutetia', 'note', 'Lutetia');
      await _row('other', 'note', 'Old maps of Paris');
      await BlockPropertyDatabase.setValue(
        db,
        'lutetia',
        BlockPropertyDatabase.keyAliases,
        jsonEncode(['Paris']),
      );
      final found = await NoteSwitcherSearch.find(db, 'paris');
      expect(found.first.id, 'lutetia');
      expect(found.first.alias, 'Paris');
      expect(found.first.title, 'Lutetia');
      expect(found[1].id, 'other');
    });
  });

  testWidgets('the switcher: type, arrows, Enter gives the note', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _row('a', 'note', 'Alpha notes');
      await _row('b', 'note', 'Alphabet');
      await _row('c', 'note', 'Gamma');
    });
    String? picked = 'none';
    await tester.pumpWidget(
      _app(
        Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () async => picked = (await NoteSwitcher.pick(context))?.id,
                child: const Text('open'),
              ),
        ),
      ),
    );
    // Once the dialog is up, each round of real time is slow in tests: wait
    // for what is expected rather than a number of rounds.
    Future<void> until(Finder f) =>
        _settleUntil(tester, () => f.evaluate().isNotEmpty, maxRounds: 30);

    await tester.tap(find.text('open'));
    await until(find.text('Changed last'));
    expect(find.text('Changed last'), findsOneWidget);

    await _type(tester, 'alph');
    await _settleUntil(
      tester,
      () => find.text('Gamma').evaluate().isEmpty,
      maxRounds: 30,
    );
    expect(find.text('Gamma'), findsNothing);
    expect(find.byKey(const ValueKey('switcher-a')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settleUntil(tester, () => picked != 'none', maxRounds: 30);
    // "Alphabet" is shorter: first; the arrow chose the second.
    expect(picked, 'a');

    // Let the dialog's closing animation end before opening it again.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('open'));
    await until(find.text('Changed last'));
    // The keyboard connects to the new field on a tap.
    await tester.tap(find.byKey(const ValueKey('switcher-field')));
    await tester.pump();
    await _type(tester, 'zzz');
    await until(find.text('No note has that name.'));
    expect(find.text('No note has that name.'), findsOneWidget);
  });

  testWidgets('a shortcut fires with Ctrl, and only when it may', (
    tester,
  ) async {
    var fired = 0;
    var allowed = true;
    final shortcut = QuickNoteShortcut(
      () => fired++,
      key: LogicalKeyboardKey.keyK,
      when: () => allowed,
    )..attach();
    addTearDown(shortcut.detach);
    await tester.pumpWidget(_app(const SizedBox()));

    Future<void> press() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await press();
    expect(fired, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    expect(fired, 1);
    allowed = false;
    await press();
    expect(fired, 1);
  });

  testWidgets('the list of shortcuts names them', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () => ShortcutsHelp.show(context),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(find.text('Go to a note by its name'), findsOneWidget);
    expect(find.text('Move the block up or down'), findsOneWidget);
  });

  testWidgets('on a phone each shortcut keeps a readable description (#212)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () => ShortcutsHelp.show(context),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final description = tester.getRect(find.text('Go to a note by its name'));
    expect(description.width, greaterThan(150));
    // The keys stand above their description, not beside it.
    final keys = tester.getRect(find.text('Ctrl + K'));
    expect(keys.bottom, lessThanOrEqualTo(description.top));
  });

  testWidgets('Ctrl+Shift+arrows move the block; the title stays; undo', (
    tester,
  ) async {
    late BlockNode node;
    await tester.runAsync(() async {
      node = await _savedNote('a', 'Alpha', ['one', 'two', 'three']);
    });
    await tester.pumpWidget(_app(Editor(node: node)));
    await _settle(tester);

    Future<void> move(LogicalKeyboardKey arrow, {bool alt = false}) async {
      final modifier =
          alt ? LogicalKeyboardKey.altLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(arrow);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await _settle(tester, rounds: 3);
    }

    List<String> shown() => [
      for (final f in tester.widgetList<TextField>(find.byType(TextField)))
        if (f.controller != null) f.controller!.text,
    ];

    await tester.tap(find.text('two'));
    await tester.pump();
    await move(LogicalKeyboardKey.arrowDown);
    expect(shown(), ['Alpha', 'one', 'three', 'two']);
    // Already last: nothing.
    await move(LogicalKeyboardKey.arrowDown);
    expect(shown(), ['Alpha', 'one', 'three', 'two']);
    await move(LogicalKeyboardKey.arrowUp, alt: true);
    await move(LogicalKeyboardKey.arrowUp, alt: true);
    expect(shown(), ['Alpha', 'two', 'one', 'three']);
    // Not above the title.
    await move(LogicalKeyboardKey.arrowUp);
    expect(shown(), ['Alpha', 'two', 'one', 'three']);

    // The caret stayed in the block: typing goes on there.
    final two = tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.controller?.text == 'two');
    expect(two.focusNode?.hasFocus, isTrue);

    await tester.tap(find.byKey(const ValueKey('undo')));
    await _settle(tester, rounds: 3);
    expect(shown().sublist(0, 2), ['Alpha', 'one']);
    await _finish(tester);
  });

  group('drag a block to another note (FR-3.4)', () {
    Future<BlockNode> notes(WidgetTester tester) async {
      late BlockNode node;
      await tester.runAsync(() async {
        node = await _savedNote('a', 'Alpha', ['one', 'two', 'three']);
        await _savedNote('b', 'Beta', ['b text']);
        await _savedNote('c', 'Gamma', ['c text']);
        // Alpha links to Beta: Beta comes first, as linked.
        await db.insert('links', {
          'id': 'l1',
          'source_block_id': 'a-1',
          'target_note_id': 'b',
          'created_at': 1,
        });
      });
      return node;
    }

    Future<TestGesture> startDrag(WidgetTester tester, int index) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final handle = find.byIcon(Icons.drag_handle).at(index);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(-20, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(-40, 20));
      await _settleUntil(
        tester,
        () => find.byKey(const ValueKey('drop-target-b')).evaluate().isNotEmpty,
        maxRounds: 40,
      );
      return gesture;
    }

    testWidgets('dropped on a note: moved there, with undo', (tester) async {
      final node = await notes(tester);
      await tester.pumpWidget(_app(Editor(node: node)));
      await _settle(tester);

      final gesture = await startDrag(tester, 2);
      expect(find.byKey(const ValueKey('block-drop-panel')), findsOneWidget);
      // Linked first, then the recent notes, then the picker.
      expect(find.byKey(const ValueKey('drop-target-c')), findsOneWidget);
      expect(find.byKey(const ValueKey('drop-target-other')), findsOneWidget);
      expect(find.byKey(const ValueKey('drop-target-a')), findsNothing);

      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('drop-target-b'))),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await _settleUntil(
        tester,
        () => find.textContaining('Moved').evaluate().isNotEmpty,
      );
      await _settle(tester);

      await tester.runAsync(() async {
        expect(await _texts('a'), ['Alpha', 'one', 'three']);
        expect(await _texts('b'), ['Beta', 'b text', 'two']);
      });
      expect(find.byKey(const ValueKey('block-drop-panel')), findsNothing);

      await tester.tap(find.text('Undo'));
      await _settleUntil(
        tester,
        () => find.textContaining('undone').evaluate().isNotEmpty,
      );
      await tester.runAsync(() async {
        expect(await _texts('a'), ['Alpha', 'one', 'two', 'three']);
        expect(await _texts('b'), ['Beta', 'b text']);
      });
      await _finish(tester);
    }, variant: linux);

    testWidgets('dropped in the note: reordered as before', (tester) async {
      final node = await notes(tester);
      await tester.pumpWidget(_app(Editor(node: node)));
      await _settle(tester);

      final gesture = await startDrag(tester, 3);
      await gesture.moveTo(tester.getCenter(find.text('one')));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await _settle(tester);
      expect(find.byKey(const ValueKey('block-drop-panel')), findsNothing);
      await tester.runAsync(() async {
        // Still in Alpha, in a new place.
        expect((await _texts('a'))..sort(), ['Alpha', 'one', 'three', 'two']);
        expect(await _texts('b'), ['Beta', 'b text']);
      });
      final shown = [
        for (final f in tester.widgetList<TextField>(find.byType(TextField)))
          if (f.controller != null) f.controller!.text,
      ];
      expect(shown.indexOf('three'), lessThan(shown.indexOf('two')));
      await _finish(tester);
    }, variant: linux);
  });
}
