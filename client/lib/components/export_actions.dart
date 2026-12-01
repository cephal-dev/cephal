import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/export/item_export.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/markdown_importer.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Exporting a note, a folder or everything as Markdown (FR-11.2), and
/// importing Markdown files picked from the device (FR-11.3), which is the
/// way in on a phone, where nothing can be dropped.
class ExportActions {
  ExportActions._();

  static bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  /// Exports the note or folder [blockId] and asks where to save it.
  static Future<void> exportBlock(BuildContext context, String blockId) =>
      _export(context, (db) => ItemExport.block(db, blockId));

  /// Exports every note and folder.
  static Future<void> exportEverything(BuildContext context) =>
      _export(context, (db) => ItemExport.workspace(db));

  static Future<void> _export(
    BuildContext context,
    Future<ExportedFile?> Function(Database db) build,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final db = await BlockDatabase.instance.database;
      final file = await build(db);
      if (file == null) return;
      final extension = file.isZip ? 'zip' : 'md';

      if (_isMobile) {
        // Mobile pickers write the bytes themselves.
        final saved = await FilePicker.saveFile(
          dialogTitle: l10n.exportDialogTitle,
          fileName: file.name,
          bytes: file.bytes,
        );
        if (saved == null) return;
      } else {
        var target = await FilePicker.saveFile(
          dialogTitle: l10n.exportDialogTitle,
          fileName: file.name,
          type: FileType.custom,
          allowedExtensions: [extension],
        );
        if (target == null) return;
        if (p.extension(target).toLowerCase() != '.$extension') {
          target = '$target.$extension';
        }
        await File(target).writeAsBytes(file.bytes, flush: true);
      }
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.exportDone(file.notes))),
      );
    } catch (e) {
      debugPrint('Export failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.exportFailed)));
    }
  }

  /// Picks Markdown files and imports them into the folder being shown.
  static Future<void> importMarkdown(
    BuildContext context,
    HomeStateManager stateManager,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: l10n.importMarkdown,
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: [
          for (final e in MarkdownImporter.extensions) e.substring(1),
        ],
      );
      final paths = [
        for (final f in picked?.files ?? const <PlatformFile>[])
          if (f.path != null) f.path!,
      ];
      if (paths.isEmpty) return;
      final result = await MarkdownImporter().importPaths(
        paths,
        parentId: stateManager.currentFolderId,
      );
      await stateManager.refreshCurrentView();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.importDone(result.notes, result.folders, result.skipped),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Import failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.importFailed)));
    }
  }
}
