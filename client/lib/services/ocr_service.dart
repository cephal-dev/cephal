import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Result of an OCR operation.
class OcrResult {
  final String text;
  final List<OcrBlock> blocks;

  const OcrResult({required this.text, required this.blocks});
}

class OcrBlock {
  final String text;
  final Rect boundingBox;

  const OcrBlock({required this.text, required this.boundingBox});
}

/// Local, on-device OCR — no network call, no external API.
///
/// - Android / iOS  : Google ML Kit (bundled model, runs on-device).
/// - Linux / macOS / Windows : Tesseract CLI subprocess (`tesseract` must be
///   installed: `sudo apt install tesseract-ocr tesseract-ocr-fra`; on Windows
///   the UB Mannheim installer, found on the `PATH` or in its default folder,
///   see [tesseractExecutable]). Without it, images are not indexed: the
///   indexer catches the error.
abstract class OcrService {
  factory OcrService() {
    if (Platform.isAndroid || Platform.isIOS) {
      return _MlKitOcrService();
    }
    return _TesseractOcrService();
  }

  /// Extract text from the image at [imagePath].
  ///
  /// [languages] is the list of Tesseract language codes to use on desktop
  /// (e.g. `['fra', 'eng']`). Ignored on mobile (ML Kit uses auto-detect).
  Future<OcrResult> recognizeFromFile(
    String imagePath, {
    List<String> languages = const ['fra', 'eng'],
  });

  /// Clean up resources (call when the service is no longer needed).
  Future<void> dispose();
}

// ---------------------------------------------------------------------------
// Mobile — Google ML Kit (on-device, no internet)
// ---------------------------------------------------------------------------
class _MlKitOcrService implements OcrService {
  final TextRecognizer _recognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );

  @override
  Future<OcrResult> recognizeFromFile(
    String imagePath, {
    List<String> languages = const ['fra', 'eng'],
  }) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);

    final blocks = recognized.blocks
        .expand((b) => b.lines)
        .map((line) => OcrBlock(text: line.text, boundingBox: line.boundingBox))
        .toList();

    return OcrResult(text: recognized.text, blocks: blocks);
  }

  @override
  Future<void> dispose() async {
    await _recognizer.close();
  }
}

/// The Tesseract program to run. On Windows the usual installer does not put
/// it on the `PATH`, so its default folders are tried first; elsewhere, and
/// when none holds it, `tesseract` is looked up on the `PATH`.
String tesseractExecutable({
  bool? windows,
  Map<String, String>? environment,
  bool Function(String path)? exists,
}) {
  if (!(windows ?? Platform.isWindows)) return 'tesseract';
  final env = environment ?? Platform.environment;
  final isFile = exists ?? (path) => File(path).existsSync();
  for (final root in [
    env['ProgramFiles'],
    env['ProgramFiles(x86)'],
    if (env['LOCALAPPDATA'] != null) '${env['LOCALAPPDATA']}\\Programs',
  ]) {
    if (root == null || root.isEmpty) continue;
    final candidate = '$root\\Tesseract-OCR\\tesseract.exe';
    if (isFile(candidate)) return candidate;
  }
  return 'tesseract';
}

// ---------------------------------------------------------------------------
// Desktop — Tesseract CLI subprocess
// ---------------------------------------------------------------------------
class _TesseractOcrService implements OcrService {
  @override
  Future<OcrResult> recognizeFromFile(
    String imagePath, {
    List<String> languages = const ['fra', 'eng'],
  }) async {
    final langArg = languages.join('+');

    final result = await Process.run(
      tesseractExecutable(),
      [imagePath, 'stdout', '-l', langArg, '--psm', '3'],
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );

    if (result.exitCode != 0) {
      final stderr = result.stderr as String;
      throw OcrException(
        'Tesseract failed (exit ${result.exitCode}): $stderr\n'
        'Make sure tesseract is installed:\n'
        '${Platform.isWindows ? '  https://github.com/UB-Mannheim/tesseract/wiki' : '  sudo apt install tesseract-ocr tesseract-ocr-fra tesseract-ocr-eng'}',
      );
    }

    final text = (result.stdout as String).trim();
    final blocks = text
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .map(
          (line) => OcrBlock(
            text: line,
            boundingBox: Rect.zero, // CLI stdout mode has no bbox info
          ),
        )
        .toList();

    return OcrResult(text: text, blocks: blocks);
  }

  @override
  Future<void> dispose() async {}
}

// ---------------------------------------------------------------------------
// Exception
// ---------------------------------------------------------------------------
class OcrException implements Exception {
  final String message;
  const OcrException(this.message);

  @override
  String toString() => 'OcrException: $message';
}
