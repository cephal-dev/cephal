import 'package:Cephal/components/block_list_view.dart';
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
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A swipe to the right on the home screen goes up one folder (FR-4.4).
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
Future<HomeStateManager> _open(WidgetTester tester, {int notes = 30}) async {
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

Offset _middle(WidgetTester tester) =>
    tester.getCenter(find.byType(BlockListView));

ScrollPosition _list(WidgetTester tester) =>
    tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(BlockListView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

/// Two fingers moving by [by] on a trackpad, in [steps] events.
Future<void> _trackpad(WidgetTester tester, Offset by, {int steps = 10}) async {
  final at = _middle(tester);
  final gesture = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await gesture.panZoomStart(at);
  for (var i = 1; i <= steps; i++) {
    await gesture.panZoomUpdate(
      at,
      pan: by * (i / steps),
      timeStamp: Duration(milliseconds: 16 * i),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.panZoomEnd(timeStamp: Duration(milliseconds: 16 * steps + 16));
  await _settle(tester);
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

  for (final grid in [true, false]) {
    testWidgets('a finger swipe goes up one folder at a time, and does nothing '
        'at the root (${grid ? 'grid' : 'list'})', (tester) async {
      final manager = await _open(tester);
      if (!grid) {
        manager.toggleViewMode();
        await _settle(tester);
      }

      // Long, across the tiles: still one folder.
      await tester.dragFrom(const Offset(60, 350), const Offset(600, 10));
      await _settle(tester);
      expect(manager.currentPath, ['Outer']);

      await tester.flingFrom(_middle(tester), const Offset(60, 0), 1500);
      await _settle(tester);
      expect(manager.currentPath, isEmpty);

      await tester.dragFrom(_middle(tester), const Offset(300, 0));
      await _settle(tester);
      expect(manager.currentPath, isEmpty);
      expect(find.text('Outer'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('scrolling, swiping left and short moves stay in the folder '
        '(${grid ? 'grid' : 'list'})', (tester) async {
      final manager = await _open(tester);
      if (!grid) {
        manager.toggleViewMode();
        await _settle(tester);
      }

      await tester.dragFrom(_middle(tester), const Offset(60, -250));
      await _settle(tester);
      expect(_list(tester).pixels, greaterThan(100));
      await tester.dragFrom(_middle(tester), const Offset(-300, 0));
      await tester.dragFrom(_middle(tester), const Offset(50, 0));
      await _settle(tester);

      // Brought back to where it began: called off.
      final gesture = await tester.startGesture(_middle(tester));
      await gesture.moveBy(const Offset(200, 0));
      await gesture.moveBy(const Offset(-190, 0));
      await gesture.up();
      await _settle(tester);

      expect(manager.currentPath, ['Outer', 'Inner']);
      await _close(tester);
    });
  }

  testWidgets('a tile held and dragged sideways is not a swipe', (
    tester,
  ) async {
    final manager = await _open(tester, notes: 3);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Note 0')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(manager.isDragging, isTrue);
    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    await gesture.up();
    await _settle(tester);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await _close(tester);
  });

  testWidgets('a swipe leaves an empty folder', (tester) async {
    final manager = await _open(tester, notes: 0);
    await tester.dragFrom(_middle(tester), const Offset(40, 300));
    await _settle(tester);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await tester.dragFrom(_middle(tester), const Offset(200, 20));
    await _settle(tester);
    expect(manager.currentPath, ['Outer']);
    await _close(tester);
  });

  for (final grid in [true, false]) {
    testWidgets(
      'two fingers on the trackpad go up one folder per gesture '
      '(${grid ? 'grid' : 'list'})',
      (tester) async {
        final manager = await _open(tester);
        if (!grid) {
          manager.toggleViewMode();
          await _settle(tester);
        }

        await _trackpad(tester, const Offset(0, -250));
        expect(_list(tester).pixels, greaterThan(100));
        await _trackpad(tester, const Offset(-300, 0));
        expect(manager.currentPath, ['Outer', 'Inner']);

        await _trackpad(tester, const Offset(500, 0), steps: 30);
        expect(manager.currentPath, ['Outer']);
        await _trackpad(tester, const Offset(200, 0));
        expect(manager.currentPath, isEmpty);
        await _trackpad(tester, const Offset(200, 0));
        expect(manager.currentPath, isEmpty);
        await _close(tester);
      },
      // The desktop tiles, which drag at once with the mouse.
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  }

  testWidgets('dragging with the mouse is not a swipe', (tester) async {
    final manager = await _open(tester, notes: 3);
    await tester.dragFrom(
      const Offset(400, 500),
      const Offset(300, 0),
      kind: PointerDeviceKind.mouse,
    );
    await _settle(tester);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await _close(tester);
  });
}
