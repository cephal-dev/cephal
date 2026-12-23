import 'dart:async';

import 'package:Cephal/components/vault/vault_editor_page.dart';
import 'package:Cephal/components/vault/vault_item_page.dart';
import 'package:Cephal/components/vault/vault_settings_page.dart';
import 'package:Cephal/components/vault/vault_sheet_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// The vault (FR-11.17, vault design §7.1): made, opened, then the list of
/// what it holds. One page, that shows what the state of the vault allows.
class VaultPage extends StatefulWidget {
  const VaultPage({super.key, required this.vault});

  final Vault vault;

  /// Opens the vault of the app; nothing where there is none (tests).
  static Future<void> open(BuildContext context) async {
    final vault = Vault.current;
    if (vault == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: VaultFrame.route),
        builder: (_) => VaultPage(vault: vault),
      ),
    );
  }

  @override
  State<VaultPage> createState() => _VaultPageState();
}

class _VaultPageState extends State<VaultPage> {
  Object? _error;
  var _busy = false;
  var _outdated = const <String>[];
  var _onlyHere = false;
  var _sheetDone = true;
  final _search = TextEditingController();

  /// The phone is asked once by itself, not again after a refusal.
  var _askedDevice = false;

  Vault get _vault => widget.vault;

  @override
  void initState() {
    super.initState();
    _vault.addListener(_follow);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _vault.removeListener(_follow);
    _search.dispose();
    super.dispose();
  }

  void _follow() {
    if (_vault.state != VaultState.open) _search.clear();
    unawaited(_readAround());
  }

  Future<void> _reload() async {
    await _run(_vault.reload);
    await _readAround();
    if (!mounted || _askedDevice) return;
    if (_vault.state == VaultState.locked && _vault.way == UnlockWay.device) {
      _askedDevice = true;
      await _openWithDevice();
    }
  }

  /// What the page says besides the vault itself.
  Future<void> _readAround() async {
    final outdated =
        _vault.state == VaultState.none
            ? await _vault.outdatedDevices()
            : const <String>[];
    final onlyHere = await _vault.isOnlyHere();
    final sheetDone = await VaultSheetPage.isDone;
    if (!mounted) return;
    setState(() {
      _outdated = outdated;
      _onlyHere = onlyHere;
      _sheetDone = sheetDone;
    });
  }

  /// Runs [action], one at a time, and keeps what went wrong to say it.
  Future<T?> _run<T>(Future<T> Function() action) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      return await action();
    } catch (e) {
      if (mounted) setState(() => _error = e);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWithDevice() => _run(
    () => _vault.unlockWithDevice(
      reason: AppLocalizations.of(context).vaultReason,
    ),
  );

  Future<void> _create() async {
    final how = await askHowToKeep(context, _vault);
    if (how == null || !mounted) return;
    final recovery = await _run(() => _vault.create(how));
    if (recovery == null || !mounted) return;
    await VaultSheetPage.show(context, _vault, recovery);
    await _readAround();
  }

  Future<void> _accept() async {
    final how = await askHowToKeep(context, _vault);
    if (how == null || !mounted) return;
    await _run(() => _vault.accept(how));
    unawaited(SyncService.instance?.syncNow());
  }

  Future<void> _ask() async {
    await _run(_vault.ask);
    unawaited(SyncService.instance?.syncNow(lookAgain: true));
  }

  Future<void> _useSheet() async {
    final recovery = await showDialog<RecoveryKey>(
      context: context,
      builder: (_) => _SheetDialog(vault: _vault),
    );
    if (recovery == null || !mounted) return;
    final before = _vault.way;
    final opened = await _run(() => _vault.unlockWithRecoveryKey(recovery));
    if (opened != true || before != null || !mounted) return;
    // This device did not have the key: it keeps it from now on.
    final how = await askHowToKeep(context, _vault);
    if (how != null) await _run(() => _vault.keep(how));
  }

  Future<void> _makeSheet() async {
    final recovery = await _run(_vault.newRecoveryKey);
    if (recovery == null || !mounted) return;
    await VaultSheetPage.show(context, _vault, recovery);
    await _readAround();
  }

  Future<void> _allow(VaultRequest request) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await _run(() => _vault.grant(request.device));
    if (_error != null) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.vaultAllowed(request.name))),
    );
    unawaited(SyncService.instance?.syncNow());
  }

  Future<void> _add() async {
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
    if (kind == null || !mounted) return;
    await VaultFrame.push<void>(
      context,
      VaultEditorPage(vault: _vault, kind: kind),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return VaultFrame(
      vault: _vault,
      open: false,
      child: ListenableBuilder(
        listenable: _vault,
        builder: (context, _) {
          final open = _vault.state == VaultState.open;
          return Scaffold(
            appBar: AppBar(
              title: Text(l10n.vaultTitle),
              actions: [
                if (open) ...[
                  IconButton(
                    key: const ValueKey('vault-lock'),
                    icon: const Icon(Icons.lock_outline),
                    tooltip: l10n.vaultLock,
                    onPressed: _vault.lock,
                  ),
                  IconButton(
                    key: const ValueKey('vault-settings'),
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: l10n.vaultSettings,
                    onPressed: () async {
                      await VaultFrame.push<void>(
                        context,
                        VaultSettingsPage(vault: _vault),
                      );
                      await _readAround();
                    },
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
            floatingActionButton:
                open
                    ? FloatingActionButton.extended(
                      key: const ValueKey('vault-add'),
                      icon: const Icon(Icons.add),
                      label: Text(l10n.vaultAdd),
                      onPressed: _add,
                    )
                    : null,
            body: switch (_vault.state) {
              VaultState.loading =>
                _error == null
                    ? const Center(child: CircularProgressIndicator())
                    : VaultMessage(
                      icon: Icons.lock_outline,
                      title: l10n.vaultTitle,
                      body: vaultErrorText(l10n, _error!),
                      children: [
                        VaultButton(label: l10n.syncRetry, onPressed: _reload),
                      ],
                    ),
              VaultState.none => _intro(l10n),
              VaultState.away => _away(l10n),
              VaultState.locked => _locked(l10n),
              VaultState.open => _list(l10n),
            },
          );
        },
      ),
    );
  }

  /// What went wrong, under the buttons.
  Widget _problem(AppLocalizations l10n) {
    final error = _error;
    if (error == null) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        vaultErrorText(l10n, error),
        key: const ValueKey('vault-error'),
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }

  Widget _intro(AppLocalizations l10n) => FutureBuilder<bool>(
    future: _vault.keys.canUseDevice,
    builder: (context, phone) {
      final scheme = Theme.of(context).colorScheme;
      return VaultMessage(
        icon: Icons.lock_outline,
        title: l10n.vaultIntroTitle,
        body: l10n.vaultIntroBody,
        children: [
          for (final (icon, text) in [
            (
              Icons.fingerprint,
              phone.data == true
                  ? l10n.vaultIntroOpen
                  : l10n.vaultIntroOpenCode,
            ),
            (Icons.devices_outlined, l10n.vaultIntroSync),
            (Icons.description_outlined, l10n.vaultIntroSheet),
            (Icons.info_outline, l10n.vaultBeta),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 22, color: scheme.primary),
                  const SizedBox(width: 14),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          if (_outdated.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                l10n.vaultOutdated(_outdated.join(', ')),
                key: const ValueKey('vault-outdated'),
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.error),
              ),
            ),
          VaultButton(
            key: const ValueKey('vault-create'),
            label: l10n.vaultCreate,
            onPressed: _busy || _outdated.isNotEmpty ? null : _create,
          ),
          _problem(l10n),
        ],
      );
    },
  );

  Widget _away(AppLocalizations l10n) {
    final given = _vault.isGiven;
    final asked = _vault.hasAsked;
    return VaultMessage(
      icon: given ? Icons.lock_open_outlined : Icons.devices_outlined,
      title:
          given
              ? l10n.vaultGivenTitle
              : asked
              ? l10n.vaultAskedTitle
              : l10n.vaultAwayTitle,
      body:
          given
              ? l10n.vaultGivenBody
              : asked
              ? l10n.vaultAskedBody
              : l10n.vaultAwayBody,
      children: [
        if (given)
          VaultButton(
            key: const ValueKey('vault-accept'),
            label: l10n.vaultAccept,
            onPressed: _busy ? null : _accept,
          )
        else if (asked)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: SizedBox.square(
              dimension: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          )
        else
          VaultButton(
            key: const ValueKey('vault-ask'),
            label: l10n.vaultAsk,
            onPressed: _busy ? null : _ask,
          ),
        _problem(l10n),
        VaultButton(
          key: const ValueKey('vault-use-sheet'),
          label: l10n.vaultHaveSheet,
          main: false,
          onPressed: _busy ? null : _useSheet,
        ),
      ],
    );
  }

  Widget _locked(AppLocalizations l10n) => VaultMessage(
    icon: Icons.lock_outline,
    title: l10n.vaultLockedTitle,
    children: [
      if (_vault.way == UnlockWay.code)
        _CodeField(vault: _vault)
      else ...[
        VaultButton(
          key: const ValueKey('vault-unlock'),
          icon: Icons.fingerprint,
          label: l10n.vaultUnlock,
          onPressed: _busy ? null : _openWithDevice,
        ),
        _problem(l10n),
      ],
      VaultButton(
        key: const ValueKey('vault-use-sheet'),
        label: l10n.vaultHaveSheet,
        main: false,
        onPressed: _busy ? null : _useSheet,
      ),
    ],
  );

  Widget _list(AppLocalizations l10n) {
    final all = _vault.items;
    final words = _search.text
        .toLowerCase()
        .split(' ')
        .where((w) => w.isNotEmpty);
    final shown = [
      for (final item in all)
        if (words.every(
          (w) => [
            item.data.name,
            item.data.username,
            ...item.data.urls,
          ].any((text) => text.toLowerCase().contains(w)),
        ))
          item,
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final request in _vault.requests)
          VaultNotice(
            key: ValueKey('vault-request-${request.device}'),
            icon: Icons.devices_outlined,
            text: l10n.vaultRequest(request.name),
            hint: l10n.vaultRequestHint,
            strong: true,
            actions: [
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () => _run(() => _vault.refuse(request.device)),
                child: Text(l10n.vaultRefuse),
              ),
              FilledButton(
                key: const ValueKey('vault-allow'),
                onPressed: _busy ? null : () => _allow(request),
                child: Text(l10n.vaultAllow),
              ),
            ],
          ),
        if (!_sheetDone)
          VaultNotice(
            key: const ValueKey('vault-sheet-missing'),
            icon: Icons.description_outlined,
            text: l10n.vaultSheetMissing,
            strong: true,
            actions: [
              FilledButton(
                onPressed: _busy ? null : _makeSheet,
                child: Text(l10n.vaultSheetMake),
              ),
            ],
          ),
        if (_error case final error?)
          VaultNotice(
            icon: Icons.error_outline,
            text: vaultErrorText(l10n, error),
          ),
        if (_vault.unreadable > 0)
          VaultNotice(
            icon: Icons.warning_amber_outlined,
            text: l10n.vaultUnreadable(_vault.unreadable),
          ),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 96, 32, 0),
            child: Column(
              children: [
                Text(
                  l10n.vaultEmpty,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(l10n.vaultEmptyHint, textAlign: TextAlign.center),
              ],
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              key: const ValueKey('vault-search'),
              controller: _search,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: l10n.vaultSearch,
                prefixIcon: const Icon(Icons.search),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(l10n.vaultNoResult, textAlign: TextAlign.center),
            ),
          for (final item in shown) _tile(l10n, item),
        ],
        if (_onlyHere)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Text(
              l10n.vaultOnlyHere,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _tile(AppLocalizations l10n, VaultItem item) {
    final data = item.data;
    final login = data.kind == VaultItemKind.login;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ListTile(
        key: ValueKey('vault-item-${item.id}'),
        leading: VaultLetter(item: item),
        title: Text(data.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          login ? data.username : l10n.vaultNote,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing:
            data.password.isEmpty
                ? null
                : IconButton(
                  key: ValueKey('vault-copy-${item.id}'),
                  icon: const Icon(Icons.copy_outlined),
                  tooltip: l10n.vaultCopyPassword,
                  onPressed:
                      () => copyFromVault(context, data.password, secret: true),
                ),
        onTap:
            () => VaultFrame.push<void>(
              context,
              VaultItemPage(vault: _vault, id: item.id),
            ),
      ),
    );
  }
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
class _CodeField extends StatefulWidget {
  const _CodeField({required this.vault});

  final Vault vault;

  @override
  State<_CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<_CodeField> {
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

/// The key of the sheet, read as people copy it, and tried.
class _SheetDialog extends StatefulWidget {
  const _SheetDialog({required this.vault});

  final Vault vault;

  @override
  State<_SheetDialog> createState() => _SheetDialogState();
}

class _SheetDialogState extends State<_SheetDialog> {
  final _key = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    try {
      final key = RecoveryKey.parse(_key.text);
      if (!await widget.vault.takesRecoveryKey(key)) {
        if (mounted) setState(() => _error = l10n.vaultWrongSheet);
        return;
      }
      if (mounted) Navigator.pop(context, key);
    } on VaultException {
      setState(() => _error = l10n.vaultBadSheet);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.vaultHaveSheet),
      content: TextField(
        key: const ValueKey('vault-sheet-typed'),
        controller: _key,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        maxLines: 2,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(
          labelText: l10n.vaultSheetEnter,
          hintText: 'XXXX-XXXX-XXXX-XXXX-…',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('vault-sheet-ok'),
          onPressed: _submit,
          child: Text(l10n.vaultUnlock),
        ),
      ],
    );
  }
}
