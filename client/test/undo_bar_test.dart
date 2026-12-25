import 'package:Cephal/components/block_list_view.dart';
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
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The undo bar of a deletion leaves after its time (FR-2.13).
late Database db;

/// The home screen showing Outer / Inner, which holds [notes] notes.
Future<HomeStateManager> _open(WidgetTester tester, {int notes = 30}) async {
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
        theme: AppTheme.lightTheme,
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

  testWidgets('the undo bar of a deletion goes away by itself', (tester) async {
    await _open(tester, notes: 2);

    await tester.tap(find.byTooltip('Delete').first);
    await settle(tester);
    expect(find.byType(SnackBar), findsOneWidget);

    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);
    await closeApp(tester);
  });

  testWidgets('on a phone the undo bar stands beside the add button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);
    final manager = await _open(tester, notes: 1);
    await tester.runAsync(() async {
      await addBlock(
        BlockType.note,
        'Voice note Dec 19, 2026 18:30, with a much longer title',
        manager.currentFolderId,
      );
      await manager.refreshCurrentView();
    });
    await settle(tester);
    final add = find.byKey(const ValueKey('fab-add'));
    final before = tester.getRect(add);
    expect(
      tester.getRect(find.byType(TextField)).top - before.bottom,
      lessThan(40),
      reason: 'the button is right above the search bar',
    );

    await tester.tap(find.byTooltip('Delete').last);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));

    // The bar itself, without the space around it.
    final bar = tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(tester.getRect(add), before, reason: 'the button does not move');
    expect(bar.bottom, before.bottom);
    expect(bar.right, lessThan(before.left));
    final undo = find.text('Undo').hitTestable();
    expect(
      tester.getCenter(undo).dy,
      moreOrLessEquals(bar.center.dy, epsilon: 2),
      reason: '"Undo" is beside the text, not on a line under it',
    );
    await closeApp(tester);
  });

  testWidgets('the keyboard of the search leaves the notes their room', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);
    await _open(tester, notes: 8);

    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    tester.view.padding = const FakeViewPadding(top: 59);
    await settle(tester);

    final search = tester.getRect(find.byType(TextField));
    expect(search.bottom, lessThanOrEqualTo(852 - 336));
    final notes = tester.getRect(find.byType(BlockListView));
    expect(
      search.top - notes.bottom,
      lessThan(40),
      reason: 'the notes go down to the search bar',
    );
    // The add buttons stay whole, above the search bar.
    final add = tester.getRect(find.byKey(const ValueKey('fab-add')));
    expect(add.bottom, lessThan(search.top));
    expect(search.top - add.bottom, lessThan(40));
    await closeApp(tester);
  });
}
