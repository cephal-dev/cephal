import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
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

/// The voice button of a note gives way to the keyboard: above it, it would
/// cover the chevron of the backlinks.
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

  testWidgets('the voice button hides while the keyboard is up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'a line', 1));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);
    final voice = find.byKey(const ValueKey('editor-voice'));
    expect(voice, findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await _settle(tester);
    expect(voice, findsNothing);

    tester.view.viewInsets = FakeViewPadding.zero;
    await _settle(tester);
    expect(voice, findsOneWidget);
  });
}
