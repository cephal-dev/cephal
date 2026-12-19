import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/web/web_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:share_handler/share_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late Directory tmp;
final capture = CaptureService();

Future<List<Map<String, Object?>>> _children(String parentId) => db.query(
  'block',
  where: 'parent_id = ?',
  whereArgs: [parentId],
  orderBy: '"order" ASC',
);

Future<String?> _content(String blockId) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
  return rows.single['content'] as String?;
}

Future<File> _file(String name, [List<int> bytes = const [1, 2, 3]]) async {
  final dir = await Directory(p.join(tmp.path, 'src')).create(recursive: true);
  return File(p.join(dir.path, name)).writeAsBytes(bytes);
}

/// A one-page PDF showing [text] (ASCII) in Helvetica, written by hand.
Future<File> _pdfWithText(String name, String text) async {
  final content = 'BT /F1 14 Tf 72 720 Td ($text) Tj ET';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = pdf.length;
  pdf.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xref\n%%EOF\n',
  );
  return _file(name, ascii.encode(pdf.toString()));
}

void main() {
  sqfliteFfiInit();
  // PDFium through pdfrx's plain Dart set-up: no Flutter plugin in tests.
  MediaIndexer.initializePdf = pdfrxInitialize;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cephal_capture_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    // Shared pages stay bookmarks unless a test turns the capture on.
    SharedPreferences.setMockInitialValues({'webCapture.shared': false});
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await tmp.delete(recursive: true);
  });

  group('splitText', () {
    test('first non-empty line is the title, the rest are paragraphs', () {
      final parts = CaptureService.splitText(
        '\n  Title \n\nline 1\r\nline 2\n',
      );

      expect(parts.title, 'Title');
      expect(parts.paragraphs, ['line 1', 'line 2']);
    });

    test('removes brackets that would break a [[link]]', () {
      expect(CaptureService.splitText('A [[b]] c').title, 'A b c');
    });

    test('keeps the whole first line when it is too long for a title', () {
      final long = 'word ' * 30;

      final parts = CaptureService.splitText('$long\nnext');

      expect(parts.title.length, lessThanOrEqualTo(80));
      expect(parts.paragraphs.first, long.trim());
      expect(parts.paragraphs.last, 'next');
    });

    test('empty text gives an empty title', () {
      expect(CaptureService.splitText('  \n ').title, isEmpty);
    });
  });

  group('inbox', () {
    test('is created once at the root and found again', () async {
      final first = await capture.ensureInbox();
      final second = await capture.ensureInbox();

      expect(second, first);
      final row =
          (await db.query('block', where: 'id = ?', whereArgs: [first])).single;
      expect(row['type'], 'folder');
      expect(row['parent_id'], isNull);
      expect(await _content(first), 'Inbox');
    });

    test('is still found after being renamed', () async {
      final id = await capture.ensureInbox();
      await db.update(
        'block_content',
        {'content': 'Mes captures'},
        where: 'block_id = ?',
        whereArgs: [id],
      );

      expect(await capture.ensureInbox(), id);
    });
  });

  group('nextOrder', () {
    test('places a new block after the last child, starting at 1', () async {
      final inbox = await capture.ensureInbox();

      expect(await capture.nextOrder(inbox), 1);

      await capture.createNote('First', parentId: inbox);
      await capture.createNote('Second', parentId: inbox);

      expect(await capture.nextOrder(inbox), 3);
    });

    test('works for the root', () async {
      await capture.ensureInbox();

      expect(await capture.nextOrder(null), 2);
    });
  });

  group('createNote', () {
    test('builds a titled note with paragraphs inside the inbox', () async {
      final id = await capture.createNote('Idea\nfirst line\nsecond #tag');

      final inbox = await capture.ensureInbox();
      final note =
          (await db.query('block', where: 'id = ?', whereArgs: [id])).single;
      expect(note['parent_id'], inbox);
      expect(note['type'], 'note');
      expect(await _content(id), 'Idea');

      final children = await _children(id);
      expect(children.map((c) => c['type']), [
        'heading1',
        'paragraph',
        'paragraph',
      ]);
      expect(await _content(children[0]['id'] as String), 'Idea');
      expect(await _content(children[2]['id'] as String), 'second #tag');

      final tags = await db.query('block_tags');
      expect(tags.single['tag'], 'tag');
    });

    test('the content is searchable', () async {
      await capture.createNote('Idea\nbanana split');

      final results = await BlockContentDatabase.instance.searchBlocks(
        'banana',
      );

      expect(results, isNotEmpty);
    });

    test('a title that is already used gets a suffix', () async {
      final first = await capture.createNote('Same');
      final second = await capture.createNote('same');

      expect(await _content(first), 'Same');
      expect(await _content(second), 'same (2)');
    });

    test('links to existing notes are indexed', () async {
      final target = await capture.createNote('Target');
      final source = await capture.createNote('Source\nsee [[Target]]');

      final links = await db.query('links');
      expect(links.single['target_note_id'], target);
      final paragraph = (await _children(source)).last['id'];
      expect(links.single['source_block_id'], paragraph);
    });
  });

  group('addMedia', () {
    test('copies the file and stores a relative reference', () async {
      final source = await _file('photo.png');

      final id = await capture.addMedia(
        source.path,
        BlockType.image,
        index: false,
      );

      final reference = await _content(id);
      expect(AttachmentStore.isManaged(reference!), isTrue);
      expect(
        File(AttachmentStore.instance.resolve(reference)).existsSync(),
        isTrue,
      );
    });

    test('later saves of the block keep the extracted text indexed', () async {
      final source = await _file('scan.png');
      final id = await capture.addMedia(
        source.path,
        BlockType.image,
        index: false,
      );
      await BlockContentDatabase.instance.indexExtractedText(id, 'invoice 42');

      final block = (await BlockDatabase.instance.getBlockById(id))!;
      final content = await BlockContentDatabase.instance.selectBlockContent(
        id,
      );
      await BlockContentDatabase.instance.updateBlockContent(content, block);

      expect(
        await BlockContentDatabase.instance.searchBlocks('invoice'),
        isNotEmpty,
      );
    });

    test('the file reference is not searchable', () async {
      final source = await _file('photo.png');
      await capture.addMedia(source.path, BlockType.image, index: false);

      expect(
        await BlockContentDatabase.instance.searchBlocks('attachments'),
        isEmpty,
      );
    });
  });

  group('handleShared', () {
    test('a URL becomes a bookmark, other text a note', () async {
      final url = await capture.handleShared(
        SharedMedia(content: 'https://example.com/page'),
      );
      final text = await capture.handleShared(
        SharedMedia(content: 'Hello\nworld'),
      );

      expect((url.bookmarks, url.notes), (1, 0));
      expect((text.bookmarks, text.notes), (0, 1));
      final inbox = await capture.ensureInbox();
      final types = (await _children(inbox)).map((c) => c['type']);
      expect(types, ['webbookmark', 'note']);
    });

    test('a page shared with its title, as Firefox and Chrome do, is a '
        'bookmark', () async {
      for (final shared in [
        'https://example.com/a\nExample page',
        'Example page\nhttps://example.com/a',
        'https://example.com/a\r\nExample page\n',
      ]) {
        expect(CaptureService.sharedPage(shared), 'https://example.com/a');
      }
      final result = await capture.handleShared(
        SharedMedia(content: 'https://example.com/a\nExample page'),
      );
      expect((result.bookmarks, result.notes), (1, 0));
      final inbox = await capture.ensureInbox();
      final bookmark = (await _children(inbox)).last;
      expect(bookmark['type'], 'webbookmark');
      expect(await _content(bookmark['id'] as String), 'https://example.com/a');
    });

    group('web page capture (FR-9.8)', () {
      const article =
          '<html><head><title>Tardigrades</title></head><body>'
          '<nav><a href="/">Menu</a></nav><article>'
          '<p>Les tardigrades résistent au vide, au froid et aux radiations, '
          'selon une étude publiée cette semaine.</p>'
          '<p>Placés en orbite pendant dix jours, ils ont repris vie, ce qui '
          'surprend encore les biologistes.</p>'
          '</article></body></html>';

      CaptureService serving(int status, String body) => CaptureService(
        webCapture: WebCapture(
          fetcher: PageFetcher(
            client: MockClient(
              (_) async => http.Response(
                body,
                status,
                headers: {'content-type': 'text/html; charset=utf-8'},
              ),
            ),
          ),
          indexMedia: false,
        ),
      );

      setUp(() => WebCapture.setCapturesShared(true));

      test('a shared page becomes a note holding its text', () async {
        final result = await serving(200, article).handleShared(
          SharedMedia(content: 'https://example.com/t\nTardigrades'),
        );
        expect((result.notes, result.pages, result.bookmarks), (1, 1, 0));

        final inbox = await capture.ensureInbox();
        final note = (await _children(inbox)).single;
        expect(note['type'], 'note');
        final blocks = await _children(note['id'] as String);
        expect(
          [for (final b in blocks) b['type']],
          ['heading1', 'webbookmark'],
        );
        expect(await _content(blocks[0]['id'] as String), 'Tardigrades');
        final link = blocks[1]['id'] as String;
        expect(await _content(link), 'https://example.com/t');
        // The page's text is under the link, folded (derived text §1).
        final page = await _children(link);
        expect([for (final b in page) b['type']], ['paragraph', 'paragraph']);
        expect(
          await _content(page[0]['id'] as String),
          startsWith('Les tardigrades résistent'),
        );
        final folded = await db.query(
          'block_property',
          where: 'block_id = ? AND key = ?',
          whereArgs: [link, BlockPropertyDatabase.keyCollapsed],
        );
        expect(folded, hasLength(1));
        final source = await db.query(
          'block_property',
          where: 'block_id = ? AND key = ?',
          whereArgs: [note['id'], WebCapture.sourceKey],
        );
        expect(source.single['value'], 'https://example.com/t');
      });

      test(
        'a page that cannot be read stays a bookmark, and says why',
        () async {
          final result = await serving(
            403,
            'no',
          ).handleShared(SharedMedia(content: 'https://example.com/t'));
          expect(
            (result.notes, result.bookmarks, result.unreadPages),
            (0, 1, 1),
          );
          expect(
            (result.pageError as FetchException).failure,
            FetchFailure.status,
          );
          final inbox = await capture.ensureInbox();
          expect((await _children(inbox)).single['type'], 'webbookmark');
        },
      );

      test('turned off, a shared page stays a bookmark', () async {
        await WebCapture.setCapturesShared(false);
        final result = await serving(
          200,
          article,
        ).handleShared(SharedMedia(content: 'https://example.com/t'));
        expect((result.pages, result.bookmarks), (0, 1));
      });
    });

    test('text that only holds links stays a note', () {
      for (final shared in [
        'Look at this: https://example.com/a',
        'https://example.com/a\nhttps://example.com/b',
        'Title\nhttps://example.com/a\nSecond line\nThird line',
        'Hello\nworld',
      ]) {
        expect(CaptureService.sharedPage(shared), isNull, reason: shared);
      }
    });

    test(
      'images and PDFs become media blocks, other files file blocks',
      () async {
        final image = await _file('a.png');
        final pdf = await _file('b.pdf');
        final zip = await _file('c.zip');

        final result = await capture.handleShared(
          SharedMedia(
            attachments: [
              SharedAttachment(
                path: image.path,
                type: SharedAttachmentType.image,
              ),
              SharedAttachment(path: pdf.path, type: SharedAttachmentType.file),
              SharedAttachment(path: zip.path, type: SharedAttachmentType.file),
              null,
            ],
          ),
        );

        expect((result.files, result.skipped, result.saved), (3, 0, 3));
        final inbox = await capture.ensureInbox();
        expect((await _children(inbox)).map((c) => c['type']), [
          'image',
          'document',
          'file',
        ]);
      },
    );

    test('empty share saves nothing', () async {
      final result = await capture.handleShared(SharedMedia(content: '  '));

      expect(result.saved, 0);
    });
  });

  group('MediaIndexer', () {
    test('extracts the text of a PDF and makes it searchable', () async {
      final pdf = await _pdfWithText('doc.pdf', 'Quarterly zebra report');
      final id = await capture.addMedia(
        pdf.path,
        BlockType.document,
        index: false,
      );
      final reference = (await _content(id))!;

      final text = await MediaIndexer.index(id, BlockType.document, reference);

      expect(text, contains('zebra'));
      final results = await BlockContentDatabase.instance.searchBlocks('zebra');
      expect(results.map((r) => r.blockId), contains(id));
    });

    test('catching up indexes the media still waiting for their text, once '
        '(#191)', () async {
      Future<String> add(String name, String text) async => capture.addMedia(
        (await _pdfWithText(name, text)).path,
        BlockType.document,
        index: false,
      );
      final waiting = await add('a.pdf', 'Quarterly zebra report');
      final blank = await add('blank.pdf', '');
      final gone = await add('gone.pdf', 'Missing giraffe');
      await File(
        AttachmentStore.instance.resolve((await _content(gone))!),
      ).delete();

      expect(await MediaIndexer.catchUp(pause: Duration.zero), 1);
      final found = await BlockContentDatabase.instance.searchBlocks('zebra');
      expect(found.map((r) => r.blockId), [waiting]);
      Future<int> marked(String id) async => (await db.query(
        'block_property',
        where: 'block_id = ? AND key = ?',
        whereArgs: [id, BlockPropertyDatabase.keyTextChecked],
      )).length;
      // No text in it: not tried again. No file here: tried when it comes.
      expect(await marked(blank), 1);
      expect(await marked(gone), 0);
      expect(await MediaIndexer.catchUp(pause: Duration.zero), 0);
    });

    test('a file that arrives by sync is indexed (#191)', () async {
      final pdf = await _pdfWithText('late.pdf', 'Arrived okapi');
      final id = await capture.addMedia(
        pdf.path,
        BlockType.document,
        index: false,
      );
      final reference = (await _content(id))!;
      expect(await MediaIndexer.indexArrived(reference), 1);
      final found = await BlockContentDatabase.instance.searchBlocks('okapi');
      expect(found.map((r) => r.blockId), [id]);
      // Its text is here now: nothing more to do.
      expect(await MediaIndexer.indexArrived(reference), 0);
    });

    test('a result shows the file name, not the extracted text', () async {
      final pdf = await _pdfWithText('report.pdf', 'Quarterly zebra report');
      final id = await capture.addMedia(
        pdf.path,
        BlockType.document,
        index: false,
      );
      await MediaIndexer.index(id, BlockType.document, (await _content(id))!);

      final result =
          (await BlockContentDatabase.instance.searchBlocks('zebra')).single;

      expect(result.blockId, id);
      expect(result.blockType, 'document');
      expect(result.content, 'report.pdf');
      expect(result.noteTitle, isEmpty); // at the root: no file reference shown
    });

    test('inside a folder the result names the folder', () async {
      final inbox = await capture.ensureInbox();
      final pdf = await _pdfWithText('inbox.pdf', 'Quarterly zebra report');
      final id = await capture.addMedia(
        pdf.path,
        BlockType.document,
        parentId: inbox,
        index: false,
      );
      await MediaIndexer.index(id, BlockType.document, (await _content(id))!);

      final result =
          (await BlockContentDatabase.instance.searchBlocks('zebra')).single;

      expect(result.content, 'inbox.pdf');
      expect(result.noteTitle, 'Inbox');
    });

    test('files are never suggested as [[link]] targets', () async {
      final inbox = await capture.ensureInbox();
      final pdf = await _pdfWithText('inbox.pdf', 'Quarterly zebra report');
      final id = await capture.addMedia(
        pdf.path,
        BlockType.document,
        parentId: inbox,
        index: false,
      );
      await MediaIndexer.index(id, BlockType.document, (await _content(id))!);

      final suggestions = await BlockContentDatabase.instance
          .searchNotesForLink('zebra');

      expect(suggestions, isEmpty);
    });

    test('a file without text is left unindexed, not an error', () async {
      final source = await _file('broken.pdf', [0, 1, 2]);
      final id = await capture.addMedia(
        source.path,
        BlockType.document,
        index: false,
      );

      final text = await MediaIndexer.index(
        id,
        BlockType.document,
        (await _content(id))!,
      );

      expect(text, isNull);
    });

    test('normalize collapses whitespace and bounds the length', () {
      expect(MediaIndexer.normalize(' a \n\n b\t c '), 'a b c');
      expect(
        MediaIndexer.normalize('x' * (MediaIndexer.maxChars + 10)).length,
        MediaIndexer.maxChars,
      );
    });
  });
}
