import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/widgets/link_search_overlay.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _row(
  String id,
  String type,
  String? content, {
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

/// A saved note `id` titled `Alpha` with the paragraphs `id-1`, `id-2`...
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
  // Real database I/O: let it finish, then paint.
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Settles until [done] holds, for at most [maxRounds]. The database work
/// behind a tap is a chain of real I/O whose length grows with the features
/// saved alongside a note, so a fixed number of rounds is not enough.
Future<void> _settleUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 200,
}) async {
  for (var i = 0; i < maxRounds && !done(); i++) {
    await _settle(tester, rounds: 1);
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

Future<void> _chooseFromMenu(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const ValueKey('refactor-menu')));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text(label));
  await _settle(tester);
}

/// Takes the page down (which stops its autosave timer) and lets database
/// work still in flight finish, so closing the database cannot wait on it.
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

  testWidgets('a block is turned into a note, then the change is undone', (
    tester,
  ) async {
    late BlockNode node;
    await tester.runAsync(() async {
      node = await _savedNote('a', 'Alpha', ['first', 'second idea', 'third']);
    });
    await _open(tester, node);

    // The caret is in the second paragraph.
    await tester.tap(find.text('second idea'));
    await tester.pump();

    await _chooseFromMenu(tester, 'Turn block into a note…');
    expect(find.text('Turn into a note'), findsOneWidget);
    // The suggestion is the block's own text.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextField, 'second idea'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Create'));
    await _settleUntil(
      tester,
      () => find.textContaining('Created the note').evaluate().isNotEmpty,
    );
    await _settle(tester);

    // The editor now shows the link in place of the block.
    expect(find.text('second idea'), findsNothing);
    expect(find.textContaining('Created the note'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await _texts('a'), ['Alpha', 'first', '[[second idea]]', 'third']);
    });

    await tester.tap(find.text('Undo'));
    await _settleUntil(
      tester,
      () => find.text('second idea').evaluate().isNotEmpty,
    );
    await tester.runAsync(() async {
      expect(await _texts('a'), ['Alpha', 'first', 'second idea', 'third']);
    });
    expect(find.text('second idea'), findsOneWidget);
  });

  testWidgets('the title block cannot be moved', (tester) async {
    late BlockNode node;
    await tester.runAsync(() async {
      node = await _savedNote('a', 'Alpha', ['first']);
    });
    await _open(tester, node);

    await tester.tap(find.text('Alpha').first);
    await tester.pump();
    await _chooseFromMenu(tester, 'Split note here…');

    expect(
      find.text(
        'The first block is the title of the note: it cannot be moved.',
      ),
      findsOneWidget,
    );
    expect(find.text('Split the note'), findsNothing);
  });

  testWidgets('a block moves to another note picked by search', (tester) async {
    late BlockNode node;
    await tester.runAsync(() async {
      node = await _savedNote('a', 'Alpha', ['first', 'second']);
      await _savedNote('b', 'Beta', ['b-one']);
    });
    await _open(tester, node);

    await tester.tap(find.text('first'));
    await tester.pump();
    await _chooseFromMenu(tester, 'Move block to…');
    expect(find.text('Move to which note?'), findsOneWidget);
    // The note being edited is not offered.
    expect(find.byKey(const ValueKey('pick-a')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pick-b')));
    await _settleUntil(
      tester,
      () => find.textContaining('Moved 1 block').evaluate().isNotEmpty,
    );
    await _settle(tester);

    expect(find.text('first'), findsNothing);
    expect(find.textContaining('Moved 1 block to “Beta”'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await _texts('a'), ['Alpha', 'second']);
      expect(await _texts('b'), ['Beta', 'b-one', 'first']);
    });
  });

  testWidgets(
    'an editor under another one closes when its note is merged away',
    (tester) async {
      late BlockNode a;
      late BlockNode b;
      await tester.runAsync(() async {
        a = await _savedNote('a', 'Alpha', ['one']);
        b = await _savedNote('b', 'Beta', ['two']);
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Editor(node: a),
        ),
      );
      await _settle(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute(builder: (_) => Editor(node: b)));
      await _settle(tester);
      expect(find.text('two'), findsOneWidget);

      // Alpha is merged away from somewhere else while Beta is on top.
      RefactoringEvents.emit(const NotesRefactored(deleted: {'a'}));
      await _settle(tester);

      navigator.pop();
      await _settle(tester);
      expect(find.text('one'), findsNothing);
    },
  );

  group('menus of a block', () {
    testWidgets('a right click offers to turn the block into a note', (
      tester,
    ) async {
      late BlockNode node;
      await tester.runAsync(() async {
        node = await _savedNote('a', 'Alpha', ['first', 'second idea']);
      });
      await _open(tester, node);

      await tester.tap(
        find.text('second idea'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester);

      // The usual entries are still there, ours come after them.
      expect(find.text('Select all'), findsOneWidget);
      expect(find.text('Turn block into a note…'), findsOneWidget);
      expect(find.text('Move block to…'), findsOneWidget);
      expect(find.text('Split note here…'), findsOneWidget);

      await tester.tap(find.text('Turn block into a note…'));
      await _settle(tester);
      expect(find.text('Turn into a note'), findsOneWidget);
    }, variant: linux);

    testWidgets('the title has no reorganising entries', (tester) async {
      late BlockNode node;
      await tester.runAsync(() async {
        node = await _savedNote('a', 'Alpha', ['first']);
      });
      await _open(tester, node);

      await tester.tap(
        find.text('Alpha').first,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester);

      expect(find.text('Select all'), findsOneWidget);
      expect(find.text('Turn block into a note…'), findsNothing);
    }, variant: linux);
  });

  group('autocomplete menus', () {
    Future<void> type(WidgetTester tester, String text, int cursor) async {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: cursor),
        ),
      );
      await _settle(tester, rounds: 8);
    }

    late BlockNode node;

    Future<void> openNote(WidgetTester tester) async {
      await tester.runAsync(() async {
        node = await _savedNote('a', 'Alpha', ['first', 'second']);
        await _savedNote('b', 'Beta', []);
      });
      await _open(tester, node);
      await tester.tap(find.text('first'));
      await _settle(tester, rounds: 8);
    }

    testWidgets('the link menu goes away when you click elsewhere', (
      tester,
    ) async {
      await openNote(tester);
      await type(tester, 'first [[', 8);
      expect(find.byType(LinkSearchOverlay), findsOneWidget);

      await tester.tap(find.text('second'));
      await _settle(tester, rounds: 8);

      expect(find.byType(LinkSearchOverlay), findsNothing);
    }, variant: linux);

    testWidgets('clicking a suggestion inserts the link', (tester) async {
      await openNote(tester);
      await type(tester, 'first [[', 8);

      await tester.tap(find.text('Beta'));
      await _settle(tester, rounds: 8);

      expect(find.byType(LinkSearchOverlay), findsNothing);
      expect(find.textContaining('first [[Beta]]'), findsOneWidget);
      await _finish(tester);
    }, variant: linux);

    testWidgets('a link edited in the middle is replaced whole', (
      tester,
    ) async {
      await openNote(tester);
      // The cursor is after "[[Be" in a link that already reads [[Beta]].
      await type(tester, 'see [[Beta]] now', 8);

      await tester.tap(find.text('Beta'));
      await _settle(tester, rounds: 8);

      expect(find.textContaining('see [[Beta]] now'), findsOneWidget);
      await _finish(tester);
    }, variant: linux);
  });
}
