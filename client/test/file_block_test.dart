import 'dart:io';

import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/editor/blocks/file.dart' show FileCard;
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/app_localizations_en.dart';
import 'package:Cephal/l10n/app_localizations_fr.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/attachment_files.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Any file as an attachment (FR-9.12).
late Database db;
late Directory tmp;

Future<File> _file(String name, List<int> bytes) async {
  final dir = await Directory(p.join(tmp.path, 'src')).create(recursive: true);
  return File(p.join(dir.path, name)).writeAsBytes(bytes);
}

Future<String> _content(String blockId) async =>
    (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [blockId],
        )).single['content']
        as String;

void main() {
  sqfliteFfiInit();

  group('kinds', () {
    test('a file becomes an image, a PDF or a file block', () {
      expect(FileKinds.blockTypeFor('/a/Photo.JPG'), BlockType.image);
      expect(FileKinds.blockTypeFor('report.pdf'), BlockType.document);
      expect(FileKinds.blockTypeFor('budget.xlsx'), BlockType.file);
      expect(FileKinds.blockTypeFor('README'), BlockType.file);
      expect(FileKinds.blockTypeFor('.bashrc'), BlockType.file);
    });

    test('the kind of a file comes from its extension', () {
      expect(FileKinds.kindOf('song.MP3'), FileKind.audio);
      expect(FileKinds.kindOf('archive.tar.gz'), FileKind.archive);
      expect(FileKinds.kindOf('data.csv'), FileKind.spreadsheet);
      expect(FileKinds.kindOf('unknown.xyz'), FileKind.other);
      expect(FileKinds.kindOf(r'C:\dir.d\noext'), FileKind.other);
    });

    test('attachment types', () {
      expect(BlockType.file.isAttachment, isTrue);
      expect(BlockType.document.isAttachment, isTrue);
      expect(BlockType.audio.isAttachment, isTrue);
      expect(BlockType.paragraph.isAttachment, isFalse);
      expect(attachmentTypesSql, "('image', 'document', 'file', 'audio')");
    });

    test('sizes read in the app language', () {
      final en = AppLocalizationsEn();
      final fr = AppLocalizationsFr();
      expect(FileAttachment.formatSize(en, 512), '512 B');
      expect(FileAttachment.formatSize(en, 1536), '1.5 KB');
      expect(FileAttachment.formatSize(fr, 1536), '1,5 Ko');
      expect(FileAttachment.formatSize(en, 12 * 1024 * 1024), '12 MB');
      expect(FileAttachment.formatSize(fr, 3 * 1024 * 1024 * 1024), '3,0 Go');
    });
  });

  group('Markdown', () {
    test('a whole-line link to a local file is a file block', () {
      final doc = MarkdownParser.parse(
        '[budget.xlsx](attachments/x1/budget.xlsx)\n\n'
        '[Other note](Other%20note.md)\n\n'
        '[site](https://example.com/page.zip)\n\n'
        '[report](files/report.pdf)\n',
      );
      expect(doc.blocks.map((b) => (b.type, b.text)), [
        (BlockType.file, 'attachments/x1/budget.xlsx'),
        (BlockType.paragraph, '[Other note](Other%20note.md)'),
        (BlockType.paragraph, '[site](https://example.com/page.zip)'),
        (BlockType.document, 'files/report.pdf'),
      ]);
    });

    test('a pasted file link stays text', () {
      final doc = MarkdownParser.parse('[a.zip](attachments/x/a.zip)\n');
      expect(doc.pasteBlocks.single.type, BlockType.paragraph);
    });
  });

  group('storage', () {
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('cephal_file_');
      AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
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
      await tmp.delete(recursive: true);
    });

    test('a file is copied in and found by its name and text', () async {
      final source = await _file(
        'Meeting notes.txt',
        'Quarterly roadmap with the zeppelin team'.codeUnits,
      );
      final id = await CaptureService().addMedia(
        source.path,
        BlockType.file,
        index: false,
      );
      final reference = await _content(id);
      expect(reference, startsWith('attachments/'));
      expect(reference, endsWith('/Meeting notes.txt'));

      await MediaIndexer.index(id, BlockType.file, reference);
      final byText = await BlockContentDatabase.instance.searchBlocks(
        'zeppelin',
      );
      expect(byText.map((r) => r.blockId), [id]);
      final byName = await BlockContentDatabase.instance.searchBlocks(
        'meeting',
      );
      expect(byName.map((r) => (r.blockId, r.blockType)), [(id, 'file')]);
      // Found by what it holds, never by its stored reference.
      expect(
        await BlockContentDatabase.instance.searchBlocks('attachments'),
        isEmpty,
      );
    });

    test('a binary file is found by its name only', () async {
      final source = await _file('holiday.zip', [0x50, 0x4b, 3, 4, 0, 0]);
      final id = await CaptureService().addMedia(
        source.path,
        BlockType.file,
        index: false,
      );
      final text = await MediaIndexer.index(
        id,
        BlockType.file,
        await _content(id),
      );
      expect(text, 'holiday.zip');
    });

    test(
      'a file goes to the trash with its file, which a purge deletes',
      () async {
        final source = await _file('plan.dwg', [1, 2, 3]);
        final id = await CaptureService().addMedia(
          source.path,
          BlockType.file,
          index: false,
        );
        final reference = await _content(id);
        final path = AttachmentStore.instance.resolve(reference);

        await TrashService.instance.moveToTrash(id);
        expect(File(path).existsSync(), isTrue);
        final trashed = await db.query('trash_attachment');
        expect(trashed.single['reference'], reference);

        final item = (await TrashService.instance.list()).single;
        await TrashService.instance.restore(item.id);
        expect(await _content(id), reference);

        await TrashService.instance.moveToTrash(id);
        final again = (await TrashService.instance.list()).single;
        await TrashService.instance.purge(again.id);
        expect(File(path).existsSync(), isFalse);
      },
    );

    test('sync asks for the file of a file block it lacks', () async {
      final source = await _file('slides.key', [9, 9]);
      final id = await CaptureService().addMedia(
        source.path,
        BlockType.file,
        index: false,
      );
      final reference = await _content(id);
      await File(AttachmentStore.instance.resolve(reference)).delete();
      final files = AttachmentFiles(db, AttachmentStore.instance);
      expect(await files.missing(), [reference]);
    });

    test('the Markdown export links the file', () async {
      BlockNode node(BlockType type, String text) => BlockNode(
        id: text,
        parentId: 'n',
        type: type,
        order: 0,
        blockContent: BlockContentFactory.create(blockId: text, content: text),
        children: [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final markdown = MarkdownExporter.note([
        node(BlockType.heading1, 'Budget'),
        node(BlockType.file, 'attachments/x1/budget 2026.xlsx'),
      ], mediaPath: (r) => r.replaceAll(' ', '%20'));
      expect(
        markdown.trim().split('\n').last,
        '[budget 2026.xlsx](attachments/x1/budget%202026.xlsx)',
      );
    });
  });

  group('card', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('cephal_card_');
      AttachmentStore.instance = AttachmentStore(dir.path);
      final file = File(p.join(dir.path, 'attachments', 'a1', 'Budget.xlsx'));
      await file.create(recursive: true);
      await file.writeAsBytes(List.filled(2048, 7));
    });

    tearDown(() async {
      FileAttachment.opener = null;
      await dir.delete(recursive: true);
    });

    Widget app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

    testWidgets('shows the name and size, a tap opens the file', (
      tester,
    ) async {
      final opened = <String>[];
      FileAttachment.opener = (path) async {
        opened.add(path);
        return true;
      };
      var removed = 0;
      await tester.runAsync(() async {
        await tester.pumpWidget(
          app(
            FileCard(
              reference: 'attachments/a1/Budget.xlsx',
              state: AttachmentState.here,
              onRemove: () => removed++,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(find.text('Budget.xlsx'), findsOneWidget);
      expect(find.text('2.0 KB · Tap to open'), findsOneWidget);
      expect(find.byIcon(Icons.table_chart_outlined), findsOneWidget);
      expect(find.byKey(const ValueKey('file-save-copy')), findsOneWidget);

      await tester.tap(find.text('Budget.xlsx'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(opened, [p.join(dir.path, 'attachments/a1/Budget.xlsx')]);

      await tester.tap(find.byTooltip('Remove'));
      expect(removed, 1);
    });

    testWidgets('a file that cannot open says so', (tester) async {
      FileAttachment.opener = (_) async => false;
      await tester.pumpWidget(
        app(
          const FileCard(
            reference: 'attachments/a1/Budget.xlsx',
            state: AttachmentState.here,
          ),
        ),
      );
      await tester.tap(find.text('Budget.xlsx'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.text('No app could open this file'), findsOneWidget);
    });

    testWidgets('waiting for sync: no tap, no save', (tester) async {
      final opened = <String>[];
      FileAttachment.opener = (path) async {
        opened.add(path);
        return true;
      };
      await tester.pumpWidget(
        app(
          const FileCard(
            reference: 'attachments/zz/Later.zip',
            state: AttachmentState.waiting,
          ),
        ),
      );
      expect(find.text('Waiting for sync'), findsOneWidget);
      expect(find.byKey(const ValueKey('file-save-copy')), findsNothing);
      await tester.tap(find.text('Later.zip'));
      expect(opened, isEmpty);
    });
  });
}
