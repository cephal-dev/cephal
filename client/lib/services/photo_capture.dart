import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// How many photos went in, and how many could not.
typedef PhotosAdded = ({int added, int failed});

/// Photos taken or chosen from the add button's list (FR-4.5) or from a note
/// (FR-3.15): the phone's own camera or photo library opens, and the photo
/// becomes an image of the folder shown, or of the note, its text read like
/// any other image's (FR-9.3).
class PhotoCapture {
  PhotoCapture._();

  /// Whether this device has a camera and a photo library to open: phones
  /// only.
  static bool get available =>
      availableForTesting ?? (Platform.isAndroid || Platform.isIOS);

  @visibleForTesting
  static bool? availableForTesting;

  /// The folder, or the note, a photo is meant for, kept while the camera or
  /// the library is open: Android may end the app meanwhile ([recover]). An
  /// empty folder is the root.
  static const _folderKey = 'photo_capture.folder';
  static const _noteKey = 'photo_capture.note';

  /// Opens the camera and adds the photo to [folderId] (null = root). Throws
  /// a `PlatformException` when the camera is refused.
  static Future<PhotosAdded> take(String? folderId) =>
      _intoFolder(folderId, camera: true);

  /// Opens the phone's photo library and adds the photos chosen, one or
  /// several, to [folderId] (null = root). The app sees those only: no
  /// permission is asked.
  static Future<PhotosAdded> choose(String? folderId) =>
      _intoFolder(folderId, camera: false);

  static Future<PhotosAdded> _intoFolder(
    String? folderId, {
    required bool camera,
  }) => _pick(
    camera: camera,
    key: _folderKey,
    target: folderId ?? '',
    use: (path) => _add(path, folderId),
  );

  /// Opens the camera, or the photo library with [camera] false, for the note
  /// [noteId], open in the editor: [insert] is given each photo's file, in
  /// their order, to copy it.
  static Future<PhotosAdded> forNote(
    String noteId, {
    required bool camera,
    required Future<void> Function(String path) insert,
  }) => _pick(camera: camera, key: _noteKey, target: noteId, use: insert);

  static Future<PhotosAdded> _pick({
    required bool camera,
    required String key,
    required String target,
    required Future<void> Function(String path) use,
  }) async {
    final picker = ImagePickerPlatform.instance;
    // The system's photo picker, not the file browser Android 15 and older
    // open by default.
    if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, target);
    try {
      // iOS would ask for the whole library to read more of a photo.
      final List<XFile> photos;
      if (camera) {
        final photo = await picker.getImageFromSource(
          source: ImageSource.camera,
          options: const ImagePickerOptions(requestFullMetadata: false),
        );
        photos = [if (photo != null) photo];
      } else {
        photos = await picker.getMultiImageWithOptions(
          options: const MultiImagePickerOptions(
            imageOptions: ImageOptions(requestFullMetadata: false),
          ),
        );
      }
      return await _useAll(photos, use);
    } finally {
      await prefs.remove(key);
    }
  }

  /// Gives [use] each of [photos]; one that cannot be read does not keep the
  /// others out.
  static Future<PhotosAdded> _useAll(
    List<XFile> photos,
    Future<void> Function(String path) use,
  ) async {
    var added = 0;
    var failed = 0;
    for (final photo in photos) {
      try {
        await _named(photo.path, added + failed, use);
        added++;
      } catch (e) {
        debugPrint('A photo could not be added: $e');
        failed++;
      }
    }
    return (added: added, failed: failed);
  }

  /// The photos taken or chosen while Android had ended the app to give its
  /// memory to the camera or the library: added to the folder, or at the end
  /// of the note, they were meant for, or to the Inbox when that one is gone.
  static Future<PhotosAdded> recover() async {
    const none = (added: 0, failed: 0);
    final prefs = await SharedPreferences.getInstance();
    final folder = prefs.getString(_folderKey);
    final note = prefs.getString(_noteKey);
    if (folder == null && note == null) return none;
    await prefs.remove(_folderKey);
    await prefs.remove(_noteKey);
    final lost = await ImagePickerPlatform.instance.getLostData();
    final photos = lost.files ?? [if (lost.file case final file?) file];
    if (photos.isEmpty) return none;
    if (note == null && folder!.isEmpty) {
      return _useAll(photos, (path) => _add(path, null));
    }
    final known = await BlockDatabase.instance.getBlockById(note ?? folder!);
    if (note == null && known != null) {
      return _useAll(photos, (path) => _add(path, folder));
    }
    final inbox = await CaptureService().ensureInbox();
    return _useAll(photos, (path) async {
      final id = await _add(path, inbox);
      if (known?.type == BlockType.note) {
        await RefactoringService.instance.moveIntoNote(id, note!);
      }
    });
  }

  static Future<String> _add(String path, String? folderId) =>
      CaptureService().addMedia(path, BlockType.image, parentId: folderId);

  /// Gives [use] the file at [path], the [index]th of those chosen together,
  /// under a name that says something, then deletes it: it was copied into
  /// the app's attachments.
  static Future<void> _named(
    String path,
    int index,
    Future<void> Function(String path) use,
  ) async {
    // The file's own name is an id: the day says more.
    final named = p.join(
      p.dirname(path),
      nameFor(DateTime.now(), p.extension(path), index: index),
    );
    final file = await File(path).rename(named);
    try {
      await use(file.path);
    } finally {
      try {
        await file.delete();
      } catch (e) {
        debugPrint('The temporary copy of a photo stays: $e');
      }
    }
  }

  /// `Photo 2026-12-22 14-05-09.jpg`, then `Photo 2026-12-22 14-05-09 (2).jpg`
  /// for the second of those chosen together.
  static String nameFor(DateTime time, String extension, {int index = 0}) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Photo ${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}-${two(time.minute)}-${two(time.second)}'
        '${index == 0 ? '' : ' (${index + 1})'}'
        '${extension.isEmpty ? '.jpg' : extension.toLowerCase()}';
  }
}
