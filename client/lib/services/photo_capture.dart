import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// A photo taken from the add button's list (FR-4.5): the phone's own camera
/// opens, and the photo becomes an image of the folder shown, its text read
/// like any other image's (FR-9.3).
class PhotoCapture {
  PhotoCapture._();

  /// Whether this device has a camera screen to open: phones only.
  static bool get available =>
      availableForTesting ?? (Platform.isAndroid || Platform.isIOS);

  @visibleForTesting
  static bool? availableForTesting;

  /// The folder a photo is being taken for, kept while the camera is open:
  /// Android may end the app meanwhile ([recover]). Empty for the root.
  static const _folderKey = 'photo_capture.folder';

  /// Opens the camera and adds the photo to [folderId] (null = root).
  /// Returns its block id, null when the user took none. Throws a
  /// `PlatformException` when the camera is refused.
  static Future<String?> take(String? folderId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_folderKey, folderId ?? '');
    try {
      final photo = await ImagePickerPlatform.instance.getImageFromSource(
        source: ImageSource.camera,
      );
      return photo == null ? null : await _add(photo.path, folderId);
    } finally {
      await prefs.remove(_folderKey);
    }
  }

  /// The photo taken while Android had ended the app to give its memory to
  /// the camera: added to the folder it was meant for, or to the Inbox when
  /// that folder is gone. Null when there is none, the usual case.
  static Future<String?> recover() async {
    final prefs = await SharedPreferences.getInstance();
    final folder = prefs.getString(_folderKey);
    if (folder == null) return null;
    await prefs.remove(_folderKey);
    final lost = await ImagePickerPlatform.instance.getLostData();
    final photo = lost.file;
    if (photo == null) return null;
    if (folder.isEmpty) return _add(photo.path, null);
    final known = await BlockDatabase.instance.getBlockById(folder) != null;
    return _add(
      photo.path,
      known ? folder : await CaptureService().ensureInbox(),
    );
  }

  static Future<String> _add(String path, String? folderId) async {
    // The camera's own file name is an id: the day says more.
    final named = p.join(
      p.dirname(path),
      nameFor(DateTime.now(), p.extension(path)),
    );
    final file = await File(path).rename(named);
    try {
      return await CaptureService().addMedia(
        file.path,
        BlockType.image,
        parentId: folderId,
      );
    } finally {
      // Copied into the app's attachments: not kept twice.
      try {
        await file.delete();
      } catch (e) {
        debugPrint('The camera\'s copy of a photo stays: $e');
      }
    }
  }

  /// `Photo 2026-12-22 14-05-09.jpg`.
  static String nameFor(DateTime time, String extension) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Photo ${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}-${two(time.minute)}-${two(time.second)}'
        '${extension.isEmpty ? '.jpg' : extension.toLowerCase()}';
  }
}
