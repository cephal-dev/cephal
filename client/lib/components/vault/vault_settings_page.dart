import 'package:Cephal/components/vault/vault_fill_settings.dart';
import 'package:Cephal/components/vault/vault_item_page.dart';
import 'package:Cephal/components/vault/vault_open.dart';
import 'package:Cephal/components/vault/vault_sheet_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_auto_lock.dart';

import 'package:material_ui/material_ui.dart';

/// How this device opens the vault, the recovery sheet, the vault's trash.
class VaultSettingsPage extends StatelessWidget {
  const VaultSettingsPage({super.key, required this.vault});

  final Vault vault;

  static String _after(AppLocalizations l10n, int minutes) =>
      minutes == 60 ? l10n.vaultAutoLockHour : l10n.vaultAutoLockAfter(minutes);

  Future<void> _keep(BuildContext context, VaultKeep how) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var text = l10n.vaultChanged;
    try {
      await vault.keep(how);
    } catch (e) {
      debugPrint('Changing how the vault opens failed: ${e.runtimeType}');
      text = vaultErrorText(l10n, e);
    }
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _changeCode(BuildContext context) async {
    final code = await askNewVaultCode(context);
    if (code == null || !context.mounted) return;
    await _keep(context, KeepWithCode(code));
  }

  Future<void> _newSheet(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.vaultSheetNew),
            content: Text(l10n.vaultSheetNewConfirm),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey('vault-new-sheet-ok'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.vaultSheetMake),
              ),
            ],
          ),
    );
    if (yes != true || !context.mounted) return;
    final recovery = await vault.newRecoveryKey();
    if (context.mounted) await VaultSheetPage.show(context, vault, recovery);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return VaultFrame(
      vault: vault,
      child: ListenableBuilder(
        listenable: vault,
        builder: (context, _) {
          final code = vault.way == UnlockWay.code;
          return Scaffold(
            appBar: AppBar(title: Text(l10n.vaultSettings)),
            body: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Text(
                    code ? l10n.vaultWayCode : l10n.vaultWayDevice,
                    style: small,
                  ),
                ),
                VaultFillTile(vault: vault),
                ValueListenableBuilder(
                  valueListenable: VaultAutoLock.after,
                  builder:
                      (context, after, _) => PopupMenuButton<int>(
                        key: const ValueKey('vault-auto-lock'),
                        tooltip: '',
                        initialValue: after.inMinutes,
                        onSelected: VaultAutoLock.set,
                        itemBuilder:
                            (_) => [
                              for (final minutes in VaultAutoLock.choices)
                                PopupMenuItem(
                                  value: minutes,
                                  child: Text(_after(l10n, minutes)),
                                ),
                            ],
                        child: ListTile(
                          leading: const Icon(Icons.timer_outlined),
                          title: Text(l10n.vaultAutoLock),
                          subtitle: Text(_after(l10n, after.inMinutes)),
                          trailing: const Icon(Icons.arrow_drop_down),
                        ),
                      ),
                ),
                if (code)
                  ListTile(
                    key: const ValueKey('vault-change-code'),
                    leading: const Icon(Icons.password),
                    title: Text(l10n.vaultChangeCode),
                    onTap: () => _changeCode(context),
                  ),
                if (code)
                  FutureBuilder<bool>(
                    future: vault.keys.canUseDevice,
                    builder:
                        (context, can) =>
                            can.data == true
                                ? ListTile(
                                  leading: const Icon(Icons.fingerprint),
                                  title: Text(l10n.vaultUseDevice),
                                  onTap:
                                      () => _keep(
                                        context,
                                        KeepWithDevice(
                                          reason: l10n.vaultReason,
                                        ),
                                      ),
                                )
                                : const SizedBox.shrink(),
                  ),
                ListTile(
                  key: const ValueKey('vault-new-sheet'),
                  leading: const Icon(Icons.description_outlined),
                  title: Text(l10n.vaultSheetNew),
                  subtitle: Text(l10n.vaultSheetNewHint),
                  onTap: () => _newSheet(context),
                ),
                ListTile(
                  key: const ValueKey('vault-trash'),
                  leading: const Icon(Icons.delete_outline),
                  title: Text(l10n.vaultTrash),
                  onTap:
                      () => VaultFrame.push<void>(
                        context,
                        VaultTrashPage(vault: vault),
                      ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The items deleted in the last 30 days.
class VaultTrashPage extends StatelessWidget {
  const VaultTrashPage({super.key, required this.vault});

  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return VaultFrame(
      vault: vault,
      child: ListenableBuilder(
        listenable: vault,
        builder: (context, _) {
          final items = vault.trash;
          return Scaffold(
            appBar: AppBar(title: Text(l10n.vaultTrash)),
            body:
                items.isEmpty
                    ? Center(child: Text(l10n.vaultTrashEmpty))
                    : ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: Text(
                            l10n.vaultTrashHint,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        for (final item in items)
                          ListTile(
                            leading: VaultLetter(item: item),
                            title: Text(item.data.name),
                            subtitle: Text(item.data.username),
                            trailing: TextButton(
                              key: ValueKey('vault-restore-${item.id}'),
                              onPressed: () => vault.restore(item.id),
                              child: Text(l10n.vaultRestore),
                            ),
                            onTap:
                                () => VaultFrame.push<void>(
                                  context,
                                  VaultItemPage(vault: vault, id: item.id),
                                ),
                          ),
                      ],
                    ),
          );
        },
      ),
    );
  }
}
