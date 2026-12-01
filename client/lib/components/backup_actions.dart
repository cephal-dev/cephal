import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/task_reminders.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// The two backup actions of the home menu (FR-11.4).
class BackupActions {
  BackupActions._();

  static bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  /// Asks where to save, then writes the full backup.
  static Future<void> create(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = BackupService.forApp();
      final name = BackupService.suggestedFileName();

      if (_isMobile) {
        // Mobile pickers write the bytes themselves: build the archive first.
        final temp = File(p.join(service.baseDir, name));
        final summary = await service.create(temp.path);
        final saved = await FilePicker.saveFile(
          dialogTitle: l10n.backupSaveDialogTitle,
          fileName: name,
          bytes: await temp.readAsBytes(),
        );
        await temp.delete();
        if (saved == null) return;
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.backupDone(summary.attachments))),
        );
        return;
      }

      var target = await FilePicker.saveFile(
        dialogTitle: l10n.backupSaveDialogTitle,
        fileName: name,
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (target == null) return;
      if (!target.toLowerCase().endsWith('.zip')) target = '$target.zip';
      final summary = await service.create(target);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.backupDone(summary.attachments))),
      );
    } catch (e) {
      debugPrint('Backup failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.backupFailed)));
    }
  }

  /// Picks an archive, confirms, replaces everything and reloads the home.
  static Future<void> restore(
    BuildContext context,
    HomeStateManager stateManager,
  ) => restoreThen(context, () async {
    stateManager.clearSearch();
    await stateManager.loadBlocks();
  });

  /// Asks for a backup file, confirms, restores it and calls [afterRestore]
  /// (the home screen reloads); the outcome is told in a snackbar. Also used
  /// by the lock screen when the code is forgotten (FR-11.11).
  static Future<void> restoreThen(
    BuildContext context,
    Future<void> Function() afterRestore,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = picked?.files.single.path;
    if (path == null || !context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(l10n.restoreConfirmTitle),
            content: Text(l10n.restoreConfirmBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.restoreAction),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    try {
      final source = await BackupService.forApp().restore(path);
      // Other notes, other vectors (FR-7.8).
      SemanticIndex.instance.reset();
      await afterRestore();
      // The restored notes hold other tasks: plan the reminders again.
      TaskReminders.requestResync();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            source == RestoreSource.tree
                ? l10n.restoreDoneFromTree
                : l10n.restoreDone,
          ),
        ),
      );
    } on BackupException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (e.kind) {
            BackupErrorKind.notABackup => l10n.restoreNotABackup,
            BackupErrorKind.tooNew => l10n.restoreTooNew,
            BackupErrorKind.corrupt => l10n.restoreCorrupt,
          }),
        ),
      );
    } catch (e) {
      debugPrint('Restore failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.restoreFailed)));
    }
  }
}
