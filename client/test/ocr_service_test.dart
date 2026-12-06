import 'package:Cephal/services/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('tesseractExecutable', () {
    test('is looked up on the PATH outside Windows', () {
      expect(tesseractExecutable(windows: false), 'tesseract');
    });

    test('finds the default folder of the Windows installer', () {
      final found = tesseractExecutable(
        windows: true,
        environment: {'ProgramFiles': r'C:\Program Files'},
        exists: (path) =>
            path == r'C:\Program Files\Tesseract-OCR\tesseract.exe',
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
