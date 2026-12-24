import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/vault/vault_item_page.dart';
import 'package:Cephal/components/vault/vault_open.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/secure_window.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// A secret of the vault in a note (FR-11.17, vault design §7.2). The note
/// holds the [item]'s id only: its name and its secret show while the vault
/// is open, which "Show" and "Copy" ask for.
class SecretCard extends StatefulWidget {
  const SecretCard({super.key, required this.item, this.onRemove});

  /// The id of the item in the vault.
  final String item;
  final VoidCallback? onRemove;

  @override
  State<SecretCard> createState() => _SecretCardState();
}

class _SecretCardState extends State<SecretCard> with WidgetsBindingObserver {
  var _shown = false;
  var _busy = false;

  Vault? get _vault => Vault.current;

  /// The item, while the vault is open and holds it.
  VaultItem? get _item {
    final item = _vault?.item(widget.item);
    return item == null || item.deleted ? null : item;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _vault?.addListener(_follow);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vault?.removeListener(_follow);
    unawaited(SecureWindow.set(this, false));
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    if (_shown && _item == null) return _show(false);
    setState(() {});
  }

  /// A phone's app switcher would show it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        _shown &&
        (Platform.isIOS || Platform.isAndroid)) {
      _show(false);
    }
  }

  void _show(bool shown) {
    setState(() => _shown = shown);
    unawaited(SecureWindow.set(this, shown));
  }

  /// What the card shows and copies: the password, or the text of a secure
  /// note or of a login that has none.
  static String _secretOf(VaultItem item) =>
      item.data.password.isNotEmpty ? item.data.password : item.data.note;

  /// Runs [action] with the item, the vault being opened first.
  Future<void> _with(void Function(VaultItem item) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await openVault(context) || !mounted) return;
      _vault?.onUse?.call();
      if (_item case final item?) action(item);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _details(VaultItem item) => unawaited(
    VaultFrame.push<void>(
      context,
      VaultItemPage(vault: _vault!, id: widget.item),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = _item;
    final gone = _vault?.state == VaultState.open && item == null;
    final secret = _shown && item != null ? _secretOf(item) : null;
    final user = item?.data.username ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 12),
                    child: Icon(
                      Icons.lock_outline,
                      size: 22,
                      color: scheme.primary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          gone
                              ? l10n.secretGone
                              : item?.data.name ?? l10n.secretCard,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (user.isNotEmpty)
                          Text(
                            user,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        if (!gone)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              secret ?? '••••••••',
                              key: const ValueKey('secret-value'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                fontFamily:
                                    secret != null &&
                                            item!.data.password.isNotEmpty
                                        ? 'monospace'
                                        : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.onRemove case final remove?)
                    IconButton(
                      key: const ValueKey('secret-remove'),
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: l10n.remove,
                      visualDensity: VisualDensity.compact,
                      onPressed: remove,
                    ),
                ],
              ),
              if (!gone)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    children: [
                      TextButton(
                        key: const ValueKey('secret-details'),
                        onPressed: _busy ? null : () => _with(_details),
                        child: Text(l10n.secretOpen),
                      ),
                      TextButton(
                        key: const ValueKey('secret-show'),
                        onPressed:
                            _busy
                                ? null
                                : _shown
                                ? () => _show(false)
                                : () => _with((_) => _show(true)),
                        child: Text(_shown ? l10n.vaultHide : l10n.vaultShow),
                      ),
                      TextButton(
                        key: const ValueKey('secret-copy'),
                        onPressed:
                            _busy
                                ? null
                                : () => _with(
                                  (item) => copyFromVault(
                                    context,
                                    _secretOf(item),
                                    secret: true,
                                  ),
                                ),
                        child: Text(l10n.vaultCopy),
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}
