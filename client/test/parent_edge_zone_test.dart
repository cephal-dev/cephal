import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/parent_edge_zone.dart';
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
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Out of a folder by the left edge (FR-4.15), on a phone's screen showing
/// Outer / Inner, which holds "Note A" and "Note B"; Outer also holds the
/// folder "Side".
late Database db;
late Map<String, String> ids;

Future<HomeStateManager> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  await tester.runAsync(() async {
    final outer = await addBlock(BlockType.folder, 'Outer', null);
    final inner = await addBlock(BlockType.folder, 'Inner', outer);
    final side = await addBlock(BlockType.folder, 'Side', outer);
    final a = await addBlock(BlockType.note, 'Note A', inner);
    await addBlock(BlockType.note, 'Note B', inner);
    ids = {'outer': outer, 'inner': inner, 'side': side, 'a': a};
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

Future<(String?, double)> _place(WidgetTester tester, String id) async {
  final row =
      (await tester.runAsync(
        () => db.query('block', where: 'id = ?', whereArgs: [id]),
      ))!.single;
  return (row['parent_id'] as String?, row['order'] as double);
}

/// Holds the tile [title], [grab] away from its centre.
Future<TestGesture> _take(
  WidgetTester tester,
  String title, {
  Offset? at,
}) async {
  final tile = find.descendant(
    of: find.byType(BlockListView),
    matching: find.text(title),
  );
  final gesture = await tester.startGesture(at ?? tester.getCenter(tile));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(0, 6));
  await tester.pump(const Duration(milliseconds: 50));
  return gesture;
}

Future<void> _moveTo(
  WidgetTester tester,
  TestGesture gesture,
  Offset to,
) async {
  await gesture.moveTo(to);
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final zone = find.byKey(ParentEdgeZone.zoneKey);
  final panel = find.byKey(ParentEdgeZone.panelKey);
  const edge = Offset(6, 420);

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

  testWidgets('let go on the edge, a note goes to the folder above, and Undo '
      'puts it back in its place', (tester) async {
    final manager = await _open(tester);
    final before = await _place(tester, ids['a']!);
    expect(zone, findsNothing);

    final gesture = await _take(tester, 'Note A');
    expect(zone, findsOneWidget);
    expect(panel, findsNothing);
    await _moveTo(tester, gesture, edge);
    expect(
      find.descendant(of: panel, matching: find.text('Outer')),
      findsOneWidget,
    );
    await gesture.up();
    await settle(tester);

    expect((await _place(tester, ids['a']!)).$1, ids['outer']);
    expect(manager.currentPath, ['Outer', 'Inner'], reason: 'we stay here');
    expect(manager.isDragging, isFalse);
    expect(zone, findsNothing);
    expect(find.text('Moved to “Outer”'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await _place(tester, ids['a']!), before);
    expect(find.text('Note A'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('away from the edge again, nothing is moved', (tester) async {
    final manager = await _open(tester);
    final before = await _place(tester, ids['a']!);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, edge);
    expect(panel, findsOneWidget);
    await _moveTo(tester, gesture, const Offset(300, 600));
    expect(panel, findsNothing);
    await tester.pump(ParentEdgeZone.hold);
    await gesture.up();
    await settle(tester);
    expect(await _place(tester, ids['a']!), before);
    expect(manager.currentPath, ['Outer', 'Inner']);
    expect(manager.isDragging, isFalse);
    await closeApp(tester);
  });

  testWidgets('held on the edge, the folder above opens and the note goes '
      'into one of its folders', (tester) async {
    final manager = await _open(tester);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, edge);
    await tester.pump(ParentEdgeZone.hold);
    await settle(tester);
    expect(manager.currentPath, ['Outer']);
    expect(manager.isDragging, isTrue, reason: 'the drag goes on');
    expect(find.text('Let go to put it in “Outer”'), findsOneWidget);

    // Still on the edge: the next folder does not open by itself.
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump(ParentEdgeZone.hold * 2);
    await settle(tester);
    expect(manager.currentPath, ['Outer']);

    await _moveTo(tester, gesture, tester.getCenter(find.text('Side')));
    expect(
      find.byKey(ParentEdgeZone.hereKey),
      findsNothing,
      reason: 'the folder under it takes it',
    );
    await gesture.up();
    await settle(tester);
    expect((await _place(tester, ids['a']!)).$1, ids['side']);
    expect(manager.isDragging, isFalse);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('let go anywhere in the folder opened, the note goes into it', (
    tester,
  ) async {
    final manager = await _open(tester);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, edge);
    await tester.pump(ParentEdgeZone.hold);
    await settle(tester);
    await _moveTo(tester, gesture, const Offset(300, 640));
    expect(find.byKey(ParentEdgeZone.hereKey), findsOneWidget);
    await gesture.up();
    await settle(tester);
    expect((await _place(tester, ids['a']!)).$1, ids['outer']);
    expect(find.text('Moved to “Outer”'), findsOneWidget);
    expect(find.text('Note A'), findsOneWidget);
    expect(manager.isDragging, isFalse);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('two levels up, to the root, where there is no edge', (
    tester,
  ) async {
    final manager = await _open(tester);
    final gesture = await _take(tester, 'Note A');
    for (final path in [
      ['Outer'],
      <String>[],
    ]) {
      await _moveTo(tester, gesture, const Offset(300, 640));
      await _moveTo(tester, gesture, edge);
      await tester.pump(ParentEdgeZone.hold);
      await settle(tester);
      expect(manager.currentPath, path);
    }
    expect(zone, findsNothing);
    await _moveTo(tester, gesture, const Offset(300, 640));
    await gesture.up();
    await settle(tester);
    expect((await _place(tester, ids['a']!)).$1, isNull);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  Finder crumb(String name) =>
      find.descendant(of: find.byType(Breadcrumb), matching: find.text(name));

  testWidgets('held on a folder of the path, it opens under the note, which '
      'goes into it there', (tester) async {
    final manager = await _open(tester);
    final before = await _place(tester, ids['a']!);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, tester.getCenter(crumb('Outer')));
    await tester.pump(ParentEdgeZone.hold);
    await settle(tester);
    expect(manager.currentPath, ['Outer']);
    expect(manager.isDragging, isTrue);
    expect(find.text('Side'), findsOneWidget, reason: 'its content shows');
    expect(find.byKey(ParentEdgeZone.hereKey), findsOneWidget);

    // Let go without moving, still over its name.
    await gesture.up();
    await settle(tester);
    expect((await _place(tester, ids['a']!)).$1, ids['outer']);
    expect(find.text('Moved to “Outer”'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await _place(tester, ids['a']!), before);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('the path then the edge, and the edge then the path', (
    tester,
  ) async {
    for (final edgeFirst in [false, true]) {
      final manager = await _open(tester);
      final gesture = await _take(tester, 'Note A');
      Future<void> byEdge() => _moveTo(tester, gesture, edge);
      Future<void> byPath(String name) =>
          _moveTo(tester, gesture, tester.getCenter(crumb(name)));
      await (edgeFirst ? byEdge() : byPath('Outer'));
      await tester.pump(ParentEdgeZone.hold);
      await settle(tester);
      expect(manager.currentPath, ['Outer']);

      await _moveTo(tester, gesture, const Offset(300, 640));
      await (edgeFirst ? byPath('Notes') : byEdge());
      await tester.pump(ParentEdgeZone.hold);
      await settle(tester);
      expect(manager.currentPath, isEmpty);
      expect(manager.isDragging, isTrue);

      // At the root, let go in the list or on its name.
      if (!edgeFirst) await _moveTo(tester, gesture, const Offset(300, 640));
      await gesture.up();
      await settle(tester);
      expect((await _place(tester, ids['a']!)).$1, isNull);
      expect(find.text('Moved to “Notes”'), findsOneWidget);
      expect(manager.isDragging, isFalse);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
      await tester.runAsync(() => db.delete('block'));
    }
  });

  testWidgets('two levels up at once by the path, then down into a folder', (
    tester,
  ) async {
    final manager = await _open(tester);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, tester.getCenter(crumb('Notes')));
    await tester.pump(ParentEdgeZone.hold);
    await settle(tester);
    expect(manager.currentPath, isEmpty);
    final outer = find.descendant(
      of: find.byType(BlockListView),
      matching: find.text('Outer'),
    );
    await _moveTo(tester, gesture, tester.getCenter(outer));
    expect(find.byKey(ParentEdgeZone.hereKey), findsNothing);
    await gesture.up();
    await settle(tester);
    expect((await _place(tester, ids['a']!)).$1, ids['outer']);
    await closeApp(tester);
  });

  testWidgets('passing over the path opens nothing', (tester) async {
    final manager = await _open(tester);
    final before = await _place(tester, ids['a']!);
    final gesture = await _take(tester, 'Note A');
    await _moveTo(tester, gesture, tester.getCenter(crumb('Outer')));
    expect(find.text('Let go to put it in “Outer”'), findsOneWidget);
    await _moveTo(tester, gesture, tester.getCenter(crumb('Inner')));
    expect(find.byKey(ParentEdgeZone.hereKey), findsNothing);
    await tester.pump(ParentEdgeZone.hold * 2);
    await settle(tester);
    expect(manager.currentPath, ['Outer', 'Inner']);
    await gesture.up();
    await settle(tester);
    expect(await _place(tester, ids['a']!), before);
    await closeApp(tester);
  });

  testWidgets('a tile taken by its left side does not go out by itself', (
    tester,
  ) async {
    await _open(tester);
    final before = await _place(tester, ids['a']!);
    final tile = tester.getCenter(find.text('Note A'));
    final gesture = await _take(tester, 'Note A', at: Offset(20, tile.dy));
    expect(panel, findsNothing);
    await tester.pump(ParentEdgeZone.hold);
    await gesture.up();
    await settle(tester);
    expect(await _place(tester, ids['a']!), before);
    await closeApp(tester);
  });
}
