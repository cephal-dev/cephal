import 'dart:io';

import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late Directory tmp;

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

Future<bool> _exists(String id) async =>
    (await db.query('block', where: 'id = ?', whereArgs: [id])).isNotEmpty;

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  // Real database I/O: let it finish, then paint.
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cephal_trash_ui_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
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
    await tmp.delete(recursive: true);
  });

  group('the trash page', () {
    testWidgets('says so when it is empty', (tester) async {
      await tester.pumpWidget(_app(const TrashPage()));
      await _settle(tester);

      expect(find.text('The trash is empty'), findsOneWidget);
      final empty = tester.widget<IconButton>(
        find.byKey(const ValueKey('empty-trash')),
      );
      expect(empty.onPressed, isNull);
    });

    testWidgets('lists what was deleted, where, and when it goes', (
      tester,
    ) async {
      late TrashItem item;
      await tester.runAsync(() async {
        await _row('f', 'folder', 'Projects');
        await _note('n', 'Plan', ['one', 'two']);
        await db.update(
          'block',
          {'parent_id': 'f'},
          where: 'id = ?',
          whereArgs: ['n'],
        );
        item = await TrashService.instance.moveToTrash(
          'n',
          now: DateTime.now().subtract(const Duration(days: 10)),
        );
      });
      await tester.pumpWidget(_app(const TrashPage()));
      await _settle(tester);

      expect(find.text('Plan'), findsOneWidget);
      expect(find.textContaining('Projects'), findsOneWidget);
      expect(find.textContaining('4 blocks'), findsOneWidget);
      expect(find.textContaining('erased in 20 days'), findsOneWidget);
      expect(find.byKey(ValueKey('trash-${item.id}')), findsOneWidget);
    });

    testWidgets('restoring puts the item back and tells the home list', (
      tester,
    ) async {
      late TrashItem item;
      await tester.runAsync(() async {
        await _note('n', 'Plan', ['one']);
        item = await TrashService.instance.moveToTrash('n');
      });
      var refreshed = 0;
      await tester.pumpWidget(_app(TrashPage(onChanged: () => refreshed++)));
      await _settle(tester);

      await tester.tap(find.byKey(ValueKey('restore-${item.id}')));
      await _settle(tester);

      expect(find.text('Restored “Plan”'), findsOneWidget);
      expect(find.text('The trash is empty'), findsOneWidget);
      expect(refreshed, 1);
      await tester.runAsync(() async {
        expect(await _exists('n'), isTrue);
        expect(await _exists('n-1'), isTrue);
      });
    });

    testWidgets('deleting forever asks first', (tester) async {
      late TrashItem item;
      await tester.runAsync(() async {
        await _note('n', 'Plan', []);
        item = await TrashService.instance.moveToTrash('n');
      });
      await tester.pumpWidget(_app(const TrashPage()));
      await _settle(tester);

      await tester.tap(find.byKey(ValueKey('purge-${item.id}')));
      await _settle(tester);
      expect(find.text('Delete “Plan” forever?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(find.byKey(ValueKey('trash-${item.id}')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('purge-${item.id}')));
      await _settle(tester);
      await tester.tap(find.text('Delete forever').last);
      await _settle(tester);
      expect(find.byKey(ValueKey('trash-${item.id}')), findsNothing);
      await tester.runAsync(() async {
        expect(await TrashService.instance.count(), 0);
      });
    });

    testWidgets('emptying the trash asks first and counts the items', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _note('a', 'A', []);
        await _note('b', 'B', []);
        await TrashService.instance.moveToTrash('a');
        await TrashService.instance.moveToTrash('b');
      });
      await tester.pumpWidget(_app(const TrashPage()));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('empty-trash')));
      await _settle(tester);
      expect(find.textContaining('2 items will be erased'), findsOneWidget);
      await tester.tap(find.text('Empty the trash'));
      await _settle(tester);

      expect(find.text('The trash is empty'), findsOneWidget);
    });

    testWidgets('an item past 30 days is gone when the page opens', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _note('old', 'Old', []);
        await TrashService.instance.moveToTrash(
          'old',
          now: DateTime.now().subtract(const Duration(days: 31)),
        );
      });
      await tester.pumpWidget(_app(const TrashPage()));
      await _settle(tester);

      expect(find.text('Old'), findsNothing);
      expect(find.text('The trash is empty'), findsOneWidget);
    });
  });

  testWidgets('deleting from the home list goes to the trash', (tester) async {
    late HomeStateManager state;
    await tester.runAsync(() async {
      await _note('n', 'Plan', ['one']);
      state = HomeStateManager();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final item = await state.deleteNode(
        _node('n', BlockType.note, 'Plan', 1),
      );
      expect(item.title, 'Plan');
      expect(await _exists('n'), isFalse);
      expect(await TrashService.instance.count(), 1);
      expect(state.nodes.where((n) => n.id == 'n'), isEmpty);
    });
    state.dispose();
  });

  testWidgets('a PDF taken out of a note goes to the trash with its file', (
    tester,
  ) async {
    late BlockNode node;
    late File file;
    await tester.runAsync(() async {
      final src = File(p.join(tmp.path, 'src', 'scan.pdf'));
      await src.parent.create(recursive: true);
      await src.writeAsString('pdf');
      final reference = await AttachmentStore.instance.import(src.path);
      file = File(AttachmentStore.instance.resolve(reference));
      await _row('n', 'note', 'Plan');
      await _row('n-t', 'heading1', 'Plan', parentId: 'n', order: 0);
      await _row('n-1', 'paragraph', 'text', parentId: 'n', order: 1);
      await _row('n-d', 'document', reference, parentId: 'n', order: 2);
      node = _node('n', BlockType.note, 'Plan', 0);
      node.children!
        ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
        ..add(_node('n-1', BlockType.paragraph, 'text', 1))
        ..add(_node('n-d', BlockType.document, reference, 2));
    });
    await tester.pumpWidget(_app(Editor(node: node)));
    await _settle(tester);

    await tester.tap(find.byIcon(Icons.close).first);
    // The block leaves the note, which starts the 2 s autosave delay...
    await _settle(tester, rounds: 6);
    expect(find.byIcon(Icons.close), findsNothing);
    // ...past which the note is saved.
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester, rounds: 20);

    await tester.runAsync(() async {
      expect(await _exists('n-d'), isFalse);
      final items = await TrashService.instance.list();
      expect(items.map((i) => i.type), [BlockType.document]);
      expect(items.single.place, 'Plan');
      expect(await file.exists(), isTrue);

      // And it can come back, into the same note.
      final restored = await TrashService.instance.restore(items.single.id);
      expect(restored.parentId, 'n');
      expect(await _exists('n-d'), isTrue);
    });
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 8);
  });
}
