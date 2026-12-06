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

/// A swipe down over a note hides the keyboard; a swipe up keeps it.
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

  /// A note of [lines] paragraphs, the caret at its end, the keyboard up.
  Future<void> open(WidgetTester tester, {int lines = 2}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!.add(_node('n-t', BlockType.heading1, 'Plan', 0));
    for (var i = 0; i < lines; i++) {
      node.children!.add(
        _node('n-$i', BlockType.paragraph, 'line $i', i + 1.0),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);
    // On a phone the note opens with the caret at its end (FR-3.31).
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _settle(tester);
    expect(_typing(tester), isTrue);
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final lines in [2, 60]) {
      testWidgets('a swipe down hides the keyboard, a swipe up keeps it '
          '(${platform.name}, $lines lines)', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await open(tester, lines: lines);
        final at = tester.getCenter(find.byType(Editor));

        await tester.dragFrom(at, const Offset(0, -120));
        await _settle(tester);
        expect(_typing(tester), isTrue);

        await tester.dragFrom(
          tester.getCenter(find.byType(Editor)),
          const Offset(0, 120),
        );
        await _settle(tester);
        expect(_typing(tester), isFalse);
      });
    }
  }
}

/// Whether a text field has the keyboard.
bool _typing(WidgetTester tester) => tester.testTextInput.isVisible;
