import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<int> _noteCount() async =>
    Sqflite.firstIntValue(
      await db.rawQuery("SELECT COUNT(*) FROM block WHERE type = 'note'"),
    )!;

Future<void> _openAndLeave(WidgetTester tester, BlockNode node) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,

      home: Builder(
        builder:
            (context) => TextButton(
              onPressed:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => Editor(node: node)),
                  ),
              child: const Text('open'),
            ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.pageBack();
  // The editor pops itself once the save has finished (real I/O).
  for (var i = 0; i < 100 && find.byType(Editor).evaluate().isNotEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
  expect(find.byType(Editor), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 7,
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

  testWidgets('leaving a new note nobody typed in saves nothing', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _openAndLeave(tester, BlockNode.NoteFromScratch(0));
    });

    expect(await tester.runAsync(_noteCount), 0);
  });

  testWidgets('a new note with text is saved', (tester) async {
    final note = BlockNode.NoteFromScratch(0);
    note.children!.first.blockContent.content = 'Hello';

    await tester.runAsync(() async => _openAndLeave(tester, note));

    expect(await tester.runAsync(_noteCount), 1);
  });
}
