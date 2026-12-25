import 'dart:async';

import 'package:Cephal/components/vault/vault_editor_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/one_time_code.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// One item of the vault: each field with what can be done with it.
class VaultItemPage extends StatefulWidget {
  const VaultItemPage({super.key, required this.vault, required this.id});

  final Vault vault;
  final String id;

  @override
  State<VaultItemPage> createState() => _VaultItemPageState();
}

class _VaultItemPageState extends State<VaultItemPage> {
  /// The secrets shown now, by the name of their field.
  final _shown = <String>{};

  Vault get _vault => widget.vault;

  String _date(DateTime at) => DateFormat.yMMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(at);

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    await _vault.delete(widget.id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.vaultDeleted),
        duration: const Duration(seconds: 8),
        // With an action a bar would stay until dismissed, hours later.
        persist: false,
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () {
            if (_vault.state == VaultState.open) _vault.restore(widget.id);
          },
        ),
      ),
    );
  }

  /// The address a site was typed as, to open: only a web page.
  static Uri? _web(String url) {
    final text = url.contains('://') ? url : 'https://$url';
    final uri = Uri.tryParse(text);
    return uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty
        ? uri
        : null;
  }

  @override
  Widget build(BuildContext context) => VaultFrame(
    vault: _vault,
    child: ListenableBuilder(
      listenable: _vault,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final item = _vault.item(widget.id);
        if (item == null) return const Scaffold();
        final data = item.data;
        final login = data.kind == VaultItemKind.login;
        return Scaffold(
          appBar: AppBar(
            title: Text(data.name, overflow: TextOverflow.ellipsis),
            actions: [
              if (item.deleted)
                TextButton(
                  key: const ValueKey('vault-restore'),
                  onPressed: () => _vault.restore(item.id),
                  child: Text(l10n.vaultRestore),
                )
              else ...[
                IconButton(
                  key: const ValueKey('vault-delete'),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: l10n.vaultDelete,
                  onPressed: _delete,
                ),
                TextButton.icon(
                  key: const ValueKey('vault-edit'),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  label: Text(l10n.vaultEdit),
                  onPressed:
                      () => VaultFrame.push<void>(
                        context,
                        VaultEditorPage(
                          vault: _vault,
                          kind: data.kind,
                          item: item,
                        ),
                      ),
                ),
              ],
              const SizedBox(width: 8),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
            children: [
              for (final other in item.otherPasswords)
                VaultNotice(
                  key: const ValueKey('vault-other'),
                  icon: Icons.call_split,
                  text: l10n.vaultOther(other.device, _date(other.at)),
                  hint: other.password,
                  strong: true,
                  actions: [
                    TextButton(
                      onPressed:
                          () => _vault.change(item.id, {
                            'password': data.password,
                          }),
                      child: Text(l10n.vaultOtherKeep),
                    ),
                    FilledButton(
                      onPressed:
                          () => _vault.change(item.id, {
                            'password': other.password,
                          }),
                      child: Text(l10n.vaultOtherUse),
                    ),
                  ],
                ),
              if (data.username.isNotEmpty)
                _field(l10n, 'username', l10n.vaultFieldUser, data.username),
              if (data.password.isNotEmpty)
                _field(
                  l10n,
                  'password',
                  l10n.vaultFieldPassword,
                  data.password,
                  secret: true,
                ),
              if (data.totp.isNotEmpty) _CodeRow(secret: data.totp),
              for (final (i, url) in data.urls.indexed)
                _field(
                  l10n,
                  'url$i',
                  l10n.vaultFieldSite,
                  url,
                  open: _web(url),
                ),
              for (final app in data.apps)
                VaultField(
                  key: ValueKey('vault-app-${app.package}'),
                  label: l10n.vaultFieldApp,
                  value: app.name.isEmpty ? app.package : app.name,
                  actions: [
                    TextButton(
                      onPressed:
                          () => _vault.change(item.id, {
                            'apps': [
                              for (final other in data.apps)
                                if (!other.isSame(app)) other.toJson(),
                            ],
                          }),
                      child: Text(l10n.vaultAppForget),
                    ),
                  ],
                ),
              if (data.note.isNotEmpty)
                _field(
                  l10n,
                  'note',
                  login ? l10n.vaultFieldNote : l10n.vaultFieldSecret,
                  data.note,
                  secret: !login,
                ),
              if (item.passwordHistory.isNotEmpty) _history(l10n, item),
            ],
          ),
        );
      },
    ),
  );

  Widget _field(
    AppLocalizations l10n,
    String key,
    String label,
    String value, {
    bool secret = false,
    Uri? open,
  }) {
    final shown = !secret || _shown.contains(key);
    return VaultField(
      label: label,
      value: shown ? value : '••••••••',
      mono: secret && shown && key == 'password',
      actions: [
        if (secret)
          TextButton(
            key: ValueKey('vault-show-$key'),
            onPressed:
                () => setState(
                  () => shown ? _shown.remove(key) : _shown.add(key),
                ),
            child: Text(shown ? l10n.vaultHide : l10n.vaultShow),
          ),
        if (open != null)
          TextButton(
            onPressed:
                () => launchUrl(open, mode: LaunchMode.externalApplication),
            child: Text(l10n.vaultOpenSite),
          ),
        TextButton(
          key: ValueKey('vault-copy-$key'),
          onPressed: () => copyFromVault(context, value, secret: secret),
          child: Text(l10n.vaultCopy),
        ),
      ],
    );
  }

  Widget _history(AppLocalizations l10n, VaultItem item) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      key: const ValueKey('vault-history'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 24),
      title: Text(l10n.vaultHistory),
      children: [
        for (final old in item.passwordHistory)
          ListTile(
            contentPadding: const EdgeInsets.only(left: 24, right: 16),
            title: SelectableText(
              old.password,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            subtitle: Text(l10n.vaultSince(_date(old.at))),
            trailing: IconButton(
              icon: const Icon(Icons.copy_outlined),
              tooltip: l10n.vaultCopy,
              onPressed:
                  () => copyFromVault(context, old.password, secret: true),
            ),
          ),
      ],
    ),
  );
}

/// A name, its value, and what can be done with it.
class VaultField extends StatelessWidget {
  const VaultField({
    super.key,
    required this.label,
    required this.value,
    this.actions = const [],
    this.mono = false,
    this.trailing,
  });

  final String label;
  final String value;
  final List<Widget> actions;
  final bool mono;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        fontFamily: mono ? 'monospace' : null,
                      ),
                    ),
                  ),
                  if (trailing case final trailing?) ...[
                    trailing,
                    const SizedBox(width: 8),
                  ],
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(children: actions),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one-time code of now, with the time it has left.
class _CodeRow extends StatefulWidget {
  const _CodeRow({required this.secret});

  final String secret;

  @override
  State<_CodeRow> createState() => _CodeRowState();
}

class _CodeRowState extends State<_CodeRow> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final code = OneTimeCode.parse(widget.secret);
    if (code == null) {
      return VaultField(label: l10n.vaultTotp, value: l10n.vaultFieldTotpBad);
    }
    final now = DateTime.now();
    final digits = code.at(now);
    final left = code.secondsLeft(now);
    return VaultField(
      label: '${l10n.vaultTotp} · ${l10n.vaultTotpLeft(left)}',
      value:
          '${digits.substring(0, digits.length ~/ 2)} '
          '${digits.substring(digits.length ~/ 2)}',
      trailing: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          value: left / code.period,
          strokeWidth: 3,
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('vault-copy-totp'),
          onPressed: () => copyFromVault(context, digits, secret: true),
          child: Text(l10n.vaultCopy),
        ),
      ],
    );
  }
}
