import 'dart:io';
import 'dart:ui' as ui;

import 'package:Cephal/components/scaled_file_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// A picture of [width] × [height] in a file.
Future<File> _picture(Directory dir, int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF336699));
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${dir.path}/$width-$height.png');
  await file.writeAsBytes(png!.buffer.asUint8List());
  return file;
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cephal_images_');
    imageCache.clear();
  });
  tearDown(() => dir.delete(recursive: true));

  /// Shows [file] in a box of [width] × [height] and waits for it.
  Future<ui.Image> show(
    WidgetTester tester,
    File file, {
    required double width,
    double? height,
    bool cropped = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width,
              maxHeight: height ?? double.infinity,
            ),
            child: ScaledFileImage(
              file,
              cropped: cropped,
              errorBuilder: (_, __, ___) => const Text('broken'),
            ),
          ),
        ),
      ),
    );
    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    // A large photo takes a while to decode on a machine under load.
    for (var i = 0; i < 5000 && raw().image == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump();
    }
    return raw().image!;
  }

  testWidgets('a photo is decoded for the size of its tile', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final file = (await tester.runAsync(() => _picture(dir, 4032, 3024)))!;
    final image = await show(
      tester,
      file,
      width: 180,
      height: 180,
      cropped: true,
    );
    expect(image.width, 1280);
    expect(image.height, 960);
    // 4.9 MB instead of 49.
    expect(imageCache.currentSizeBytes, lessThan(6 << 20));
  });

  testWidgets('a photo in a note takes the width of the note', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final file = (await tester.runAsync(() => _picture(dir, 4032, 3024)))!;
    final image = await show(tester, file, width: 600);
    expect(image.width, 768);
    expect(tester.getSize(find.byType(RawImage)), const Size(600, 450));
  });

  testWidgets('a small image is neither enlarged nor stretched', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final file = (await tester.runAsync(() => _picture(dir, 120, 80)))!;
    final image = await show(tester, file, width: 600);
    expect((image.width, image.height), (120, 80));
    expect(tester.getSize(find.byType(RawImage)), const Size(120, 80));
  });

  test('widths go by steps', () {
    int width(double w, double h, {bool cropped = false}) =>
        ScaledFileImage.decodeWidth(Size(w, h), 2, cropped: cropped);
    expect(width(300, 300), 768);
    expect(width(310, 300), 768);
    expect(width(300, 300, cropped: true), 1280);
    expect(width(0, 0), 256);
  });
}
