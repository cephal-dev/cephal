import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/auto_backup_service.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// The settings of the daily backup (FR-11.8).
class AutoBackupSettings extends StatelessWidget {
  const AutoBackupSettings({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const AutoBackupSettings(),
    );
  }

  Future<void> _chooseFolder(BuildContext context) async {
    final service = context.read<AutoBackupService>();
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final path = await FilePicker.getDirectoryPath();
    if (path == null) return;
    if (!await service.setFolder(path)) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.autoBackupFolderNotWritable)),
      );
    }
  }

  Future<void> _backUpNow(BuildContext context) async {
    final service = context.read<AutoBackupService>();
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await service.runNow();
    // A failure is shown by the notice of the home screen, and below.
    if (ok) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.autoBackupNowDone)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final service = context.watch<AutoBackupService>();
    final locale = Localizations.localeOf(context).toString();
    final last = service.lastSuccess;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(l10n.autoBackupTitle),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                key: const ValueKey('auto-backup-switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.autoBackupSwitch),
                subtitle: Text(l10n.autoBackupSwitchHint),
                value: service.enabled,
                onChanged: service.setEnabled,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.autoBackupFolder),
                subtitle: Text(
                  service.folder ?? l10n.autoBackupFolderDefault,
                  key: const ValueKey('auto-backup-folder'),
                ),
                trailing: Wrap(
                  children: [
                    if (service.folder != null)
                      IconButton(
                        tooltip: l10n.autoBackupFolderReset,
                        icon: const Icon(Icons.restart_alt),
                        onPressed: () => service.setFolder(null),
                      ),
                    IconButton(
                      key: const ValueKey('auto-backup-choose'),
                      tooltip: l10n.autoBackupFolderChoose,
                      icon: const Icon(Icons.folder_open),
                      onPressed: () => _chooseFolder(context),
                    ),
                  ],
                ),
              ),
              if (service.folder == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.autoBackupSameDevice,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.autoBackupKeep),
                trailing: DropdownButton<int>(
                  key: const ValueKey('auto-backup-keep'),
                  value:
                      AutoBackupService.keepOptions.contains(service.keep)
                          ? service.keep
                          : null,
                  hint: Text(l10n.autoBackupKeepCount(service.keep)),
                  items: [
                    for (final n in AutoBackupService.keepOptions)
                      DropdownMenuItem(
                        value: n,
                        child: Text(l10n.autoBackupKeepCount(n)),
                      ),
                  ],
                  onChanged: (n) {
                    if (n != null) service.setKeep(n);
                  },
                ),
              ),
              const SizedBox(height: 8),
              Text(
                last == null
                    ? l10n.autoBackupNever
                    : l10n.autoBackupLast(
                      DateFormat.yMMMd(locale).add_Hm().format(last),
                    ),
                key: const ValueKey('auto-backup-last'),
              ),
              if (service.lastError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.autoBackupFailedDetail(service.lastError!),
                    key: const ValueKey('auto-backup-error'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('auto-backup-now'),
                icon:
                    service.running
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.backup_outlined),
                label: Text(
                  service.running ? l10n.autoBackupRunning : l10n.autoBackupNow,
                ),
                onPressed: service.running ? null : () => _backUpNow(context),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dismiss),
        ),
      ],
    );
  }
}

/// A notice at the top of the home screen when the daily backup failed: a
/// backup that fails quietly is worse than none (FR-11.8).
class AutoBackupBanner extends StatelessWidget {
  const AutoBackupBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.watch<AutoBackupService>();
    final error = service.lastError;
    if (error == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('auto-backup-banner'),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.autoBackupFailedDetail(error),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: () => AutoBackupSettings.show(context),
              child: Text(l10n.autoBackupSettings),
            ),
            IconButton(
              tooltip: l10n.dismiss,
              icon: const Icon(Icons.close),
              onPressed: service.dismissError,
            ),
          ],
        ),
      ),
    );
  }
}
