import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/utils/file_kinds.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the file blocks share (FR-9.12): their icon, their size, opening a
/// file with the system's app, saving a copy elsewhere, and asking before a
/// big file is copied into the app.
class FileAttachment {
  FileAttachment._();

  /// The name shown for [reference]: its last segment.
  static String nameOf(String reference) => reference.split('/').last;

  static IconData iconOf(String name) => switch (FileKinds.kindOf(name)) {
    FileKind.archive => Icons.folder_zip_outlined,
    FileKind.audio => Icons.audio_file_outlined,
    FileKind.video => Icons.video_file_outlined,
    FileKind.image => Icons.image_outlined,
    FileKind.pdf => Icons.picture_as_pdf_outlined,
    FileKind.text => Icons.text_snippet_outlined,
    FileKind.spreadsheet => Icons.table_chart_outlined,
    FileKind.presentation => Icons.slideshow_outlined,
    FileKind.document => Icons.description_outlined,
    FileKind.code => Icons.code,
    FileKind.other => Icons.insert_drive_file_outlined,
  };

  /// [bytes] for a reader: "820 KB", "12.4 MB", in the app's language.
  static String formatSize(AppLocalizations l10n, int bytes) {
    String number(double value) =>
        (value >= 10 ? value.toStringAsFixed(0) : value.toStringAsFixed(1))
            .replaceAll('.', l10n.decimalSeparator);
    const k = 1024;
    if (bytes < k) return l10n.sizeBytes(bytes);
    if (bytes < k * k) return l10n.sizeKilobytes(number(bytes / k));
    if (bytes < k * k * k) return l10n.sizeMegabytes(number(bytes / (k * k)));
    return l10n.sizeGigabytes(number(bytes / (k * k * k)));
  }

  /// The size of the file of [reference], null when it is not here.
  static Future<int?> sizeOf(String reference) async {
    try {
      final file = File(AttachmentStore.instance.resolve(reference));
      return await file.exists() ? await file.length() : null;
    } catch (_) {
      return null;
    }
  }

  /// Opens the file of [reference] with the system's app for its kind. Tells
  /// the user when no app could open it.
  static Future<void> open(BuildContext context, String reference) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = AppLocalizations.of(context);
    final path = AttachmentStore.instance.resolve(reference);
    var opened = false;
    try {
      opened = await (opener ?? _openWithSystem)(path);
    } catch (e) {
      debugPrint('Opening $path failed: $e');
    }
    if (!opened) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.fileOpenFailed)));
    }
  }

  /// Replaces the system's app in tests.
  @visibleForTesting
  static Future<bool> Function(String path)? opener;

  static Future<bool> _openWithSystem(String path) async {
    if (Platform.isAndroid || Platform.isIOS) {
      // A content:// address through the plugin's FileProvider on Android.
      final result = await OpenFilex.open(path);
      return result.type == ResultType.done;
    }
    return launchUrl(Uri.file(path));
  }

  /// Saves a copy of the file of [reference] where the user chooses.
  static Future<void> saveCopy(BuildContext context, String reference) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = AppLocalizations.of(context);
    final source = File(AttachmentStore.instance.resolve(reference));
    final name = nameOf(reference);
    try {
      final mobile = Platform.isAndroid || Platform.isIOS;
      // Mobile pickers write the bytes themselves.
      final target = await FilePicker.saveFile(
        dialogTitle: l10n.fileSaveCopy,
        fileName: name,
        bytes: mobile ? await source.readAsBytes() : null,
      );
      if (target == null) return;
      if (!mobile) await source.copy(target);
      messenger?.showSnackBar(SnackBar(content: Text(l10n.fileSaved(name))));
    } catch (e) {
      debugPrint('Saving a copy of $reference failed: $e');
      messenger?.showSnackBar(SnackBar(content: Text(l10n.fileSaveFailed)));
    }
  }

  /// The [paths] the user agrees to add: a file of at least
  /// [FileKinds.largeFileBytes] asks first.
  static Future<List<String>> confirmLarge(
    BuildContext context,
    List<String> paths,
  ) async {
    final kept = <String>[];
    for (final path in paths) {
      int size;
      try {
        size = await File(path).length();
      } catch (_) {
        continue;
      }
      if (size >= FileKinds.largeFileBytes) {
        if (!context.mounted) return kept;
        final l10n = AppLocalizations.of(context);
        final yes = await showDialog<bool>(
          context: context,
          builder:
              (context) => AlertDialog(
                title: Text(l10n.fileLargeTitle),
                content: Text(
                  l10n.fileLargeBody(
                    nameOf(path.replaceAll('\\', '/')),
                    formatSize(l10n, size),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel,
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('file-large-add'),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(l10n.fileLargeAdd),
                  ),
                ],
              ),
        );
        if (yes != true) continue;
      }
      kept.add(path);
    }
    return kept;
  }
}
