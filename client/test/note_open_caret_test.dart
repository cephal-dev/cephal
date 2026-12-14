import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'n',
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
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// On a phone a note opens with the caret at its end (FR-3.31).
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

  Future<void> open(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.iOS,
    String? scrollToBlockId,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!.add(_node('n-t', BlockType.heading1, 'Plan', 0));
    for (var i = 0; i < 40; i++) {
      node.children!.add(
        _node('n-$i', BlockType.paragraph, 'line $i', i + 1.0),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node, scrollToBlockId: scrollToBlockId),
      ),
    );
    await _settle(tester, rounds: 20);
  }

  TextEditingController? focused() {
    final context = FocusManager.instance.primaryFocus?.context;
    return context?.findAncestorWidgetOfExactType<TextField>()?.controller;
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'the caret goes to the end of the last line (${platform.name})',
      (tester) async {
        await open(tester, platform: platform);
        final controller = focused();
        expect(controller?.text, 'line 39');
        expect(controller?.selection.baseOffset, 'line 39'.length);
        expect(find.text('line 39'), findsOneWidget);
      },
    );
  }

  testWidgets('opened for a block, the caret goes to that block\'s end', (
    tester,
  ) async {
    await open(tester, scrollToBlockId: 'n-5');
    final controller = focused();
    expect(controller?.text, 'line 5');
    expect(controller?.selection.baseOffset, 'line 5'.length);
  });

  testWidgets('on a desktop, opened for a block, the caret stays out', (
    tester,
  ) async {
    await open(tester, platform: TargetPlatform.linux, scrollToBlockId: 'n-5');
    expect(focused(), isNull);
  });

  testWidgets('on a desktop, the note keeps the caret out', (tester) async {
    await open(tester, platform: TargetPlatform.linux);
    expect(focused(), isNull);
  });
}
