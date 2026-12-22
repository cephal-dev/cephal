import 'package:Cephal/services/ocr_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VisionOcrService (iOS)', () {
    const channel = MethodChannel('cephal/text_reader');
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('asks the system for the text, in its names of languages', () async {
      MethodCall? asked;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked = call;
        return 'Réunion\nmardi';
      });
      final found = await const VisionOcrService().recognizeFromFile('/a.heic');
      expect(asked!.method, 'read');
      expect(asked!.arguments, {
        'path': '/a.heic',
        'languages': ['fr-FR', 'en-US'],
      });
      expect(found.text, 'Réunion\nmardi');
      expect(found.blocks.map((b) => b.text), ['Réunion', 'mardi']);
    });

    test('an image that cannot be read is an error, not a crash', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'unreadable'),
      );
      await expectLater(
        const VisionOcrService().recognizeFromFile('/broken.jpg'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('tesseractExecutable', () {
    test('is looked up on the PATH outside Windows', () {
      expect(tesseractExecutable(windows: false), 'tesseract');
    });

    test('finds the default folder of the Windows installer', () {
      final found = tesseractExecutable(
        windows: true,
        environment: {'ProgramFiles': r'C:\Program Files'},
        exists:
            (path) => path == r'C:\Program Files\Tesseract-OCR\tesseract.exe',
      );
      expect(found, r'C:\Program Files\Tesseract-OCR\tesseract.exe');
    });

    test('finds a per-user install', () {
      final found = tesseractExecutable(
        windows: true,
        environment: {
          'ProgramFiles': r'C:\Program Files',
          'LOCALAPPDATA': r'C:\Users\a\AppData\Local',
        },
        exists: (path) => path.startsWith(r'C:\Users'),
      );
      expect(
        found,
        r'C:\Users\a\AppData\Local\Programs\Tesseract-OCR\tesseract.exe',
      );
    });

    test('falls back to the PATH on Windows when not installed there', () {
      final found = tesseractExecutable(
        windows: true,
        environment: {'ProgramFiles': r'C:\Program Files'},
        exists: (_) => false,
      );
      expect(found, 'tesseract');
    });
  });
}
