import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/ocr_service.dart';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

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
      final path = AttachmentStore.instance.resolve(reference);
      final text = switch (type) {
        BlockType.document => await pdfText(path),
        BlockType.image => await _ocr(path),
        // A file is found by its name, and by its text when it is plain text.
        BlockType.file =>
          '${reference.split('/').last} ${await plainText(path) ?? ''}',
        _ => null,
      };
      final clean = normalize(text ?? '');
      if (clean.isEmpty) return null;

      await BlockContentDatabase.instance.indexExtractedText(blockId, clean);
      return clean;
    } catch (e) {
      debugPrint('Indexing $reference failed: $e');
      return null;
    }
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

  static Future<String> _ocr(String path) async {
    final service = OcrService();
    try {
      return (await service.recognizeFromFile(path)).text;
    } finally {
      await service.dispose();
    }
  }
}
