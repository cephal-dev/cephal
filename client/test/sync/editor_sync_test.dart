import 'dart:io';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// The open editor with sync (sync design §5.7): a save writes only what
/// the session changed, and a change from another device shows in the open
/// note without losing what was typed. Device a has the editor open; device
/// b changes the note; the merge engine of step 3 syncs them.
late Directory tmp;
late Replica a;
late Replica b;

Future<BlockNode> _load(String id) async {
  final block = (await BlockDatabase.instance.getBlockById(id))!;
  final content = await BlockContentDatabase.instance.selectBlockContent(id);
  final node = BlockNode.fromBlockAndContent(block, content);
  final children = await BlockDatabase.instance.getBlocksByNoteId(id);
  final contents = {
    for (final c in await BlockContentDatabase.instance.selectListBlockContent(
      children,
    ))
      c.blockId: c,
  };
  node.children = [
    for (final c in children) BlockNode.fromBlockAndContent(c, contents[c.id]!),
  ];
  return node;
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Runs [action] in the test's own zone, where the editor's database work
/// runs too, and gives both real time until [action] is done.
///
/// Both use one database lock. Run in `runAsync` instead, a sync's event
/// set the open editor reading: its read could take the lock, then wait
/// for a pump that never came while `runAsync` waited for the sync, and
/// the sync for the lock. Nothing times out inside `runAsync`: the Windows
/// runner hung for 6 hours (#232).
Future<T> _drive<T>(WidgetTester tester, Future<T> Function() action) async {
  late T value;
  Object? error;
  StackTrace? stack;
  var done = false;
  action().then(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e, StackTrace s) {
      error = e;
      stack = s;
      done = true;
    },
  );
  final clock = Stopwatch()..start();
  while (!done) {
    if (clock.elapsed > const Duration(minutes: 2)) {
      fail('database work still running after 2 minutes');
    }
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return value;
}

/// Opens note [id] of device a in an editor, pushed over a page so that it
/// can close.
Future<void> _open(WidgetTester tester, String id) async {
  late BlockNode node;
  await _drive(tester, () async => node = await _load(id));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder:
            (context) => Scaffold(
              body: TextButton(
                onPressed:
                    () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => Editor(node: node)),
                    ),
                child: const Text('open'),
              ),
            ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await _settle(tester);
}

/// The texts of the blocks on screen, the title first.
List<String> _texts(WidgetTester tester) => [
  for (final f in tester.widgetList<TextField>(find.byType(TextField)))
    f.controller!.text,
];

Future<void> _type(WidgetTester tester, int index, String text) async {
  await tester.enterText(find.byType(TextField).at(index), text);
  await tester.pump();
}

/// Past the autosave delay, and the save done.
Future<void> _autosave(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await _settle(tester);
}

Future<void> _sync(WidgetTester tester) async {
  await _drive(tester, () => sync(a, b));
  await _settle(tester);
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_editor_sync_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
    BlockDatabase.useDatabaseForTesting(a.db);
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  Future<void> start(WidgetTester tester, List<String> paragraphs) async {
    await _drive(tester, () async {
      await a.note('n', 'Plan', paragraphs);
      await a.recorder.enable();
      await b.recorder.enable();
      await sync(a, b);
    });
  }

  testWidgets('a save writes only the blocks the session changed', (
    tester,
  ) async {
    await _drive(tester, () => a.note('n', 'Plan', ['one', 'two']));
    await _open(tester, 'n');
    // Changed behind the editor's back (another note's transclusion, say).
    await _drive(tester, () => a.setText('n-2', 'two, elsewhere'));
    await _type(tester, 1, 'one edited');
    await _autosave(tester);
    await _drive(tester, () async {
      expect(await a.text('n-1'), 'one edited');
      expect(await a.text('n-2'), 'two, elsewhere');
    });
  });

  testWidgets('a change from another device shows in the open note, and '
      'what was typed here stays', (tester) async {
    await start(tester, ['first', 'second', 'third']);
    await _open(tester, 'n');
    await _type(tester, 1, 'first, typed here');

    await _drive(tester, () async {
      await b.setText('n-2', 'second, from b');
      await b.db.transaction(
        (txn) => BlockDatabase.instance.deleteBlock('n-3', txn: txn),
      );
      await b.block(
        'n-4',
        'paragraph',
        'fourth, from b',
        parentId: 'n',
        order: 9,
      );
    });
    await _sync(tester);
    expect(_texts(tester), [
      'Plan',
      'first, typed here',
      'second, from b',
      'fourth, from b',
    ]);

    await _autosave(tester);
    await _sync(tester);
    await _drive(tester, () async {
      expect(await b.text('n-1'), 'first, typed here');
      await settle([a, b]);
      await expectConverged([a, b]);
    });
  });

  testWidgets('one paragraph edited here and there keeps both edits, and '
      'the caret', (tester) async {
    await start(tester, ['The cat sat']);
    await _open(tester, 'n');
    await _type(tester, 1, 'The black cat sat');

    await _drive(tester, () => b.setText('n-1', 'The cat sat down'));
    await _sync(tester);
    expect(_texts(tester)[1], 'The black cat sat down');
    final field = tester.widget<TextField>(find.byType(TextField).at(1));
    // Typed at the end of "The black cat sat": it is still there.
    expect(field.controller!.selection.baseOffset, 'The black cat sat'.length);

    await _autosave(tester);
    await _sync(tester);
    await _drive(tester, () async {
      expect(await b.text('n-1'), 'The black cat sat down');
      await settle([a, b]);
      await expectConverged([a, b]);
    });
  });

  testWidgets('a block deleted here and edited there comes back', (
    tester,
  ) async {
    await start(tester, ['keep', 'gone']);
    await _open(tester, 'n');
    await _drive(tester, () => b.setText('n-2', 'gone? no, edited on b'));
    // Deleted here, saved, then the edit arrives.
    await _drive(
      tester,
      () => a.db.transaction(
        (txn) => BlockDatabase.instance.deleteBlock('n-2', txn: txn),
      ),
    );
    await _sync(tester);
    expect(_texts(tester), ['Plan', 'keep', 'gone? no, edited on b']);
  });

  testWidgets('a note deleted on another device closes when nothing was '
      'typed here', (tester) async {
    await start(tester, ['x']);
    await _open(tester, 'n');
    expect(find.byType(Editor), findsOneWidget);
    await _drive(
      tester,
      () => b.run(() => TrashService.instance.moveToTrash('n')),
    );
    BlockDatabase.useDatabaseForTesting(a.db);
    await _sync(tester);
    await tester.pumpAndSettle();
    expect(find.byType(Editor), findsNothing);
  });

  testWidgets('a note deleted on another device while edited here comes '
      'back on both (FR-12.6)', (tester) async {
    await start(tester, ['x']);
    await _open(tester, 'n');
    await _type(tester, 1, 'x, typed here');
    await _drive(
      tester,
      () => b.run(() => TrashService.instance.moveToTrash('n')),
    );
    BlockDatabase.useDatabaseForTesting(a.db);
    await _sync(tester);
    expect(find.byType(Editor), findsOneWidget);
    await _autosave(tester);
    await _sync(tester);
    await _drive(tester, () async {
      expect(await b.text('n-1'), 'x, typed here');
      expect(await b.exists('n'), isTrue);
      expect(await a.count('trash_item'), 0);
      await settle([a, b]);
      await expectConverged([a, b]);
    });
  });
}
