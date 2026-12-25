import 'dart:async';

import 'package:Cephal/components/vault/vault_editor_page.dart';
import 'package:Cephal/components/vault/vault_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// Opens the vault of the app from anywhere, without leaving the page: the
/// phone asks for its user, a computer for the code. Where there is more to
/// do (no vault yet, or not its key), the vault's page. Whether it is open.
Future<bool> openVault(BuildContext context) async {
  final vault = Vault.current;
  if (vault == null) return false;
  if (vault.state == VaultState.open) return true;
  final reason = AppLocalizations.of(context).vaultReason;
  try {
    if (vault.state == VaultState.loading) await vault.reload();
    if (vault.state == VaultState.locked) {
      if (vault.way == UnlockWay.device) {
        return await vault.unlockWithDevice(reason: reason);
      }
      if (!context.mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (_) => _OpenDialog(vault: vault),
      );
      return vault.state == VaultState.open;
    }
  } catch (e) {
    debugPrint('Opening the vault failed: ${e.runtimeType}');
  }
  // Its page says what is wrong, and what can be done.
  if (!context.mounted) return false;
  await VaultPage.open(context);
  return vault.state == VaultState.open;
}

/// The code asked over the page, which closes once the vault is open.
class _OpenDialog extends StatefulWidget {
  const _OpenDialog({required this.vault});

  final Vault vault;

  @override
  State<_OpenDialog> createState() => _OpenDialogState();
}

class _OpenDialogState extends State<_OpenDialog> {
  @override
  void initState() {
    super.initState();
    widget.vault.addListener(_follow);
  }

  @override
  void dispose() {
    widget.vault.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    if (widget.vault.state == VaultState.open) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(AppLocalizations.of(context).vaultLockedTitle),
    content: SizedBox(
      width: 320,
      child: SingleChildScrollView(child: VaultCodeField(vault: widget.vault)),
    ),
  );
}

/// The items with every word of [text] in their name, user name, sites or apps;
/// all of them when it is empty. Their secrets are not looked at.
List<VaultItem> searchVault(List<VaultItem> items, String text) {
  final words = text.toLowerCase().split(' ').where((w) => w.isNotEmpty);
  return [
    for (final item in items)
      if (words.every(
        (w) => [
          item.data.name,
          item.data.username,
          ...item.data.urls,
          for (final app in item.data.apps) app.name,
        ].any((text) => text.toLowerCase().contains(w)),
      ))
        item,
  ];
}

/// The field that looks in the vault.
class VaultSearchField extends StatelessWidget {
  const VaultSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const ValueKey('vault-search'),
    controller: controller,
    autocorrect: false,
    decoration: InputDecoration(
      hintText: AppLocalizations.of(context).vaultSearch,
      prefixIcon: const Icon(Icons.search),
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    onChanged: (_) => onChanged(),
  );
}

/// Asks what to add to the vault, then its fields; the id of the new item,
/// null when given up.
Future<String?> addToVault(BuildContext context, Vault vault) async {
  final kind = await showModalBottomSheet<VaultItemKind>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('vault-add-login'),
              leading: const Icon(Icons.key_outlined),
              title: Text(l10n.vaultLogin),
              subtitle: Text(l10n.vaultLoginHint),
              onTap: () => Navigator.pop(context, VaultItemKind.login),
            ),
            ListTile(
              key: const ValueKey('vault-add-note'),
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: Text(l10n.vaultNote),
              subtitle: Text(l10n.vaultNoteHint),
              onTap: () => Navigator.pop(context, VaultItemKind.note),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (kind == null || !context.mounted) return null;
  return VaultFrame.push<String>(
    context,
    VaultEditorPage(vault: vault, kind: kind),
  );
}

/// The first letter of an item: a site's own icon would be asked on the
/// network, and tell which accounts there are.
class VaultLetter extends StatelessWidget {
  const VaultLetter({super.key, required this.item});

  final VaultItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final login = item.data.kind == VaultItemKind.login;
    final name = item.data.name.trim();
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: login ? scheme.primaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child:
          login && name.isNotEmpty
              ? Text(
                name.characters.first.toUpperCase(),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              )
              : Icon(
                login ? Icons.key_outlined : Icons.sticky_note_2_outlined,
                size: 20,
                color:
                    login
                        ? scheme.onPrimaryContainer
                        : scheme.onSecondaryContainer,
              ),
    );
  }
}

/// The code that opens the vault on this device, with the wait after wrong
/// ones.
class VaultCodeField extends StatefulWidget {
  const VaultCodeField({super.key, required this.vault});

  final Vault vault;

  @override
  State<VaultCodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<VaultCodeField> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Object? _error;
  var _busy = false;
  DateTime? _until;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(_readWait());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _readWait() async {
    final until = await widget.vault.waitUntil();
    if (!mounted) return;
    setState(() => _until = until);
    _tick?.cancel();
    if (until == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (DateTime.now().isBefore(until)) return setState(() {});
      _tick?.cancel();
      setState(() {
        _until = null;
        _error = null;
      });
    });
  }

  Future<void> _submit() async {
    if (_busy || _code.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.vault.unlockWithCode(_code.text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
      _code.clear();
      await _readWait();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final until = _until;
    String? message;
    if (until != null) {
      final left = until.difference(DateTime.now()).inSeconds + 1;
      message = l10n.vaultWait(
        '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
      );
    } else if (_error case final error?) {
      message = vaultErrorText(l10n, error);
    }
    return Column(
      children: [
        TextField(
          key: const ValueKey('vault-code'),
          controller: _code,
          focusNode: _focus,
          autofocus: true,
          enabled: until == null && !_busy,
          obscureText: true,
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            hintText: l10n.vaultCode,
            errorText: message,
            errorMaxLines: 3,
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 16),
        VaultButton(
          key: const ValueKey('vault-unlock'),
          label: l10n.vaultUnlock,
          onPressed: until != null || _busy ? null : _submit,
        ),
      ],
    );
  }
}
