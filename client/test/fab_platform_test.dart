import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/photo_capture.dart';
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
    AddButtonSettings.instance.reset();
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets(
    'two buttons, and the list on a long press, on phones and desktop',
    (tester) async {
      await _open(tester);

      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('fab-voice')), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await settle(tester, rounds: 20);
      expect(find.text('Create folder'), findsOneWidget);
      expect(find.text('Note from a template'), findsOneWidget);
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

  testWidgets('a folder is made from the add button, in the folder shown', (
    tester,
  ) async {
    final manager = await _open(tester);
    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await settle(tester);
    expect(find.byKey(const ValueKey('menu-template')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('menu-folder')),
      findsNothing,
      reason: 'the add button makes them',
    );
    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await settle(tester);

    await tester.longPress(find.byKey(const ValueKey('fab-add')));
    await settle(tester);
    await tester.tap(find.text('Create folder'));
    await settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Trips',
    );
    await tester.tap(find.text('Create'));
    await settle(tester, rounds: 20);

    final made =
        (await tester.runAsync(
          () => db.rawQuery(
            'SELECT b.parent_id FROM block b JOIN block_content c '
            "ON c.block_id = b.id WHERE b.type = 'folder' AND c.content = 'Trips'",
          ),
        ))!;
    expect(made.single['parent_id'], manager.currentFolderId);
    expect(find.text('Trips'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('the menu makes folders when the add button does not', (
    tester,
  ) async {
    final settings = AddButtonSettings.instance;
    await _open(tester);
    Future<void> expectInMenu(Matcher matcher) async {
      await tester.tap(find.byKey(const ValueKey('more-actions')));
      await settle(tester);
      expect(find.byKey(const ValueKey('menu-folder')), matcher);
      await tester.tap(find.byKey(const ValueKey('more-actions')));
      await settle(tester);
    }

    await expectInMenu(findsNothing);
    await settings.setAction(AddButtonAction.folder, shown: false);
    await settle(tester);
    await expectInMenu(findsOneWidget);
    await settings.setAction(AddButtonAction.folder, shown: true);
    await settings.setLongPress(AddButtonLongPress.inbox);
    await settle(tester);
    await expectInMenu(findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('the whole list is on the screen of a small phone', (
    tester,
  ) async {
    PhotoCapture.availableForTesting = true;
    addTearDown(() => PhotoCapture.availableForTesting = null);
    await _open(tester);
    for (final size in const [Size(320, 568), Size(640, 320)]) {
      tester.view.physicalSize = size;
      await settle(tester);
      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await settle(tester);
      final template = find.text('Note from a template');
      await tester.ensureVisible(template);
      await settle(tester);
      expect(tester.getTopLeft(template).dy, greaterThanOrEqualTo(0));
      await tester.tap(find.byKey(const ValueKey('fab-close')));
      await settle(tester);
      expect(template, findsNothing);
      expect(tester.takeException(), isNull);
    }
    await closeApp(tester);
  });

  testWidgets('a long press on a phone opens a quick note, ready to type, '
      'when chosen', (tester) async {
    await AddButtonSettings.instance.setLongPress(AddButtonLongPress.inbox);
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
