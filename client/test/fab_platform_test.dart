import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// What the add button offers on phones and desktop (FR-4.5).
late Database db;

/// The home screen showing Outer / Inner, which holds [notes] notes.
Future<HomeStateManager> _open(WidgetTester tester, {int notes = 1}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await addBlock(BlockType.folder, 'Outer', null);
    final inner = await addBlock(BlockType.folder, 'Inner', outer);
    for (var i = 0; i < notes; i++) {
      await addBlock(BlockType.note, 'Note $i', inner);
    }
    manager = HomeStateManager();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await manager.openFolderById(inner);
  });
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
  await settle(tester);
  expect(manager.currentPath, ['Outer', 'Inner']);
  return manager;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    AttachmentStore.instance = AttachmentStore('/nowhere');
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets(
    'two buttons and no menu of actions, on phones and desktop',
    (tester) async {
      await _open(tester);

      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('fab-voice')), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await settle(tester, rounds: 20);
      expect(find.byTooltip('Add image'), findsNothing);
      expect(find.byTooltip('New note from a template'), findsNothing);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets('a tap opens a new note in the folder shown', (tester) async {
    final manager = await _open(tester);
    tester.view.physicalSize = const Size(480, 844);
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await settle(tester, rounds: 20);

    expect(find.byType(Editor), findsOneWidget);
    expect(
      tester.widget<Editor>(find.byType(Editor)).node.parentId,
      manager.currentFolderId,
    );
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('a long press on a phone opens a quick note, ready to type', (
    tester,
  ) async {
    await _open(tester);

    // Wide enough for the editor's bar, which overflows below about 440 px.
    tester.view.physicalSize = const Size(480, 844);
    await settle(tester);

    await tester.longPress(find.byKey(const ValueKey('fab-add')));
    await settle(tester, rounds: 20);

    expect(find.byType(Editor), findsOneWidget);
    final focused = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .where((field) => field.focusNode.hasFocus);
    expect(focused, hasLength(1));
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('a phone makes a note from a template from the menu', (
    tester,
  ) async {
    await _open(tester);

    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('menu-template')));
    await settle(tester);

    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('a computer makes a note from a template from the menu too', (
    tester,
  ) async {
    await _open(tester);

    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await settle(tester);
    expect(find.byKey(const ValueKey('menu-template')), findsOneWidget);
    await closeApp(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
