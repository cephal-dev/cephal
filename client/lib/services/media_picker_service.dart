import 'package:Cephal/models/block.dart';

import 'package:file_picker/file_picker.dart';

/// Service for handling media picking operations.
class MediaPickerService {
  /// Picks an image file from the device.
  /// Returns the path to the selected image, or null if cancelled.
  Future<String?> pickImage() async {
    try {
      final result = await FilePicker.pickFiles(type: FileType.image);
      return result?.files.single.path;
    } catch (e) {
      // Handle errors (permissions, etc.)
      return null;
    }
  }

  /// Picks one or several image files; empty if cancelled.
  Future<List<String>> pickImages() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: true,
      );
      return result?.paths.nonNulls.toList() ?? const [];
    } catch (e) {
      return const [];
    }
  }

  /// Picks a PDF file from the device.
  /// Returns the path to the selected PDF, or null if cancelled.
  Future<String?> pickPdf() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      return result?.files.single.path;
    } catch (e) {
      // Handle errors (permissions, etc.)
      return null;
    }
  }

  /// Picks any file (FR-9.12).
  Future<String?> pickFile() async {
    try {
      final result = await FilePicker.pickFiles();
      return result?.files.single.path;
    } catch (e) {
      return null;
    }
  }

  /// Picks a media file of the specified type.
  /// Returns the path to the selected file, or null if cancelled.
  Future<String?> pickMedia(BlockType type) async {
    switch (type) {
      case BlockType.image:
        return pickImage();
      case BlockType.document:
        return pickPdf();
      case BlockType.file:
        return pickFile();
      default:
        throw UnsupportedError('Media type $type is not supported');
    }
  }
}
