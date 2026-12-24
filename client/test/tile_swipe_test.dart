import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/pinned_section.dart';
import 'package:Cephal/components/tile_swipe.dart';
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

/// On a phone, a row of the list slides under the finger: to the right to pin
/// it, to the left all the way to delete it (FR-4.16).
late Database db;

/// The home screen of a phone, as a list: in the folder Outer, which holds
/// a folder, notes and a PDF, or at the root with [atRoot].
Future<HomeStateManager> _open(
  WidgetTester tester, {
  bool atRoot = false,
  bool grid = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await addBlock(BlockType.folder, 'Outer', null);
    await addBlock(BlockType.folder, 'Inner', outer);
    await addBlock(BlockType.document, 'paper.pdf', outer);
    for (var i = 0; i < 20; i++) {
      await addBlock(BlockType.note, 'Note $i', outer);
    }
    manager = HomeStateManager();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (manager.isGridView != grid) await manager.toggleViewMode();
    if (!atRoot) await manager.openFolderById(outer);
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

/// One pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Finder _title(String title) =>
    find.descendant(of: find.byType(BlockListView), matching: find.text(title));

/// A finger on the row of [title], moved by [dx] in small steps.
Future<TestGesture> _slide(WidgetTester tester, String title, double dx) async {
  final gesture = await tester.startGesture(tester.getCenter(_title(title)));
  for (var i = 0; i < 20; i++) {
    await gesture.moveBy(Offset(dx / 20, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  return gesture;
}

Future<void> _swipe(WidgetTester tester, String title, double dx) async {
  final gesture = await _slide(tester, title, dx);
  // Held a moment: a slow swipe, not a flick.
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
  await settle(tester, rounds: 20);
}

double _left(WidgetTester tester, String title) =>
    tester.getTopLeft(_title(title)).dx;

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

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('to the right, a note or a folder is pinned, then unpinned '
        '(${platform.name})', (tester) async {
      final manager = await _open(tester);
      for (final title in ['Note 1', 'Inner']) {
        final at = _left(tester, title);
        await _swipe(tester, title, 130);
        expect(manager.pinned.map((p) => p.title), [title]);
        expect(find.byType(PinnedSection), findsOneWidget);
        // Still in the folder, the row back in its place.
        expect(manager.currentPath, ['Outer']);
        expect(_left(tester, title), at);
        await _swipe(tester, title, 130);
        expect(manager.pinned, isEmpty);
      }
      await closeApp(tester);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('to the left all the way, it goes to the trash, with an undo', (
    tester,
  ) async {
    final manager = await _open(tester);
    for (final title in ['Note 1', 'Inner', 'paper.pdf']) {
      await _swipe(tester, title, -300);
      expect(_title(title), findsNothing);
    }
    expect(_title('Note 2'), findsOneWidget);
    expect(manager.pinned, isEmpty);
    expect(find.text('Moved to the trash'), findsOneWidget);
    await tester.tap(find.byType(SnackBarAction));
    await settle(tester, rounds: 20);
    expect(
      manager.nodes.map((n) => n.blockContent.content),
      contains('paper.pdf'),
    );
    await closeApp(tester);
  });

  testWidgets('to the left part of the way, nothing is deleted', (
    tester,
  ) async {
    await _open(tester);
    final at = _left(tester, 'Note 1');
    final gesture = await _slide(tester, 'Note 1', -150);
    expect(_left(tester, 'Note 1'), lessThan(at - 100));
    expect(find.byKey(const ValueKey('swipe-delete')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await settle(tester);
    expect(_left(tester, 'Note 1'), at);
    expect(find.byKey(const ValueKey('swipe-delete')), findsNothing);

    // A quick flick does not delete either.
    await tester.fling(_title('Note 1'), const Offset(-150, 0), 2000);
    await settle(tester);
    expect(_left(tester, 'Note 1'), at);

    // Far enough, then brought back.
    final back = await _slide(tester, 'Note 1', -300);
    await back.moveBy(const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await back.up();
    await settle(tester);
    expect(_left(tester, 'Note 1'), at);
    await closeApp(tester);
  });

  testWidgets('the edge of the screen, and a file, go to the folder above', (
    tester,
  ) async {
    final manager = await _open(tester);
    final y = tester.getCenter(_title('Note 1')).dy;
    await tester.dragFrom(Offset(10, y), const Offset(200, 0));
    await settle(tester);
    expect(manager.currentPath, isEmpty);
    expect(manager.pinned, isEmpty);

    // At the root there is nowhere to go: the edge is the row's too.
    final folder = tester.getCenter(_title('Outer')).dy;
    await tester.dragFrom(Offset(10, folder), const Offset(200, 0));
    await settle(tester, rounds: 20);
    expect(manager.pinned.map((p) => p.title), ['Outer']);

    await tester.tap(_title('Outer'));
    await settle(tester, rounds: 20);
    expect(manager.currentPath, ['Outer']);
    await _swipe(tester, 'paper.pdf', 200);
    expect(manager.currentPath, isEmpty);
    await closeApp(tester);
  });

  testWidgets('a scroll scrolls, and a row held is moved, not swiped', (
    tester,
  ) async {
    final manager = await _open(tester);
    await tester.dragFrom(
      tester.getCenter(_title('Note 3')),
      const Offset(30, -200),
    );
    await settle(tester);
    expect(_title('Inner'), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(_title('Note 5')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(manager.isDragging, isTrue);
    expect(find.byKey(const ValueKey('swipe-delete')), findsNothing);
    await gesture.up();
    await settle(tester);
    await closeApp(tester);
  });

  testWidgets('a slow start is still a swipe', (tester) async {
    final manager = await _open(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(_title('Note 1')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 13; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(manager.isDragging, isFalse);
    await gesture.up();
    await settle(tester, rounds: 20);
    expect(manager.pinned.map((p) => p.title), ['Note 1']);
    await closeApp(tester);
  });

  testWidgets('an image kept in a folder is a row of the list (#272)', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('cephal_list_image');
    addTearDown(() => dir.deleteSync(recursive: true));
    AttachmentStore.instance = AttachmentStore(dir.path);
    final manager = await _open(tester, atRoot: true);
    await tester.runAsync(() async {
      final source = File('${dir.path}/beach.png')..writeAsBytesSync(_png);
      final here = await AttachmentStore.instance.import(source.path);
      await addBlock(BlockType.image, here, null);
      await addBlock(BlockType.image, 'gone.png', null);
      await addBlock(BlockType.note, 'After', null);
      await manager.refreshCurrentView();
    });
    await settle(tester);
    expect(tester.takeException(), isNull);
    final heights = {
      for (final title in ['beach.png', 'gone.png', 'After'])
        tester
            .getSize(
              find.ancestor(of: _title(title), matching: find.byType(ListTile)),
            )
            .height,
    };
    expect(heights.reduce(math.max), lessThan(120));
    await _swipe(tester, 'beach.png', -300);
    expect(_title('beach.png'), findsNothing);
    expect(_title('After'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('no slide in the grid', (tester) async {
    await _open(tester, grid: true);
    expect(find.byType(TileSwipe), findsNothing);
    await closeApp(tester);
  });

  testWidgets('no slide on a computer', (tester) async {
    await _open(tester);
    expect(find.byType(TileSwipe), findsNothing);
    await closeApp(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
