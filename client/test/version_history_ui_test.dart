import 'package:Cephal/components/version_history_page.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_versions.dart';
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

Future<void> _note(String id, String title, List<String> text) async {
  await _row(id, 'note', title);
  await _row('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < text.length; i++) {
    await _row(
      '$id-${i + 1}',
      'paragraph',
      text[i],
      parentId: id,
      order: i + 1,
    );
  }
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

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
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

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// A home with a button that opens [page], so that pages can be left.
Widget _appWith(Widget Function() page) => _app(
  Builder(
    builder:
        (context) => Scaffold(
          body: TextButton(
            onPressed:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => page()),
                ),
            child: const Text('open'),
          ),
        ),
  ),
);

Future<String?> _text(String id) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  return rows.isEmpty ? null : rows.single['content'] as String?;
}

Future<void> _setText(String id, String text) => db.update(
  'block_content',
  {'content': text},
  where: 'block_id = ?',
  whereArgs: [id],
);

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

  group('the history page', () {
    testWidgets('says so when there is no earlier version', (tester) async {
      await tester.runAsync(() => _note('n', 'Plan', ['one']));
      await tester.pumpWidget(_app(const VersionHistoryPage(noteId: 'n')));
      await _settle(tester);

      expect(find.text('No earlier version yet'), findsOneWidget);
    });

    testWidgets('lists the versions, newest first', (tester) async {
      await tester.runAsync(() async {
        await _note('n', 'Plan', ['one']);
        await NoteVersions.instance.snapshotIfDue(
          db,
          'n',
          force: true,
          now: DateTime(2026, 11, 20, 9),
        );
        await _setText('n-1', 'two');
        await NoteVersions.instance.snapshotIfDue(
          db,
          'n',
          force: true,
          now: DateTime(2026, 11, 21, 9),
        );
      });
      await tester.pumpWidget(_app(const VersionHistoryPage(noteId: 'n')));
      await _settle(tester);

      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect(tiles, hasLength(2));
      expect((tiles.first.title as Text).data, contains('21'));
      expect((tiles.last.title as Text).data, contains('20'));
      expect(find.textContaining('Plan · 2 blocks'), findsNWidgets(2));
    });
  });

  group('the comparison page', () {
    Future<NoteVersion> changedNote(WidgetTester tester) async {
      late NoteVersion v;
      await tester.runAsync(() async {
        await _note('n', 'Plan', ['one', 'two', 'three']);
        await NoteVersions.instance.snapshotIfDue(
          db,
          'n',
          force: true,
          now: DateTime(2026, 11, 20, 9),
        );
        v = (await NoteVersions.instance.list('n')).single;
        await _setText('n-1', 'ONE');
        await db.delete('block', where: 'id = ?', whereArgs: ['n-2']);
        await _row('n-9', 'paragraph', 'brand new', parentId: 'n', order: 9);
      });
      return v;
    }

    testWidgets('shows what changed, comes back and goes, hiding the rest', (
      tester,
    ) async {
      final v = await changedNote(tester);
      await tester.pumpWidget(_app(VersionDiffPage(version: v)));
      await _settle(tester);

      expect(find.byKey(const ValueKey('diff-changed-n-1')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('diff-onlyInVersion-n-2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('diff-onlyNow-n-9')), findsOneWidget);
      expect(find.text('Comes back'), findsOneWidget);
      // Then and now of the changed block.
      expect(find.textContaining('one'), findsWidgets);
      expect(find.textContaining('ONE'), findsOneWidget);
      // The unchanged ones (the title and "three") are hidden, and counted.
      expect(find.byKey(const ValueKey('diff-same-n-3')), findsNothing);
      expect(find.text('2 unchanged blocks hidden'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('history-show-same')));
      await _settle(tester, rounds: 3);
      expect(find.byKey(const ValueKey('diff-same-n-3')), findsOneWidget);
    });

    testWidgets('a version equal to the note has nothing to restore', (
      tester,
    ) async {
      late NoteVersion v;
      await tester.runAsync(() async {
        await _note('n', 'Plan', ['one']);
        await NoteVersions.instance.snapshotIfDue(db, 'n', force: true);
        v = (await NoteVersions.instance.list('n')).single;
      });
      await tester.pumpWidget(_app(VersionDiffPage(version: v)));
      await _settle(tester);

      expect(find.byKey(const ValueKey('history-no-change')), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('history-restore')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('restoring asks first, then puts the note back and leaves', (
      tester,
    ) async {
      await changedNote(tester);
      // Home, then the history, then the comparison: as in the app.
      await tester.pumpWidget(
        _appWith(() => const VersionHistoryPage(noteId: 'n')),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      await tester.tap(find.byType(ListTile));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('history-restore')));
      await _settle(tester, rounds: 4);
      expect(find.text('Restore this version?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester, rounds: 4);
      await tester.runAsync(() async => expect(await _text('n-1'), 'ONE'));

      await tester.tap(find.byKey(const ValueKey('history-restore')));
      await _settle(tester, rounds: 4);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Restore this version').last,
      );
      await _settle(tester, rounds: 20);

      await tester.runAsync(() async {
        expect(await _text('n-1'), 'one');
        expect(await _text('n-2'), 'two');
        expect(await _text('n-9'), isNull);
        // The way back is in the history.
        final list = await NoteVersions.instance.list('n');
        expect(
          list.map((x) => x.reason),
          contains(NoteVersions.reasonBeforeRestore),
        );
      });
      await _settle(tester, rounds: 20);
      // Both pages are left: back on the home page.
      expect(find.byType(VersionDiffPage), findsNothing);
      expect(find.byType(VersionHistoryPage), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });

  testWidgets('editing a note keeps its earlier text, and it can be restored', (
    tester,
  ) async {
    late BlockNode node;
    await tester.runAsync(() async {
      await _note('n', 'Plan', ['first text']);
      node = _node('n', BlockType.note, 'Plan', 0);
      node.children!
        ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
        ..add(_node('n-1', BlockType.paragraph, 'first text', 1));
    });
    await tester.pumpWidget(_app(Editor(node: node)));
    await _settle(tester);

    // Type over the paragraph, and let the autosave (after 2 s) run.
    await tester.enterText(find.byType(TextField).at(1), 'second text');
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester, rounds: 20);

    await tester.runAsync(() async {
      expect(await _text('n-1'), 'second text');
      final list = await NoteVersions.instance.list('n');
      expect(list, hasLength(1));
      final blocks = await NoteVersions.instance.blocksOf(list.single.id);
      // What was in the database before the save.
      expect(blocks.map((b) => b.text), ['Plan', 'first text']);
    });

    await tester.tap(find.byKey(const ValueKey('open-history')));
    await _settleUntil(
      tester,
      () =>
          find
              .descendant(
                of: find.byType(VersionHistoryPage),
                matching: find.byType(ListTile),
              )
              .evaluate()
              .isNotEmpty,
    );
    expect(find.byType(VersionHistoryPage), findsOneWidget);
    await tester.tap(find.byType(ListTile));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('history-restore')));
    await _settle(tester, rounds: 4);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Restore this version').last,
    );
    await _settleUntil(
      tester,
      () => find.text('first text').evaluate().isNotEmpty,
    );
    await _settle(tester);

    // Back in the editor, which shows the old text again.
    await tester.runAsync(() async => expect(await _text('n-1'), 'first text'));
    expect(find.text('first text'), findsOneWidget);
    expect(find.text('second text'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 8);
  });
}
