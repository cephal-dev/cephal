import 'dart:io';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// Lists of to-dos (FR-3.32) made by two devices on their own: a note
/// written before lists is grouped by each device that opens it, and the
/// two lists are one once they sync.
late Directory tmp;
late Replica a;
late Replica b;

Future<BlockNode> _load(String id) async {
  final block = (await BlockDatabase.instance.getBlockById(id))!;
  final content = await BlockContentDatabase.instance.selectBlockContent(id);
  final node = BlockNode.fromBlockAndContent(block, content);
  final children = await BlockDatabase.instance.getBlocksByNoteId(id);
  node.children = [
    for (final c in children)
      BlockNode.fromBlockAndContent(
        c,
        await BlockContentDatabase.instance.selectBlockContent(c.id),
      ),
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

/// Opens note `n` on [device], lets the autosave run, then closes it.
Future<void> _openAndSave(WidgetTester tester, Replica device) async {
  BlockDatabase.useDatabaseForTesting(device.db);
  late BlockNode node;
  await tester.runAsync(() async => node = await _load('n'));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: node),
    ),
  );
  await _settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await _settle(tester, rounds: 30);
  await tester.pumpWidget(const SizedBox());
  await _settle(tester);
}

Future<List<Map<String, Object?>>> _lists(Replica r) =>
    r.db.query('block', where: "type = 'todoList'");

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_todo_list_sync_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  testWidgets('two devices group an old note into the same list', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await a.note('n', 'Courses', ['Marché']);
      await a.block('n-2', 'todoItem', 'lait', parentId: 'n', order: 2);
      await a.block('n-3', 'todoDone', 'pain', parentId: 'n', order: 3);
      await a.block('n-4', 'todoItem', 'riz', parentId: 'n', order: 4);
      await a.recorder.enable();
      await b.recorder.enable();
      await sync(a, b);
    });

    // Each device opens the note before they meet again.
    await _openAndSave(tester, a);
    await _openAndSave(tester, b);

    await tester.runAsync(() async {
      final listA = await _lists(a), listB = await _lists(b);
      expect(listA, hasLength(1));
      expect(listB.single['id'], listA.single['id']);
      await settle([a, b]);
      await expectConverged([a, b]);
      final list = (await _lists(a)).single['id'];
      for (final id in ['n-2', 'n-3', 'n-4']) {
        expect(await a.parentOf(id), list, reason: id);
      }
    });

    // Opened again after the sync: nothing to change.
    await _openAndSave(tester, a);
    await tester.runAsync(() async {
      expect(await _lists(a), hasLength(1));
      await settle([a, b]);
      await expectConverged([a, b]);
    });
  });
}
