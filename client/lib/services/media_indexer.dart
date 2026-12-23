import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/ocr_service.dart';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Makes the content of images, PDFs and plain-text files searchable (FR-9.3,
/// FR-9.4, FR-9.12): extracts
/// their text and stores it in the full-text index of the media block.
///
/// Extraction is best effort and runs in the background: a failure (no
/// Tesseract on desktop, scanned PDF without text, corrupt file) just leaves
/// the file unindexed.
class MediaIndexer {
  MediaIndexer._();

  /// Upper bound of indexed text per file.
  static const maxChars = 500000;

  /// Extracts and indexes the text of the media block [blockId]. [reference]
  /// is the block content (an attachment reference or a legacy path).
  /// Returns the indexed text, or null if there was none.
  static Future<String?> index(
    String blockId,
    BlockType type,
    String reference,
  ) async {
    try {
      return await _serial(() => _index(blockId, type, reference));
    } catch (e) {
      debugPrint('Indexing $reference failed: $e');
      return null;
    }
  }

  static final _textRead = StreamController<String>.broadcast();

  /// The id of each media block whose text was just read on this device.
  static Stream<String> get textRead => _textRead.stream;

  /// [index] without its catch. A file read with no text in it is marked
  /// [BlockPropertyDatabase.keyTextChecked], so [catchUp] leaves it.
  static Future<String?> _index(
    String blockId,
    BlockType type,
    String reference,
  ) async {
    final path = AttachmentStore.instance.resolve(reference);
    final text = switch (type) {
      BlockType.document => await _counted(blockId, () => pdfText(path)),
      BlockType.image => await _counted(blockId, () => _ocr(path)),
      // A file is found by its name, and by its text when it is plain text.
      BlockType.file =>
        '${reference.split('/').last} ${await plainText(path) ?? ''}',
      _ => null,
    };
    if (text == null) return null;
    final clean = normalize(text);
    if (clean.isEmpty) {
      await BlockPropertyDatabase.setValue(
        await BlockDatabase.instance.database,
        blockId,
        BlockPropertyDatabase.keyTextChecked,
        '1',
      );
      return null;
    }
    await BlockContentDatabase.instance.indexExtractedText(blockId, clean);
    _textRead.add(blockId);
    // Its note may now be found by the meaning of this text too.
    final note = await BlockDatabase.noteIdOf(
      await BlockDatabase.instance.database,
      blockId,
    );
    if (note != null) SemanticIndex.instance.requestUpdate(noteId: note);
    return clean;
  }

  /// Images and PDFs whose reading was started and never ended, with how many
  /// times: `{block id: starts}`, in the preferences of this device.
  @visibleForTesting
  static const startsKey = 'media.reading';

  /// A file started this many times without an end is left alone by
  /// [catchUp]: it may be what stops the app, at every start (#259).
  static const maxStarts = 2;

  static Future<Map<String, int>> _starts() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final json = jsonDecode(prefs.getString(startsKey) ?? '{}');
      return Map<String, int>.from(json as Map);
    } catch (e) {
      debugPrint('Reading the media starts failed: $e');
      return {};
    }
  }

  /// Runs [read], native code that could end the app, and remembers that it
  /// was started until it ends, well or not.
  static Future<T> _counted<T>(
    String blockId,
    Future<T> Function() read,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final before = await _starts();
    before[blockId] = (before[blockId] ?? 0) + 1;
    await prefs.setString(startsKey, jsonEncode(before));
    try {
      return await read();
    } finally {
      final after =
          await _starts()
            ..remove(blockId);
      await prefs.setString(startsKey, jsonEncode(after));
    }
  }

  /// One extraction at a time: PDFium and OCR are heavy.
  static Future<void> _queue = Future.value();

  /// Forgets what is being read, for tests: what a widget test leaves
  /// unfinished never ends, and would hold every later file.
  @visibleForTesting
  static void resetQueue() => _queue = Future.value();

  static Future<T> _serial<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// The media blocks whose file is here but whose text this device has not
  /// (#191): a file that came by sync before its text, one added before the
  /// indexer, or whose extraction failed (app closed, Tesseract missing).
  /// A text read on another device and synced counts as here.
  static const _waitingSql = """
    SELECT b.id, b.type, c.content FROM block b
    JOIN block_content c ON c.block_id = b.id
    WHERE b.type IN ('image', 'document', 'file')
      AND NOT EXISTS (
        SELECT 1 FROM block_property p
        WHERE p.block_id = b.id AND p.key IN ('extracted_text', 'text_checked'))
  """;

  /// Indexes every media block waiting for its text, one at a time with
  /// [pause] between them (FR-15.5). OCR stops for this run at its first
  /// failure: without Tesseract, every image would fail the same way.
  /// Returns how many got a text.
  static Future<int> catchUp({
    Duration pause = const Duration(milliseconds: 300),
  }) async {
    final db = await BlockDatabase.instance.database;
    return _indexRows(await db.rawQuery(_waitingSql), pause: pause);
  }

  /// Indexes the media blocks of [reference], a file that just arrived from
  /// another device, unless its text came with them.
  static Future<int> indexArrived(String reference) async {
    final db = await BlockDatabase.instance.database;
    return _indexRows(
      await db.rawQuery('$_waitingSql AND c.content = ?', [reference]),
    );
  }

  static Future<int> _indexRows(
    List<Map<String, Object?>> rows, {
    Duration pause = Duration.zero,
  }) async {
    var indexed = 0;
    var ocrBroken = false;
    final starts = await _starts();
    for (final r in rows) {
      if ((starts[r['id']] ?? 0) >= maxStarts) continue;
      final type = BlockType.parse(r['type'] as String?);
      final reference = (r['content'] as String?) ?? '';
      if (reference.isEmpty || !AttachmentStore.instance.has(reference)) {
        continue;
      }
      if (type == BlockType.image && ocrBroken) continue;
      try {
        final text = await _serial(
          () => _index(r['id'] as String, type, reference),
        );
        if (text != null) indexed++;
      } on OcrException catch (e) {
        ocrBroken = true;
        debugPrint('OCR unavailable: $e');
      } on ProcessException catch (e) {
        ocrBroken = true;
        debugPrint('OCR unavailable: $e');
      } catch (e) {
        debugPrint('Indexing $reference failed: $e');
      }
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
    return indexed;
  }

  static StreamSubscription<String>? _arrivals;

  /// For the app: indexes the files that arrive by sync, and after [delay]
  /// catches up with the media still waiting for their text.
  static void start({Duration delay = const Duration(seconds: 20)}) {
    _arrivals ??= AttachmentStore.arrived.listen(
      (reference) => unawaited(indexArrived(reference)),
    );
    Timer(delay, () {
      catchUp().catchError((Object e) {
        debugPrint('Media catch-up failed: $e');
        return 0;
      });
    });
  }

  /// The text of the file of a media block as it reads, lines kept, to put
  /// it in a note: read again from the file when it is here (OCR, PDF, a
  /// text file), else the indexed text, which has lost its lines. Null when
  /// there is none.
  static Future<String?> textToInsert(
    String blockId,
    BlockType type,
    String reference,
  ) async {
    if (AttachmentStore.instance.has(reference)) {
      try {
        final path = AttachmentStore.instance.resolve(reference);
        final text = await _serial(
          () async => switch (type) {
            BlockType.document => await pdfText(path),
            BlockType.image => await _ocr(path),
            BlockType.file => await plainText(path),
            _ => null,
          },
        );
        if (text != null && text.trim().isNotEmpty) return text;
      } catch (e) {
        debugPrint('Reading $reference failed: $e');
      }
    }
    if (type == BlockType.file) return null; // only its name is indexed
    final stored = await BlockPropertyDatabase.getValue(
      await BlockDatabase.instance.database,
      blockId,
      BlockPropertyDatabase.keyExtractedText,
    );
    return stored == null || stored.isEmpty ? null : stored;
  }

  /// [text] as paragraphs: a blank line ends one, and so does a line ending
  /// a sentence; other line breaks (a PDF's, an OCR's) are spaces. A long
  /// run with no line break (the indexed text) is cut after sentences, at
  /// about [length] characters.
  static List<String> paragraphsOf(String text, {int length = 600}) {
    final out = <String>[];
    void add(String paragraph) {
      if (paragraph.length <= length * 2) {
        out.add(paragraph);
        return;
      }
      final sentences = paragraph.split(RegExp(r'(?<=[.!?…])\s+'));
      final part = StringBuffer();
      for (final sentence in sentences) {
        if (part.isNotEmpty && part.length + sentence.length > length) {
          out.add(part.toString());
          part.clear();
        }
        if (part.isNotEmpty) part.write(' ');
        part.write(sentence);
      }
      if (part.isNotEmpty) out.add(part.toString());
    }

    final ends = RegExp(r'[.!?…:»"”)]$');
    for (final chunk in text.replaceAll('\r\n', '\n').split(
      RegExp(r'\n\s*\n'),
    )) {
      final paragraph = StringBuffer();
      for (final raw in chunk.split('\n')) {
        final line = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (line.isEmpty) continue;
        if (paragraph.isNotEmpty) paragraph.write(' ');
        paragraph.write(line);
        if (ends.hasMatch(line)) {
          add(paragraph.toString());
          paragraph.clear();
        }
      }
      if (paragraph.isNotEmpty) add(paragraph.toString());
    }
    return out;
  }

  /// The extensions of the files whose text is indexed (FR-9.12).
  static const textExtensions = {'txt', 'md', 'markdown', 'csv'};

  /// Whether the text of the file [name] is indexed.
  static bool isPlainText(String name) {
    final dot = name.lastIndexOf('.');
    return dot >= 0 &&
        textExtensions.contains(name.substring(dot + 1).toLowerCase());
  }

  /// The text of the plain-text file at [path] (`.txt`, `.md`, `.csv`), or
  /// null for any other file. Only the start of a big file is read.
  static Future<String?> plainText(String path) async {
    if (!isPlainText(path)) return null;
    final file = File(path);
    final length = await file.length();
    // Four bytes at most per character: enough for [maxChars].
    final bytes = <int>[];
    await for (final chunk in file.openRead(0, length.clamp(0, maxChars * 4))) {
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Sets PDFium up before the first extraction. The app uses Flutter's
  /// set-up; tests replace it with pdfrx's plain Dart one.
  @visibleForTesting
  static Future<void> Function() initializePdf = pdfrxFlutterInitialize;

  /// All the text of the PDF at [path]. PDFium runs in pdfrx's own background
  /// isolate, so the UI never waits for it.
  static Future<String> pdfText(String path) async {
    await initializePdf();
    final document = await PdfDocument.openFile(path);
    try {
      final text = StringBuffer();
      for (final page in document.pages) {
        final pageText = await page.loadText();
        if (pageText != null) text.writeln(pageText.fullText);
        // [normalize] keeps no more than this anyway.
        if (text.length > maxChars * 2) break;
      }
      return text.toString();
    } finally {
      await document.dispose();
    }
  }

  /// Collapses whitespace and bounds the length.
  @visibleForTesting
  static String normalize(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= maxChars ? clean : clean.substring(0, maxChars);
  }

  @visibleForTesting
  static OcrService Function() ocr = OcrService.new;

  static Future<String> _ocr(String path) async {
    final service = ocr();
    try {
      return (await service.recognizeFromFile(path)).text;
    } finally {
      await service.dispose();
    }
  }
}
