import 'dart:io';

import 'package:Cephal/services/ocr_service.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// The recovery sheet read by a phone's camera, instead of typing its key
/// (vault design §5.3). The text is read on the device, and the photo is
/// deleted at once: it is in neither the notes nor the photo library.
class SheetPhoto {
  SheetPhoto._();

  /// Phones only.
  static bool get available =>
      takeForTesting != null || Platform.isAndroid || Platform.isIOS;

  @visibleForTesting
  static Future<String?> Function()? takeForTesting;

  /// The text on a photo taken now; null when none was.
  static Future<String?> take() async {
    if (takeForTesting case final take?) return take();
    final photo = await ImagePickerPlatform.instance.getImageFromSource(
      source: ImageSource.camera,
      options: const ImagePickerOptions(requestFullMetadata: false),
    );
    if (photo == null) return null;
    final ocr = OcrService();
    try {
      return (await ocr.recognizeFromFile(photo.path)).text;
    } finally {
      await ocr.dispose();
      await File(photo.path).delete();
    }
  }
}
