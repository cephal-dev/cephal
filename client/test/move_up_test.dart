import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/components/create_note_drop_zone.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/move_dialog.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/home.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout, kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// Moving something up to a parent folder, on a phone screen (FR-4.3).
late Database db;

/// The home screen showing Outer / Inner, which holds [notes] notes.
Future<HomeStateManager> _open(
  WidgetTester tester, {
  int notes = 3,
  String? link,
  Key? boundary,
}) async {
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
    if (link != null) await addBlock(BlockType.webbookmark, link, inner);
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
  if (boundary != null) {
    // The whole screen, for a picture of it.
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: tester.widget(find.byType(MultiProvider)),
      ),
    );
    await settle(tester);
  }
  return manager;
}

Future<String?> _parentOf(WidgetTester tester, String title) async {
  late String? parent;
  await tester.runAsync(() async {
    final rows = await db.rawQuery(
      'SELECT b.parent_id AS p FROM block b JOIN block_content c '
      'ON c.block_id = b.id WHERE c.content = ?',
      [title],
    );
    parent = rows.single['p'] as String?;
  });
  return parent;
}

/// Holds the tile [title] and lets it go on the folder [crumb] of the path.
Future<void> _dragToCrumb(
  WidgetTester tester,
  String title,
  String crumb,
) async {
  final tile = find.descendant(
    of: find.byType(BlockListView),
    matching: find.text(title),
  );
  final gesture = await tester.startGesture(tester.getCenter(tile));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(0, 20));
  await tester.pump(const Duration(milliseconds: 200));
  final target = find.descendant(
    of: find.byType(Breadcrumb),
    matching: find.text(crumb),
  );
  expect(target, findsOneWidget, reason: 'the whole path shows while dragging');
  await gesture.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await settle(tester);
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

  for (final grid in [false, true]) {
    final view = grid ? 'grid' : 'list';

    testWidgets('a note is dragged to the parent folder ($view)', (
      tester,
    ) async {
      final manager = await _open(tester);
      if (grid != manager.isGridView) manager.toggleViewMode();
      await settle(tester);
      final outer = manager.currentPathIds.first;

      await _dragToCrumb(tester, 'Note 0', 'Outer');

      expect(await _parentOf(tester, 'Note 0'), outer);
      expect(manager.isDragging, isFalse);
      expect(find.byKey(const ValueKey('more-actions')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('a note is dragged to the root ($view)', (tester) async {
      final manager = await _open(tester);
      if (grid != manager.isGridView) manager.toggleViewMode();
      await settle(tester);

      await _dragToCrumb(tester, 'Note 1', 'Notes');

      expect(await _parentOf(tester, 'Note 1'), isNull);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });

    testWidgets('"Move to…" of the right-click menu moves a note ($view)', (
      tester,
    ) async {
      final manager = await _open(tester, notes: 1);
      if (grid != manager.isGridView) manager.toggleViewMode();
      await settle(tester);

      // No button on the tile: it is in the menu.
      expect(find.byTooltip('Move to…'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(BlockListView),
          matching: find.text('Note 0'),
        ),
        buttons: kSecondaryButton,
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('menu-move')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('move-to-root')));
      await settle(tester);

      expect(await _parentOf(tester, 'Note 0'), isNull);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    });
  }

  testWidgets('a link is dragged into a note, where it becomes a block, and '
      'Undo brings it back', (tester) async {
    const url = 'https://example.org/a';
    final manager = await _open(tester, notes: 1, link: url);
    final inner = manager.currentPathIds.last;
    final card = find.descendant(
      of: find.byType(BlockListView),
      matching: find.byType(BookmarkCard),
    );
    expect(card, findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 200));
    final note = find.descendant(
      of: find.byType(BlockListView),
      matching: find.text('Note 0'),
    );
    await gesture.moveTo(tester.getCenter(note));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await settle(tester);

    late String noteId;
    await tester.runAsync(() async {
      noteId =
          (await db.rawQuery(
                'SELECT b.id AS id FROM block b JOIN block_content c '
                "ON c.block_id = b.id WHERE c.content = 'Note 0'",
              )).single['id']
              as String;
    });
    expect(await _parentOf(tester, url), noteId);
    expect(card, findsNothing, reason: 'it left the folder');
    expect(manager.isDragging, isFalse);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await _parentOf(tester, url), inner);
    expect(card, findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('a link is dragged to the parent folder like a note', (
    tester,
  ) async {
    const url = 'https://example.org/b';
    final manager = await _open(tester, notes: 0, link: url);
    final outer = manager.currentPathIds.first;
    final card = find.descendant(
      of: find.byType(BlockListView),
      matching: find.byType(BookmarkCard),
    );
    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 200));
    final target = find.descendant(
      of: find.byType(Breadcrumb),
      matching: find.text('Outer'),
    );
    await gesture.moveTo(tester.getCenter(target));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await settle(tester);

    expect(await _parentOf(tester, url), outer);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('on a phone, a PDF goes into a note of another folder through '
      'its move button', (tester) async {
    late String pdf;
    late String other;
    await tester.runAsync(() async {
      other = await addBlock(BlockType.note, 'Elsewhere', null);
    });
    final manager = await _open(tester, notes: 0);
    await tester.runAsync(() async {
      pdf = await addBlock(
        BlockType.document,
        'attachments/report.pdf',
        manager.currentPathIds.last,
      );
      await manager.refreshCurrentView();
    });
    await settle(tester);

    await tester.tap(find.byKey(ValueKey('move-$pdf')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('move-into-note')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('switcher-field')),
      'Elsew',
    );
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    expect(await _parentOf(tester, 'attachments/report.pdf'), other);
    expect(find.byKey(ValueKey('move-$pdf')), findsNothing);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets('an image dragged to "Create a note" becomes a note named as '
      'the user named it', (tester) async {
    final manager = await _open(tester, notes: 1);
    final inner = manager.currentPathIds.last;
    late String image;
    await tester.runAsync(() async {
      image = await addBlock(
        BlockType.image,
        'attachments/x/IMG_0532.HEIC',
        inner,
      );
      await FileNames.instance.rename(
        image,
        'attachments/x/IMG_0532.HEIC',
        'Poster of the fair.HEIC',
      );
      await manager.refreshCurrentView();
    });
    await settle(tester);

    final tile = find.byKey(ValueKey('open-image-$image'));
    final gesture = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 200));
    final zone = find.byKey(CreateNoteDropZone.zoneKey);
    expect(zone, findsOneWidget, reason: 'shown while an image is dragged');
    await gesture.moveTo(tester.getCenter(zone));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await settle(tester, rounds: 20);

    late String? title;
    await tester.runAsync(() async {
      title =
          (await db.rawQuery(
                'SELECT c.content AS title FROM block b '
                'JOIN block_content c ON c.block_id = b.parent_id '
                'WHERE b.id = ?',
                [image],
              )).single['title']
              as String?;
    });
    expect(title, 'Poster of the fair');
    expect(find.byType(Editor), findsOneWidget, reason: 'the note opens');
    // Its message leaves the note by itself.
    expect(find.text('Note created'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(find.text('Note created'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  test('an image without a name of its own is named after its short text, '
      'else its file', () async {
    final database = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(database);
    addTearDown(() async {
      BlockDatabase.useDatabaseForTesting(db);
      await database.close();
    });
    Future<String> titleOf(String file, {String? text}) async {
      final id = await addBlock(BlockType.image, 'attachments/x/$file', null);
      if (text != null) {
        await BlockPropertyDatabase.setValue(
          database,
          id,
          BlockPropertyDatabase.keyExtractedText,
          text,
        );
      }
      final now = DateTime.now();
      return CreateNoteDropZone.titleFor(
        BlockNode(
          id: id,
          parentId: null,
          type: BlockType.image,
          order: 0,
          blockContent: BlockContentFactory.create(
            blockId: id,
            content: 'attachments/x/$file',
          ),
          children: [],
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    expect(await titleOf('IMG_1.png', text: 'Opening hours'), 'Opening hours');
    expect(await titleOf('IMG_2.png', text: 'word ' * 20), 'IMG_2');
    expect(await titleOf('IMG_3.png'), 'IMG_3');
    expect(await titleOf('8D2F0C1A-1B2C-4D5E-8F90-0123456789AB.png'), 'Image');
  });

  testWidgets('a PDF dragged to "Create a note" becomes a note named after '
      'it, which opens', (tester) async {
    final manager = await _open(tester, notes: 1);
    final inner = manager.currentPathIds.last;
    late String pdf;
    await tester.runAsync(() async {
      pdf = await addBlock(
        BlockType.document,
        'attachments/annual-report.pdf',
        inner,
      );
      await manager.refreshCurrentView();
    });
    await settle(tester);
    expect(find.byKey(CreateNoteDropZone.zoneKey), findsNothing);

    final tile = find.descendant(
      of: find.byType(BlockListView),
      matching: find.text('annual-report.pdf'),
    );
    final gesture = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 200));
    final zone = find.byKey(CreateNoteDropZone.zoneKey);
    expect(zone, findsOneWidget, reason: 'shown while a PDF is dragged');
    await gesture.moveTo(tester.getCenter(zone));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await settle(tester, rounds: 20);

    late Map<String, Object?> note;
    await tester.runAsync(() async {
      final parent =
          (await db.query(
            'block',
            where: 'id = ?',
            whereArgs: [pdf],
          )).single['parent_id'];
      note =
          (await db.rawQuery(
            'SELECT b.parent_id AS folder, c.content AS title FROM block b '
            'JOIN block_content c ON c.block_id = b.id WHERE b.id = ?',
            [parent],
          )).single;
    });
    expect(note['title'], 'annual-report');
    expect(find.byType(Editor), findsOneWidget, reason: 'the note opens');
    expect(note['folder'], inner);
    expect(manager.isDragging, isFalse);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  test('a PDF is named after its first line that reads as a title', () {
    expect(
      CreateNoteDropZone.pdfTitleFrom('\n 12 \nAnnual report 2026\nPage 1'),
      'Annual report 2026',
    );
    expect(CreateNoteDropZone.pdfTitleFrom(null), isNull);
    expect(CreateNoteDropZone.pdfTitleFrom('${'word ' * 40}\n'), isNull);
  });

  testWidgets('the dragged card sits under the pointer, its icon under it', (
    tester,
  ) async {
    await _open(tester, notes: 1);
    final tile = find.descendant(
      of: find.byType(BlockListView),
      matching: find.text('Note 0'),
    );
    // Grabbed far from the tile's top-left corner.
    final start = tester.getCenter(tile) + const Offset(60, 0);
    final gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(-40, 30));
    await tester.pump(const Duration(milliseconds: 200));

    final pointer = start + const Offset(-40, 30);
    final icon = find.byWidgetPredicate(
      (w) => w is Icon && w.icon == Icons.article_outlined && w.size == 18,
    );
    expect(icon, findsOneWidget);
    final centre = tester.getCenter(icon);
    expect((centre - pointer).distance, lessThan(4));

    await gesture.up();
    await settle(tester);
    await closeApp(tester);
  });

  testWidgets('a folder cannot go into itself or its sub-folders', (
    tester,
  ) async {
    final manager = await _open(tester, notes: 0);
    final outer = manager.currentPathIds.first;
    final inner = manager.currentPathIds.last;
    await tester.runAsync(() async {
      final node = (await manager.nodeById(outer))!;
      expect((await MoveDialog.targets(outer)).map((t) => t.folderId), [null]);
      await manager.moveNodeToParent(node, inner);
      await manager.moveNodeToParent(node, outer);
    });
    expect(await _parentOf(tester, 'Outer'), isNull);
    await closeApp(tester);
  });
}
