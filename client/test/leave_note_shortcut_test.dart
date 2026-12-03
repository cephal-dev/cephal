import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Ctrl/Cmd+W leaves the notes for the home screen (FR-3.19).
late Database db;

Future<void> _settle(WidgetTester tester, {int rounds = 20}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Presses Ctrl+[key] and waits until [done]: a loaded machine takes longer.
Future<void> _ctrl(
  WidgetTester tester,
  LogicalKeyboardKey key,
  bool Function() done,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester);
  for (var i = 0; i < 40 && !done(); i++) {
    await _settle(tester, rounds: 5);
  }
}

/// [count] editors are open and one of their lines has the focus.
bool _ready(WidgetTester tester, int count) =>
    OpenEditors.all.length == count &&
    tester
        .widgetList<TextField>(
          find.descendant(
            of: find.byType(Editor).last,
            matching: find.byType(TextField),
          ),
        )
        .any((f) => f.focusNode!.hasFocus);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfi;
    AttachmentStore.instance = AttachmentStore('/nowhere');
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

  testWidgets('Ctrl+W saves and leaves every open note', (tester) async {
    final manager =
        (await tester.runAsync(() async {
          final m = HomeStateManager();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return m;
        }))!;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: manager),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          Provider(create: (_) => NavigationService(manager)),
          Provider(create: (_) => ShareHandlerService()),
          Provider(create: (_) => MediaPickerService()),
          ChangeNotifierProvider(create: (_) => AutoBackupService.forApp()),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomePage(),
        ),
      ),
    );
    await _settle(tester);

    // Today's note, and a quick note over it.
    await _ctrl(tester, LogicalKeyboardKey.keyD, () => _ready(tester, 1));
    tester.testTextInput.enterText('first');
    await tester.pump();
    await _ctrl(tester, LogicalKeyboardKey.keyN, () => _ready(tester, 2));
    tester.testTextInput.enterText('second');
    await tester.pump();
    expect(OpenEditors.all, hasLength(2));

    // Before the pause that would save on its own (FR-3.18).
    await _ctrl(tester, LogicalKeyboardKey.keyW, () => OpenEditors.all.isEmpty);
    expect(find.byType(Editor, skipOffstage: false), findsNothing);
    expect(OpenEditors.all, isEmpty);
    await tester.runAsync(() async {
      final rows = await db.query('block_content');
      expect(rows.map((r) => r['content']), containsAll(['first', 'second']));
    });

    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 8);
  });
}
