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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The system's back button or gesture on the home screen (FR-4.4).
late Database db;

/// How many times the app asked the system to leave it.
var _exits = 0;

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

/// The home screen showing Outer / Inner, or the root with [atRoot].
Future<HomeStateManager> _open(
  WidgetTester tester, {
  bool atRoot = false,
}) async {
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await _add(BlockType.folder, 'Outer', null);
    final inner = await _add(BlockType.folder, 'Inner', outer);
    await _add(BlockType.note, 'A note', inner);
    manager = HomeStateManager();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!atRoot) await manager.openFolderById(inner);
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
  return manager;
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 8);
}

/// What Android does for its back button and gesture.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await _settle(tester, rounds: 20);
}

String _typed(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    _exits = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') _exits++;
          return null;
        });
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('back goes up one folder at a time, then leaves the app', (
    tester,
  ) async {
    final manager = await _open(tester);
    expect(manager.currentPath, ['Outer', 'Inner']);

    await _back(tester);
    expect(manager.currentPath, ['Outer']);
    expect(find.text('Inner'), findsOneWidget);

    await _back(tester);
    expect(manager.currentPath, isEmpty);
    expect(_exits, 0);

    await _back(tester);
    expect(_exits, 1);
    await _close(tester);
  });

  testWidgets('back at the root leaves the app', (tester) async {
    final manager = await _open(tester, atRoot: true);
    await _back(tester);
    expect(manager.currentPath, isEmpty);
    expect(_exits, 1);
    await _close(tester);
  });

  testWidgets('back empties a search before it leaves the folder', (
    tester,
  ) async {
    final manager = await _open(tester);
    await _type(tester, 'note');
    expect(manager.isTextSearch, isTrue);

    await _back(tester);
    expect(manager.hasSearchInput, isFalse);
    expect(_typed(tester), isEmpty);
    expect(manager.currentPath, ['Outer', 'Inner']);
    expect(find.text('A note'), findsOneWidget);

    await _back(tester);
    expect(manager.currentPath, ['Outer']);
    expect(_exits, 0);
    await _close(tester);
  });

  testWidgets('back removes the filters before it leaves the folder', (
    tester,
  ) async {
    final manager = await _open(tester);
    await tester.runAsync(() => manager.addTagFilter('idea'));
    await _settle(tester);
    expect(find.text('A note'), findsNothing);

    await _back(tester);
    expect(manager.activeTags, isEmpty);
    expect(manager.currentPath, ['Outer', 'Inner']);
    expect(find.text('A note'), findsOneWidget);
    expect(_exits, 0);
    await _close(tester);
  });

  testWidgets('back at the root empties a search, then leaves the app', (
    tester,
  ) async {
    final manager = await _open(tester, atRoot: true);
    await _type(tester, 'note');

    await _back(tester);
    expect(manager.hasSearchInput, isFalse);
    expect(_exits, 0);

    await _back(tester);
    expect(_exits, 1);
    await _close(tester);
  });

  testWidgets('back closes what is over the home screen first', (tester) async {
    final manager = await _open(tester);
    showDialog<void>(
      context: tester.element(find.byType(HomePage)),
      builder: (_) => const AlertDialog(title: Text('Over')),
    );
    await _settle(tester);

    await _back(tester);
    expect(find.text('Over'), findsNothing);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await _close(tester);
  });
}
