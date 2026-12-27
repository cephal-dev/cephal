import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/components/home_list_bar.dart';
import 'package:Cephal/components/home_tabs.dart';
import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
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

import 'support/support.dart';
import 'vault/memory_secret_store.dart';

/// The tabs of a phone and the search bar above them (FR-14.5).
late Database db;

/// How many times the app asked the system to leave it.
var _exits = 0;

/// The home screen showing Outer / Inner, or the root with [atRoot].
Future<HomeStateManager> _open(
  WidgetTester tester, {
  bool atRoot = false,
}) async {
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await addBlock(BlockType.folder, 'Outer', null);
    final inner = await addBlock(BlockType.folder, 'Inner', outer);
    await addBlock(BlockType.note, 'A note', inner);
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
  await settle(tester);
  return manager;
}

/// What Android does for its back button and gesture.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await settle(tester, rounds: 20);
}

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
    databaseFactory = databaseFactoryFfiNoIsolate;
    AttachmentStore.instance = AttachmentStore('/nowhere');
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    BlockDatabase.useDatabaseForTesting(null);
    CalendarSettings.instance.reset();
    await db.close();
  });

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await settle(tester, rounds: 20);
  }

  testWidgets('a phone has its tabs; back comes to Notes, then leaves', (
    tester,
  ) async {
    await _open(tester, atRoot: true);
    expect(find.byType(HomeTabBar), findsOneWidget);
    expect(find.text('Outer'), findsOneWidget);
    // Today, the tasks and the settings are tabs, not bar buttons.
    expect(find.byKey(const ValueKey('open-tasks')), findsNothing);
    expect(find.byKey(const ValueKey('open-trash')), findsOneWidget);
    expect(find.byKey(const ValueKey('open-vault')), findsOneWidget);

    await tap(tester, 'tab-tasks');
    expect(find.text('Tasks'), findsWidgets);
    expect(find.text('Outer'), findsNothing);

    await _back(tester);
    expect(find.text('Outer'), findsOneWidget);
    expect(_exits, 0);
    await _back(tester);
    expect(_exits, 1);
    await closeApp(tester);
  });

  testWidgets('the Notes tab keeps its folder; chosen again, it goes to the '
      'root', (tester) async {
    final manager = await _open(tester);
    await tap(tester, 'tab-settings');
    await tap(tester, 'tab-notes');
    expect(manager.currentPath, ['Outer', 'Inner']);

    await tap(tester, 'tab-notes');
    expect(manager.currentPath, isEmpty);
    await closeApp(tester);
  });

  testWidgets('the Today tab shows today\'s note; a search shows over it, '
      'back closes it', (tester) async {
    final manager = await _open(tester);
    await tap(tester, 'tab-today');
    expect(find.byType(Editor), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);

    await tester.enterText(
      find.descendant(
        of: find.byType(CephalSearchBar),
        matching: find.byType(TextField),
      ),
      'note',
    );
    await settle(tester, rounds: 20);
    expect(manager.isTextSearch, isTrue);
    expect(find.byKey(const ValueKey('results-over-tab')), findsOneWidget);
    expect(find.text('A note'), findsOneWidget);

    await _back(tester);
    expect(manager.hasSearchInput, isFalse);
    expect(find.byKey(const ValueKey('results-over-tab')), findsNothing);
    expect(find.byType(Editor), findsOneWidget);

    await _back(tester);
    expect(find.byType(Editor), findsNothing);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await closeApp(tester);
  });

  testWidgets('the notes linked to today\'s are under its buttons, and leave '
      'their place to the keyboard', (tester) async {
    await _open(tester);
    await tester.runAsync(() async {
      final today = await DailyNoteService.instance.today();
      final other = await addBlock(BlockType.note, 'Other', null);
      final line = await addBlock(BlockType.paragraph, 'see today', other);
      await db.insert('links', {
        'id': 'l',
        'source_block_id': line,
        'target_note_id': today,
        'created_at': 0,
      });
    });
    await tap(tester, 'tab-today');
    final voice = find.byKey(const ValueKey('editor-voice'));
    final backlinks = find.byType(ExpansionTile);
    final search = find.byType(CephalSearchBar);
    expect(
      tester.getRect(backlinks).top,
      greaterThanOrEqualTo(tester.getRect(voice).bottom),
    );
    expect(
      tester.getRect(backlinks).bottom,
      lessThanOrEqualTo(tester.getRect(search).top),
    );

    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await settle(tester);
    expect(backlinks, findsNothing);
    expect(voice.hitTestable(), findsOneWidget);

    tester.view.viewInsets = FakeViewPadding.zero;
    await settle(tester);
    expect(backlinks, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('the bar is as tall as its tabs and the bottom inset, under a '
      'status bar (#203)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(top: 59, bottom: 34),
          ),
          child: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox()),
                HomeTabBar(tab: HomeTab.notes, onSelected: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(HomeTabBar)).height, 68 + 34);
  });

  testWidgets('the calendar has a tab while it is turned on', (tester) async {
    await _open(tester, atRoot: true);
    await tap(tester, 'tab-calendar');
    expect(find.byType(CalendarPage), findsOneWidget);
    expect(find.text('Outer'), findsNothing);

    // Turned off while its tab shows, its tab goes and
    // the Notes tab shows.
    await tester.runAsync(() => CalendarSettings.instance.setEnabled(false));
    await settle(tester);
    expect(find.byKey(const ValueKey('tab-calendar')), findsNothing);
    expect(find.byType(CalendarPage), findsNothing);
    expect(find.text('Outer'), findsOneWidget);
    expect(find.byKey(const ValueKey('tab-tasks')), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('on the Settings tab the bar searches the settings', (
    tester,
  ) async {
    await _open(tester, atRoot: true);
    await tap(tester, 'tab-settings');
    expect(find.byKey(const ValueKey('settings-search')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-section-general')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'dark',
    );
    await settle(tester);
    expect(
      find.byKey(const ValueKey('settings-hit-general-Theme')),
      findsOneWidget,
    );

    // Back empties the search, then shows the notes.
    await _back(tester);
    expect(
      find.byKey(const ValueKey('settings-section-general')),
      findsOneWidget,
    );
    await _back(tester);
    expect(find.text('Outer'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('the notes\' search lists the settings named like it, after '
      'the notes', (tester) async {
    await _open(tester, atRoot: true);
    await _type(tester, 'theme');
    expect(
      find.byKey(const ValueKey('search-setting-general-Theme')),
      findsOneWidget,
    );
    await closeApp(tester);
  });

  testWidgets('the notes\' search offers to look in the vault, once there is '
      'one', (tester) async {
    await _open(tester, atRoot: true);
    await _type(tester, 'bank');
    expect(find.byKey(const ValueKey('search-vault')), findsNothing);
    await _type(tester, '');

    late Vault vault;
    await tester.runAsync(() async {
      final db = await BlockDatabase.instance.database;
      final identity = await DeviceIdentity.load(MemoryKeyStore());
      vault = Vault(
        database: () async => db,
        deviceName: () => 'Phone',
        identity: () async => identity,
        keys: DeviceKeys(store: MemorySecretStore(guards: true)),
      );
      await vault.create(const KeepWithDevice());
      await vault.add(VaultData.login(name: 'Bank', password: 'p'));
      await vault.add(VaultData.login(name: 'Train', password: 'q'));
      vault.lock();
    });
    Vault.current = vault;
    addTearDown(() => Vault.current = null);
    await _type(tester, 'bank');
    expect(find.text('Bank'), findsNothing);
    await tap(tester, 'search-vault');
    await settle(tester);
    expect(find.text('Bank'), findsOneWidget);
    expect(find.text('Train'), findsNothing);
    await closeApp(tester);
    vault.dispose();
  });

  testWidgets('a phone sorts the list and changes its view in one tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manager = await _open(tester, atRoot: true);
    expect(find.byKey(const ValueKey('more-actions')), findsNothing);
    final toggle = find.byKey(const ValueKey('toggle-view'));
    for (final sort in HomeSort.values.reversed) {
      final button = find.byKey(ValueKey('sort-${sort.name}'));
      // The font of the tests is much wider than a real one.
      await tester.ensureVisible(button);
      await settle(tester);
      await tester.tap(button);
      await settle(tester, rounds: 20);
      expect(manager.sort, sort);
    }

    final grid = manager.isGridView;
    await tap(tester, 'toggle-view');
    expect(manager.isGridView, !grid);

    // The next launch shows the same view and the same order (#270).
    await tester.runAsync(() async {
      final next = HomeStateManager();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(next.isGridView, !grid);
      expect(next.sort, manager.sort);
      next.dispose();
    });

    // The results of a search have an order of their own.
    await tester.runAsync(() async {
      manager.onSearchChanged('Outer');
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await settle(tester);
    expect(toggle, findsNothing);
    await closeApp(tester);
  });

  testWidgets('a wide window keeps the side menu, without tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(tester, atRoot: true);
    expect(find.byType(HomeTabBar), findsNothing);
    expect(find.byKey(const ValueKey('settings-menu')), findsOneWidget);
    expect(find.byType(HomeListBar), findsNothing);
    await closeApp(tester);
  });
}
