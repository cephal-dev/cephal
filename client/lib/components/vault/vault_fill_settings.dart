import 'dart:async';

import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/fill/fill_service.dart';
import 'package:Cephal/vault/vault.dart';

import 'package:material_ui/material_ui.dart';

/// Turns on the filling of passwords in apps and pages (FR-11.18): what is to
/// be done in the settings of the phone, then in Chrome's, each with a button
/// and whether it is done.
class VaultFillSettingsPage extends StatefulWidget {
  const VaultFillSettingsPage({super.key, required this.vault});

  final Vault vault;

  @override
  State<VaultFillSettingsPage> createState() => _VaultFillSettingsPageState();
}

class _VaultFillSettingsPageState extends State<VaultFillSettingsPage> {
  FillStatus? _status;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the settings: what was done there is shown.
    _lifecycle = AppLifecycleListener(onResume: _read);
    unawaited(_read());
    unawaited(FillService.setOffered());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final status = await FillService.instance.status();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _open(Future<bool> Function() open) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await open()) return;
    messenger.showSnackBar(SnackBar(content: Text(l10n.vaultFailed)));
  }

  Widget _step(
    int number,
    String title,
    String hint, {
    required bool done,
    required bool next,
    required Future<bool> Function() open,
  }) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor:
                    done ? scheme.primary : scheme.primaryContainer,
                foregroundColor:
                    done ? scheme.onPrimary : scheme.onPrimaryContainer,
                child:
                    done ? const Icon(Icons.check, size: 18) : Text('$number'),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    if (done)
                      Text(
                        l10n.vaultFillStepDone,
                        style: TextStyle(color: scheme.primary),
                      )
                    else ...[
                      Text(hint),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child:
                            next
                                ? FilledButton(
                                  key: ValueKey('vault-fill-step-$number'),
                                  onPressed: () => _open(open),
                                  child: Text(l10n.vaultFillStepDo),
                                )
                                : OutlinedButton(
                                  key: ValueKey('vault-fill-step-$number'),
                                  onPressed: () => _open(open),
                                  child: Text(l10n.vaultFillStepDo),
                                ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final status = _status;
    final on = status?.on ?? false;
    final chrome = status?.chrome;
    return VaultFrame(
      vault: widget.vault,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.vaultFillPageTitle)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(l10n.vaultFillIntroTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(l10n.vaultFillIntro),
            const SizedBox(height: 20),
            if (status != null) ...[
              _step(
                1,
                l10n.vaultFillStepPhone,
                l10n.vaultFillStepPhoneHint,
                done: on,
                next: true,
                open: FillService.instance.choose,
              ),
              if (chrome != null)
                _step(
                  2,
                  l10n.vaultFillStepChrome,
                  l10n.vaultFillStepChromeHint,
                  done: chrome,
                  next: on,
                  open: FillService.instance.openChrome,
                ),
              if (on && chrome != false)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    l10n.vaultFillReady,
                    key: const ValueKey('vault-fill-ready'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              if (on)
                VaultButton(
                  key: const ValueKey('vault-fill-stop'),
                  label: l10n.vaultFillTurnOff,
                  main: false,
                  onPressed: () async {
                    await FillService.instance.stop();
                    await _read();
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The line of the vault's settings that leads there; nothing where Cephal
/// cannot fill.
class VaultFillTile extends StatefulWidget {
  const VaultFillTile({super.key, required this.vault});

  final Vault vault;

  @override
  State<VaultFillTile> createState() => _VaultFillTileState();
}

class _VaultFillTileState extends State<VaultFillTile> {
  FillStatus? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final status = await FillService.instance.status();
    if (mounted) setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = _status;
    if (status == null) return const SizedBox.shrink();
    return ListTile(
      key: const ValueKey('vault-fill-setting'),
      leading: const Icon(Icons.password),
      title: Text(l10n.vaultFillSetting),
      subtitle: Text(
        status.on ? l10n.vaultFillSettingOn : l10n.vaultFillSettingOff,
      ),
      onTap: () async {
        await VaultFrame.push<void>(
          context,
          VaultFillSettingsPage(vault: widget.vault),
        );
        await _read();
      },
    );
  }
}
