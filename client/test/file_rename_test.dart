import 'dart:io';

import 'package:Cephal/components/block_node_tile.dart';
import 'package:Cephal/components/file_rename.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_handler/share_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Renaming an image, a PDF or a file that is not in a note (#251).

late Database db;
late Directory dir;

Future<void> _openDatabase() async {
  dir = await Directory.systemTemp.createTemp('cephal-file-rename-test-');
  AttachmentStore.instance = AttachmentStore(dir.path);
  db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: BlockDatabase.schemaVersion,
      onCreate: BlockDatabase.onCreate,
    ),
  );
  BlockDatabase.useDatabaseForTesting(db);
  FileNames.instance = FileNames();
}

Future<void> _closeDatabase() async {
  BlockDatabase.useDatabaseForTesting(null);
  await db.close();
  await dir.delete(recursive: true);
}

/// A media block made from a file named [name], at the home level.
Future<(String, String)> _media(String name, BlockType type) async {
  final source = File('${dir.path}/$name');
  await source.writeAsBytes(const [1, 2, 3]);
  final id = await CaptureService().addMedia(source.path, type, index: false);
  final content = await BlockContentDatabase.instance.selectBlockContent(id);
  return (id, content.content!);
}

Future<String?> _chosen(String id) =>
    BlockPropertyDatabase.getValue(db, id, BlockPropertyDatabase.keyFileName);

void main() {
  sqfliteFfiInit();

  group('names', () {
    test('the extension is kept apart', () {
      expect(FileNames.extensionOf('scan.PDF'), '.PDF');
      expect(FileNames.extensionOf('archive.tar.gz'), '.gz');
      expect(FileNames.extensionOf('README'), '');
      expect(FileNames.extensionOf('.env'), '');
      expect(FileNames.baseOf('scan.pdf'), 'scan');
      expect(FileNames.storedName('attachments/x/IMG_1.jpg'), 'IMG_1.jpg');
    });

    test('what was typed gets the extension, never twice', () {
      expect(FileNames.withExtension('  Lease ', '.pdf'), 'Lease.pdf');
      expect(FileNames.withExtension('Lease.PDF', '.pdf'), 'Lease.pdf');
      expect(FileNames.withExtension('notes', ''), 'notes');
    });
  });

  group('stored', () {
    setUp(_openDatabase);
    tearDown(_closeDatabase);

    test('the new name is shown and found; the file is not touched', () async {
      final (id, reference) = await _media('scan_2026.pdf', BlockType.document);
      final names = FileNames.instance;
      expect(names.of(id, reference), 'scan_2026.pdf');

      await names.rename(id, reference, 'Lease 2027.pdf');
      expect(names.of(id, reference), 'Lease 2027.pdf');
      expect(await _chosen(id), 'Lease 2027.pdf');
      expect(
        File(AttachmentStore.instance.resolve(reference)).existsSync(),
        isTrue,
      );
      expect(reference, endsWith('/scan_2026.pdf'), reason: 'same reference');

      final found = await BlockContentDatabase.instance.searchBlocks('lease');
      expect(found.map((r) => r.blockId), contains(id));
      expect(
        found.firstWhere((r) => r.blockId == id).content,
        'Lease 2027.pdf',
      );

      // Read again by another start of the app.
      final fresh = FileNames();
      var told = 0;
      fresh.addListener(() => told++);
      expect(fresh.of(id, reference), 'scan_2026.pdf', reason: 'not read yet');
      for (var i = 0; i < 50 && told == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(fresh.of(id, reference), 'Lease 2027.pdf');
      fresh.dispose();
    });

    test('back to the stored name, or empty: the chosen one goes', () async {
      final (id, reference) = await _media('IMG_2043.jpg', BlockType.image);
      await FileNames.instance.rename(id, reference, 'Beach.jpg');
      await FileNames.instance.rename(id, reference, 'IMG_2043.jpg');
      expect(await _chosen(id), isNull);
      await FileNames.instance.rename(id, reference, 'Beach.jpg');
      await FileNames.instance.rename(id, reference, '  ');
      expect(await _chosen(id), isNull);
      expect(FileNames.instance.of(id, reference), 'IMG_2043.jpg');
    });

    test('a file shared is known, to be renamed at once', () async {
      SharedPreferences.setMockInitialValues({});
      final pdf = File('${dir.path}/scan.pdf')..writeAsBytesSync(const [1]);
      final zip = File('${dir.path}/photos.zip')..writeAsBytesSync(const [2]);
      final one = await CaptureService().handleShared(
        SharedMedia(
          attachments: [
            SharedAttachment(path: pdf.path, type: SharedAttachmentType.file),
          ],
        ),
      );
      expect(one.fileIds, hasLength(1));
      final content = await BlockContentDatabase.instance.selectBlockContent(
        one.fileIds.single,
      );
      expect(content.content, endsWith('/scan.pdf'));

      final two = await CaptureService().handleShared(
        SharedMedia(
          attachments: [
            SharedAttachment(path: pdf.path, type: SharedAttachmentType.file),
            SharedAttachment(path: zip.path, type: SharedAttachmentType.file),
          ],
        ),
      );
      expect(two.fileIds, hasLength(2), reason: 'no Rename for several');
    });
  });

  group('dialog', () {
    Future<Future<String?> Function()> show(
      WidgetTester tester,
      String name,
    ) async {
      String? picked;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    picked = await showDialog<String>(
                      context: context,
                      builder: (_) => RenameFileDialog(name: name),
                    );
                    closed = true;
                  },
                  child: const Text('open'),
                ),
          ),
        ),
      );
      return () async {
        expect(closed, isTrue);
        return picked;
      };
    }

    testWidgets('the name selected, the extension apart, Enter renames', (
      tester,
    ) async {
      final result = await show(tester, 'scan_2026.pdf');
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Rename the file'), findsOneWidget);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('rename-file-field')),
      );
      expect(field.controller!.text, 'scan_2026');
      expect(field.controller!.selection.start, 0);
      expect(field.controller!.selection.end, 'scan_2026'.length);
      expect(find.text('.pdf'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('rename-file-field')),
        '',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('rename-file-ok')))
            .onPressed,
        isNull,
        reason: 'no empty name',
      );

      await tester.enterText(
        find.byKey(const ValueKey('rename-file-field')),
        'Lease 2027',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await result(), 'Lease 2027.pdf');
    });
  });

  group('home', () {
    /// Lets the database work (real) and the widgets (in the test's time)
    /// run in turn.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    }

    Future<BlockNode> tile(
      WidgetTester tester,
      String name,
      BlockType type,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late (String, String) made;
      await tester.runAsync(() async {
        await _openDatabase();
        made = await _media(name, type);
      });
      addTearDown(() => tester.runAsync(_closeDatabase));
      final (id, reference) = made;
      final now = DateTime(2026, 12, 21);
      final node = BlockNode.fromBlockAndContent(
        Block(
          id: id,
          parentId: null,
          type: type,
          order: 1,
          createdAt: now,
          updatedAt: now,
        ),
        (await tester.runAsync(
          () => BlockContentDatabase.instance.selectBlockContent(id),
        ))!,
      );
      expect(node.blockContent.content, reference);
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => HomeStateManager(),
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 260,
                height: 260,
                child: BlockNodeTile(
                  node: node,
                  onDelete: (_) async {},
                  onTap: (_, _, {node}) async {},
                  onMove: (_) async {},
                  order: 0,
                  isGridView: true,
                  onDroppedOntoFolder: (_, _) async {},
                  onDroppedToRoot: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      return node;
    }

    testWidgets('an image opens whole; its name in the bar renames it', (
      tester,
    ) async {
      final node = await tile(tester, 'IMG_2043.jpg', BlockType.image);
      expect(find.text('IMG_2043.jpg'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('open-image-${node.id}')));
      await settle(tester);
      expect(find.byKey(const ValueKey('file-title')), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('file-title')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('rename-file-field')),
        'Beach',
      );
      await tester.tap(find.byKey(const ValueKey('rename-file-ok')));
      await settle(tester);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Beach.jpg'),
        ),
        findsOneWidget,
      );

      await tester.pageBack();
      await settle(tester);
      expect(find.text('Beach.jpg'), findsOneWidget, reason: 'the tile too');
      expect(await tester.runAsync(() => _chosen(node.id)), 'Beach.jpg');
    });

    testWidgets('on a computer, a right click offers Rename', (tester) async {
      final node = await tile(tester, 'scan_2026.pdf', BlockType.document);
      await tester.tap(find.text('scan_2026.pdf'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu-rename')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('rename-file-field')),
        'Lease 2027',
      );
      await tester.tap(find.byKey(const ValueKey('rename-file-ok')));
      await settle(tester);
      expect(find.text('Lease 2027.pdf'), findsOneWidget);
      expect(await tester.runAsync(() => _chosen(node.id)), 'Lease 2027.pdf');
    });
  });
}
