import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _note() => BlockNode(
  id: 'n1',
  parentId: null,
  type: BlockType.note,
  order: 0,
  blockContent: BlockNode.NoteFromScratch(0).blockContent,
  children: [
    BlockNode.heading1FromScratch(0)..blockContent.content = 'My note',
    BlockNode.paragraphFromScratch(1)..blockContent.content = 'first',
    BlockNode.paragraphFromScratch(2)..blockContent.content = 'second',
  ],
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

Future<void> _pressWithCommand(
  WidgetTester tester,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pump();
}

int _highlighted(WidgetTester tester) =>
    tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((d) => (d.decoration as BoxDecoration).color != null)
        .length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  String? clipboard;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    clipboard = null;
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  Future<void> open(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: RichTextEditor(node: _note())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('first'));
    await tester.pump();
  }

  testWidgets('Ctrl+A selects the text first, then every block', (
    tester,
  ) async {
    await tester.runAsync(() => open(tester));

    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
    expect(_highlighted(tester), 0, reason: 'first press: the field only');

    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
    expect(_highlighted(tester), 3, reason: 'second press: all blocks');
  });

  testWidgets(
    'Ctrl+C copies the note as Markdown once everything is selected',
    (tester) async {
      await tester.runAsync(() => open(tester));
      await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
      await _pressWithCommand(tester, LogicalKeyboardKey.keyA);

      await tester.runAsync(() async {
        await _pressWithCommand(tester, LogicalKeyboardKey.keyC);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });

      expect(clipboard, '# My note\n\nfirst\n\nsecond\n');
      await tester.pump();
      expect(find.text('Note copied as Markdown'), findsOneWidget);
    },
  );

  testWidgets('Ctrl+C on a normal selection is left to the text field', (
    tester,
  ) async {
    await tester.runAsync(() => open(tester));

    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
    await _pressWithCommand(tester, LogicalKeyboardKey.keyC);

    expect(clipboard, isNot(contains('# My note')));
  });

  testWidgets('Backspace ends the selection and deletes nothing', (
    tester,
  ) async {
    await tester.runAsync(() => open(tester));
    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();

    expect(_highlighted(tester), 0);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('clicking in a block ends the selection', (tester) async {
    await tester.runAsync(() => open(tester));
    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);
    await _pressWithCommand(tester, LogicalKeyboardKey.keyA);

    await tester.tap(find.text('second'));
    await tester.pump();

    expect(_highlighted(tester), 0);
  });
}
