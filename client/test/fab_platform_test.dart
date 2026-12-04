import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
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

/// What the add button offers on phones and desktop (FR-4.5).
late Database db;

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<String> _add(BlockType type, String title, String? parent) async {
  final block = BlockFactory.create(type: type, parent: parent);
  await BlockDatabase.instance.insertBlock(block);
  await BlockContentDatabase.instance.insertBlockContent(
    BlockContentFactory.create(content: title, blockId: block.id),
    block,
  );
  return block.id;
}

/// The home screen showing Outer / Inner, which holds [notes] notes.
Future<HomeStateManager> _open(WidgetTester tester, {int notes = 1}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await _add(BlockType.folder, 'Outer', null);
    final inner = await _add(BlockType.folder, 'Inner', outer);
    for (var i = 0; i < notes; i++) {
      await _add(BlockType.note, 'Note $i', inner);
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
  await _settle(tester);
  expect(manager.currentPath, ['Outer', 'Inner']);
  return manager;
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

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

  testWidgets(
    'two buttons and no menu of actions, on phones and desktop',
    (tester) async {
      await _open(tester);

      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('fab-voice')), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('fab-add')));
      await _settle(tester, rounds: 20);
      expect(find.byTooltip('Add image'), findsNothing);
      expect(find.byTooltip('New note from a template'), findsNothing);
      expect(tester.takeException(), isNull);
      await _close(tester);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets('a long press opens a new note in the folder shown', (
    tester,
  ) async {
    final manager = await _open(tester);
    tester.view.physicalSize = const Size(480, 844);
    await _settle(tester);

    await tester.longPress(find.byKey(const ValueKey('fab-add')));
    await _settle(tester, rounds: 20);

    expect(find.byType(Editor), findsOneWidget);
    expect(
      tester.widget<Editor>(find.byType(Editor)).node.parentId,
      manager.currentFolderId,
    );
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('one tap on a phone opens a quick note, ready to type', (
    tester,
  ) async {
    await _open(tester);

    // Wide enough for the editor's bar, which overflows below about 440 px.
    tester.view.physicalSize = const Size(480, 844);
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await _settle(tester, rounds: 20);

    expect(find.byType(Editor), findsOneWidget);
    final focused = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .where((field) => field.focusNode.hasFocus);
    expect(focused, hasLength(1));
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('a phone makes a note from a template from the menu', (
    tester,
  ) async {
    await _open(tester);

    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('menu-template')));
    await _settle(tester);

    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('a computer makes a note from a template from the menu too', (
    tester,
  ) async {
    await _open(tester);

    await tester.tap(find.byKey(const ValueKey('more-actions')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('menu-template')), findsOneWidget);
    await _close(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
