import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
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

/// A saved note `n` titled Plan with the given (type, text) blocks `n-1`...
Future<BlockNode> _note(List<(BlockType, String)> blocks) async {
  await _row('n', 'note', 'Plan');
  await _row('n-t', 'heading1', 'Plan', parentId: 'n', order: 0);
  final note = _node('n', BlockType.note, 'Plan', 0);
  note.children!.add(_node('n-t', BlockType.heading1, 'Plan', 0));
  for (var i = 0; i < blocks.length; i++) {
    await _row(
      'n-${i + 1}',
      blocks[i].$1.name,
      blocks[i].$2,
      parentId: 'n',
      order: i + 1,
    );
    note.children!.add(_node('n-${i + 1}', blocks[i].$1, blocks[i].$2, i + 1));
  }
  return note;
}

/// The block `n-1`, wherever its list of to-dos put it (FR-3.32).
BlockNode _item(BlockNode note) =>
    note.children!.firstWhere((b) => b.id == 'n-1');

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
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

/// Sets the text of the focused block with the caret at its end, as typing does.
Future<void> _type(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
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

  group('typing', () {
    for (final (typed, expected) in [
      ('[ ] buy milk', BlockType.todoItem),
      ('[] buy milk', BlockType.todoItem),
      ('[x] buy milk', BlockType.todoDone),
      ('[X] buy milk', BlockType.todoDone),
    ]) {
      testWidgets('"$typed" at the start makes a to-do item', (tester) async {
        late BlockNode note;
        await tester.runAsync(
          () async => note = await _note([(BlockType.paragraph, '')]),
        );
        await _open(tester, note);

        await tester.tap(find.byType(TextField).at(1));
        // The marker as typed, then the rest of the words.
        final marker = typed.substring(0, typed.indexOf('] ') + 2);
        await _type(tester, marker);
        await _type(tester, typed);

        expect(_item(note).type, expected);
        expect(_item(note).blockContent.content, 'buy milk');
        expect(find.byType(Checkbox), findsOneWidget);
        expect(
          tester.widget<Checkbox>(find.byType(Checkbox)).value,
          expected == BlockType.todoDone,
        );
        await _finish(tester);
      });
    }

    testWidgets('a bullet then "[ ] " makes a to-do item too', (tester) async {
      late BlockNode note;
      await tester.runAsync(
        () async => note = await _note([(BlockType.paragraph, '')]),
      );
      await _open(tester, note);
      await tester.tap(find.byType(TextField).at(1));

      await _type(tester, '- ');
      expect(_item(note).type, BlockType.listItem);
      await _type(tester, '[ ] ');

      expect(_item(note).type, BlockType.todoItem);
      await _finish(tester);
    });

    testWidgets('"[[" for a link is not a to-do item', (tester) async {
      late BlockNode note;
      await tester.runAsync(
        () async => note = await _note([(BlockType.paragraph, '')]),
      );
      await _open(tester, note);
      await tester.tap(find.byType(TextField).at(1));

      await tester.enterText(
        find.byType(TextField).at(1),
        '[[Plan]] and [x] later',
      );
      await tester.pump();

      expect(_item(note).type, BlockType.paragraph);
      await _finish(tester);
    });

    testWidgets('the slash menu offers a to-do item', (tester) async {
      late BlockNode note;
      await tester.runAsync(
        () async => note = await _note([(BlockType.paragraph, '')]),
      );
      await _open(tester, note);
      await tester.tap(find.byType(TextField).at(1));

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '/to',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      await _settle(tester, rounds: 4);
      await tester.tap(find.text('To-do'));
      await _settle(tester, rounds: 4);

      expect(_item(note).type, BlockType.todoItem);
      expect(find.byType(Checkbox), findsOneWidget);
      await _finish(tester);
    });
  });

  group('ticking', () {
    testWidgets(
      'the box checks and unchecks the item, and the text is struck',
      (tester) async {
        late BlockNode note;
        await tester.runAsync(
          () async => note = await _note([(BlockType.todoItem, 'buy milk')]),
        );
        await _open(tester, note);

        await tester.tap(find.byKey(const ValueKey('todo-n-1')));
        await tester.pump();
        expect(_item(note).type, BlockType.todoDone);
        var field = tester.widget<TextField>(find.byType(TextField).at(1));
        expect(field.style!.decoration, TextDecoration.lineThrough);

        await tester.tap(find.byKey(const ValueKey('todo-n-1')));
        await tester.pump();
        expect(_item(note).type, BlockType.todoItem);
        field = tester.widget<TextField>(find.byType(TextField).at(1));
        expect(field.style!.decoration, isNot(TextDecoration.lineThrough));
        await _finish(tester);
      },
    );

    testWidgets('a ticked item is saved as checked', (tester) async {
      late BlockNode note;
      await tester.runAsync(
        () async => note = await _note([(BlockType.todoItem, 'buy milk')]),
      );
      await _open(tester, note);

      await tester.tap(find.byKey(const ValueKey('todo-n-1')));
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester, rounds: 20);

      await tester.runAsync(() async {
        expect(
          (await db.query(
            'block',
            where: 'id = ?',
            whereArgs: ['n-1'],
          )).single['type'],
          'todoDone',
        );
      });
      await _finish(tester);
    });
  });

  group('the due date in the context menu', () {
    testWidgets('a to-do item offers one, a paragraph does not', (
      tester,
    ) async {
      late BlockNode note;
      await tester.runAsync(
        () async =>
            note = await _note([
              (BlockType.todoItem, 'task'),
              (BlockType.paragraph, 'plain'),
            ]),
      );
      await _open(tester, note);

      await tester.tap(
        find.text('task'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester, rounds: 4);
      expect(find.text('Set due date…'), findsOneWidget);
      expect(find.text('Remove due date'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester, rounds: 4);

      await tester.tap(
        find.text('plain'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester, rounds: 4);
      expect(find.text('Set due date…'), findsNothing);
      await _finish(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('picking a date writes it in the text, and it can be removed', (
      tester,
    ) async {
      late BlockNode note;
      await tester.runAsync(
        () async => note = await _note([(BlockType.todoItem, 'task')]),
      );
      await _open(tester, note);

      await tester.tap(
        find.text('task'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester, rounds: 4);
      await tester.tap(find.text('Set due date…'));
      await _settle(tester, rounds: 6);

      // The date picker opens on today: confirm it, then skip the time.
      await tester.tap(find.text('OK'));
      await _settle(tester, rounds: 6);
      await tester.tap(find.text('Cancel'));
      await _settle(tester, rounds: 6);

      final today = DateTime.now();
      final day =
          '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}-'
          '${today.day.toString().padLeft(2, '0')}';
      expect(_item(note).blockContent.content, 'task @$day');

      await tester.tap(
        find.byType(TextField).at(1),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _settle(tester, rounds: 4);
      await tester.tap(find.text('Remove due date'));
      await _settle(tester, rounds: 4);
      expect(_item(note).blockContent.content, 'task');
      await _finish(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
