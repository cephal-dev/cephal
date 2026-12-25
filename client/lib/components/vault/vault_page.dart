import 'dart:async';

import 'package:Cephal/components/vault/vault_fill_settings.dart';
import 'package:Cephal/components/vault/vault_item_page.dart';
import 'package:Cephal/components/vault/vault_open.dart';
import 'package:Cephal/components/vault/vault_settings_page.dart';
import 'package:Cephal/components/vault/vault_sheet_page.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/fill/fill_service.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/sheet_photo.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// The vault (FR-11.17, vault design §7.1): made, opened, then the list of
/// what it holds. One page, that shows what the state of the vault allows.
class VaultPage extends StatefulWidget {
  const VaultPage({super.key, required this.vault, this.search = ''});

  final Vault vault;

  /// The words to look for once it is open.
  final String search;

  /// Opens the vault of the app, on what [search] finds; nothing where there
  /// is none (tests).
  static Future<void> open(BuildContext context, {String search = ''}) async {
    final vault = Vault.current;
    if (vault == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: VaultFrame.route),
        builder: (_) => VaultPage(vault: vault, search: search),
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

  /// Whether to say, once, that Cephal can fill passwords on this phone.
  var _offerFill = false;
  late final _search = TextEditingController(text: widget.search);
  late var _wasOpen = _vault.state == VaultState.open;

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
    final open = _vault.state == VaultState.open;
    if (_wasOpen && !open) _search.clear();
    _wasOpen = open;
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
    final offerFill =
        await FillService.isToOffer &&
        (await FillService.instance.status())?.on == false;
    if (!mounted) return;
    setState(() {
      _outdated = outdated;
      _onlyHere = onlyHere;
      _sheetDone = sheetDone;
      _offerFill = offerFill;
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

  /// Joins this vault to the older one, with its sheet or the key the other
  /// device gave, then says which sheet to keep.
  Future<void> _join({bool withSheet = false}) async {
    final l10n = AppLocalizations.of(context);
    RecoveryKey? recovery;
    if (withSheet) {
      recovery = await showDialog<RecoveryKey>(
        context: context,
        builder: (_) => _SheetDialog(vault: _vault, join: true),
      );
      if (recovery == null || !mounted) return;
    }
    final how = await askHowToKeep(context, _vault);
    if (how == null || !mounted) return;
    await _run(
      () =>
          recovery == null
              ? _vault.accept(how)
              : _vault.joinWithRecoveryKey(recovery, how),
    );
    if (_error != null || !mounted) return;
    unawaited(SyncService.instance?.syncNow());
    final make = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.vaultJoinedTitle),
            content: Text(l10n.vaultJoinedBody),
            actions: [
              TextButton(
                key: const ValueKey('vault-joined-keep'),
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.vaultJoinedKeep),
              ),
              FilledButton(
                key: const ValueKey('vault-joined-new'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.vaultSheetNew),
              ),
            ],
          ),
    );
    // Neither: the page asks for a sheet until there is one.
    await VaultSheetPage.setDone(make == false);
    if (make == true && mounted) return _makeSheet();
    await _readAround();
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
                      onPressed: () => addToVault(context, _vault),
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
        VaultCodeField(vault: _vault)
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
    final shown = searchVault(all, _search.text);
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
        if (_vault.canJoin) _joinNotice(l10n),
        if (_vault.isOtherApart)
          VaultNotice(
            key: const ValueKey('vault-apart'),
            icon: Icons.call_merge,
            text: l10n.vaultOtherApart,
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
        // After the sheet: one thing asked at a time.
        if (_offerFill && _sheetDone)
          VaultNotice(
            key: const ValueKey('vault-fill-offer'),
            icon: Icons.password,
            text: l10n.vaultFillIntroTitle,
            hint: l10n.vaultFillIntro,
            actions: [
              TextButton(
                key: const ValueKey('vault-fill-offer-no'),
                onPressed: () async {
                  await FillService.setOffered();
                  await _readAround();
                },
                child: Text(l10n.vaultFillOfferNo),
              ),
              FilledButton(
                key: const ValueKey('vault-fill-offer-yes'),
                onPressed: () async {
                  await VaultFrame.push<void>(
                    context,
                    VaultFillSettingsPage(vault: _vault),
                  );
                  await _readAround();
                },
                child: Text(l10n.vaultFillStepDo),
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
            child: VaultSearchField(
              controller: _search,
              onChanged: () => setState(() {}),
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

  /// Two vaults made apart (vault design §3): this device's is the newer.
  Widget _joinNotice(AppLocalizations l10n) {
    final given = _vault.isGiven;
    final asked = !given && _vault.hasAsked;
    return VaultNotice(
      key: const ValueKey('vault-two'),
      icon: Icons.call_merge,
      text:
          given
              ? l10n.vaultJoinGiven
              : asked
              ? l10n.vaultJoinAsked
              : l10n.vaultTwo,
      hint: given || asked ? null : l10n.vaultTwoHint,
      strong: true,
      actions: [
        if (!given)
          TextButton(
            key: const ValueKey('vault-join-sheet'),
            onPressed: _busy ? null : () => _join(withSheet: true),
            child: Text(l10n.vaultHaveSheet),
          ),
        if (!asked)
          FilledButton(
            key: const ValueKey('vault-join'),
            onPressed: _busy ? null : (given ? _join : _ask),
            child: Text(l10n.vaultJoin),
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

/// The key of the sheet, read as people copy it, and tried.
class _SheetDialog extends StatefulWidget {
  const _SheetDialog({required this.vault, this.join = false});

  final Vault vault;

  /// The sheet of the vault to join, not of this one.
  final bool join;

  @override
  State<_SheetDialog> createState() => _SheetDialogState();
}

class _SheetDialogState extends State<_SheetDialog> {
  final _key = TextEditingController();
  String? _error;
  var _reading = false;

  /// Reads the key on a photo of the sheet, taken now; what is not sure is
  /// left to be corrected.
  Future<void> _photo() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _reading = true;
      _error = null;
    });
    String? seen;
    try {
      final text = await SheetPhoto.take();
      if (text == null) return;
      seen = RecoveryKey.lettersIn(text);
      if (mounted && seen == null) {
        setState(() => _error = l10n.vaultSheetPhotoUnread);
      }
    } catch (e) {
      debugPrint('Reading the sheet failed: ${e.runtimeType}');
      if (mounted) setState(() => _error = l10n.vaultSheetPhotoUnread);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
    if (seen == null || !mounted) return;
    _key.text = seen;
    await _submit();
    if (mounted && _error == l10n.vaultBadSheet) {
      setState(() => _error = l10n.vaultSheetPhotoCheck);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    try {
      final key = RecoveryKey.parse(_key.text);
      if (!await widget.vault.takesRecoveryKey(key, join: widget.join)) {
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
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('vault-sheet-typed'),
              controller: _key,
              autofocus: !SheetPhoto.available,
              autocorrect: false,
              enableSuggestions: false,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: l10n.vaultSheetEnter,
                hintText: 'XXXX-XXXX-XXXX-XXXX-…',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            if (SheetPhoto.available)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextButton.icon(
                  key: const ValueKey('vault-sheet-photo'),
                  icon:
                      _reading
                          ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Icon(Icons.photo_camera_outlined),
                  label: Text(l10n.vaultSheetPhoto),
                  onPressed: _reading ? null : _photo,
                ),
              ),
          ],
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
