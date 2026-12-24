import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/block_node_tile.dart';
import 'package:Cephal/components/create_note_drop_zone.dart';
import 'package:Cephal/components/drag_auto_scroll.dart';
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

/// The list scrolls while a tile is dragged near its top or bottom: every
/// folder can be reached, not only those on the screen.
late Database db;

/// The root of a phone's home screen: 30 folders, then [title].
Future<(HomeStateManager, String)> _open(
  WidgetTester tester, {
  BlockType type = BlockType.note,
  String title = 'Zebra',
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late HomeStateManager manager;
  late String id;
  await tester.runAsync(() async {
    for (var i = 1; i <= 30; i++) {
      await addBlock(
        BlockType.folder,
        'Folder ${i.toString().padLeft(2, '0')}',
        null,
      );
    }
    id = await addBlock(type, title, null);
    manager = HomeStateManager();
    await Future<void>.delayed(const Duration(milliseconds: 100));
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
  return (manager, id);
}

final _list = find.byType(BlockListView);
Finder _tile(String title) =>
    find.descendant(of: _list, matching: find.text(title));

ScrollPosition _position(WidgetTester tester) =>
    tester
        .state<ScrollableState>(
          find.descendant(of: _list, matching: find.byType(Scrollable)).first,
        )
        .position;

Future<TestGesture> _take(WidgetTester tester, String title) async {
  final gesture = await tester.startGesture(tester.getCenter(_tile(title)));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  return gesture;
}

/// Lets [time] pass, frame by frame, the pointer still.
Future<void> _hold(WidgetTester tester, Duration time) async {
  for (var t = Duration.zero; t < time; t += const Duration(milliseconds: 16)) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<String?> _parentOf(WidgetTester tester, String id) async =>
    (await tester.runAsync(
          () => db.query('block', where: 'id = ?', whereArgs: [id]),
        ))!.single['parent_id']
        as String?;

/// The id of the folder drawn at [at].
String _folderAt(WidgetTester tester, Offset at) {
  for (final e in find.byType(BlockNodeTile).evaluate()) {
    final box = e.renderObject! as RenderBox;
    if ((box.localToGlobal(Offset.zero) & box.size).contains(at)) {
      return (e.widget as BlockNodeTile).node.id;
    }
  }
  fail('no folder at $at');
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

  testWidgets('held at the top, a note goes up to the first folders, and into '
      'the one under the finger, which did not move', (tester) async {
    final (_, note) = await _open(tester);
    // Read again each time: a rebuild may give the list another one.
    ScrollPosition position() => _position(tester);
    position().jumpTo(position().maxScrollExtent);
    await settle(tester);
    final start = position().pixels;
    expect(start, greaterThan(400));
    expect(_tile('Folder 01'), findsNothing);

    final gesture = await _take(tester, 'Zebra');
    await _hold(tester, const Duration(milliseconds: 500));
    expect(position().pixels, start, reason: 'taken, not moved');
    final top = tester.getRect(_list).topLeft + const Offset(100, 40);
    await gesture.moveTo(top);
    await _hold(tester, const Duration(milliseconds: 300));
    expect(position().pixels, lessThan(start));
    // The tile itself is off the screen by then: it goes on.
    await _hold(tester, const Duration(seconds: 8));
    expect(position().pixels, 0);
    expect(_tile('Zebra'), findsNothing);
    expect(_tile('Folder 01'), findsOneWidget);
    final target = _folderAt(tester, top);
    await gesture.up();
    await settle(tester);
    expect(await _parentOf(tester, note), target);
    await closeApp(tester);
  });

  testWidgets('held at the bottom, it goes down; in the middle or let go, it '
      'stops', (tester) async {
    await _open(tester);
    // Read again each time: a rebuild may give the list another one.
    ScrollPosition position() => _position(tester);
    expect(position().pixels, 0);
    final gesture = await _take(tester, 'Folder 03');
    final box = tester.getRect(_list);
    await gesture.moveTo(box.bottomCenter - const Offset(0, 30));
    await _hold(tester, const Duration(milliseconds: 500));
    final reached = position().pixels;
    expect(reached, greaterThan(50));
    // Closer to the edge, faster.
    await gesture.moveTo(box.bottomCenter - const Offset(0, 80));
    await _hold(tester, const Duration(milliseconds: 500));
    expect(position().pixels - reached, lessThan(reached));

    await gesture.moveTo(box.center);
    await tester.pump(const Duration(milliseconds: 16));
    final still = position().pixels;
    await _hold(tester, const Duration(milliseconds: 500));
    expect(position().pixels, still);
    await gesture.moveTo(box.bottomCenter - const Offset(0, 30));
    await _hold(tester, const Duration(milliseconds: 100));
    await gesture.moveTo(box.bottomCenter + const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 16));
    final outside = position().pixels;
    await _hold(tester, const Duration(milliseconds: 300));
    expect(position().pixels, outside, reason: 'off the list');
    await gesture.up();
    await settle(tester);
    await closeApp(tester);
  });

  testWidgets('over "Create a note", the list does not scroll; above it, it '
      'does', (tester) async {
    await _open(
      tester,
      type: BlockType.webbookmark,
      title: 'https://zebra.example',
    );
    // Read again each time: a rebuild may give the list another one.
    ScrollPosition position() => _position(tester);
    position().jumpTo(position().maxScrollExtent);
    await settle(tester);
    final tile = find.byType(BlockNodeTile).last;
    final gesture = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(const Duration(seconds: 1));
    final box = tester.getRect(_list);
    // Up first: there is something left below.
    await gesture.moveTo(box.topCenter + const Offset(0, 20));
    await _hold(tester, const Duration(milliseconds: 600));
    final up = position().pixels;
    expect(up, lessThan(position().maxScrollExtent));
    await gesture.moveTo(
      box.bottomCenter - const Offset(0, CreateNoteDropZone.room / 2),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await _hold(tester, const Duration(milliseconds: 400));
    expect(position().pixels, up);
    await gesture.moveTo(
      box.bottomCenter -
          const Offset(0, CreateNoteDropZone.room + DragAutoScroll.zone / 3),
    );
    await _hold(tester, const Duration(milliseconds: 200));
    expect(position().pixels, greaterThan(up));
    await gesture.moveTo(box.center);
    await gesture.up();
    await settle(tester);
    await closeApp(tester);
  });
}
