import 'dart:async';

import 'package:Cephal/components/sync_help.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/device_name.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_errors.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

/// The devices of the sync (FR-12.1, FR-12.2, FR-12.7): this device, the
/// paired ones with their last sync, and the devices nearby to pair. While
/// the page is open, another device may ask to pair with this one.
class SyncDevicesPage extends StatefulWidget {
  const SyncDevicesPage({
    super.key,
    required this.service,
    this.embedded = false,
  });

  final SyncService service;

  /// Inside the settings page (FR-14.6): the list alone, without a bar.
  final bool embedded;

  static Future<void> show(BuildContext context) {
    final service = SyncService.instance;
    if (service == null) return Future.value();
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SyncDevicesPage(service: service)),
    );
  }

  @override
  State<SyncDevicesPage> createState() => _SyncDevicesPageState();
}

class _SyncDevicesPageState extends State<SyncDevicesPage> {
  StreamSubscription<Pairing>? _incoming;

  SyncService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    _incoming = _service.incomingPairings.listen(_showPairing);
    unawaited(_service.openPairing());
    _long = Timer(SyncHelp.after, () => setState(() => _lookedLong = true));
  }

  /// Whether the page has looked for devices long enough to help.
  var _lookedLong = false;
  Timer? _long;

  @override
  void dispose() {
    _long?.cancel();
    _incoming?.cancel();
    unawaited(_service.closePairing());
    super.dispose();
  }

  Future<void> _pair(FoundDevice device) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pairing = await _service.pair(device);
      if (!mounted) return;
      await _showPairing(pairing);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.syncPairFailed)));
    }
  }

  Future<void> _showPairing(Pairing pairing) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final paired = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PairingDialog(pairing: pairing),
    );
    if (!mounted) return;
    final name =
        pairing.deviceName.isEmpty ? pairing.platform : pairing.deviceName;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          paired == true ? l10n.syncPairDone(name) : l10n.syncPairFailed,
        ),
      ),
    );
  }

  Future<void> _forget(SyncPeer peer) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            content: Text(l10n.syncForgetConfirm(peer.name)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey('sync-forget-confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.syncForget),
              ),
            ],
          ),
    );
    if (yes == true) await _service.forget(peer.id);
  }

  /// Asks for a name; null when cancelled. [initial] fills the field,
  /// [helper] explains what the name changes.
  Future<String?> _askName({
    required String title,
    required String initial,
    required String helper,
    String? hint,
  }) => showDialog<String>(
    context: context,
    builder:
        (_) => _NameDialog(
          title: title,
          initial: initial,
          helper: helper,
          hint: hint,
        ),
  );

  Future<void> _renameThis() async {
    final l10n = AppLocalizations.of(context);
    final names = DeviceName.instance;
    final name = await _askName(
      title: l10n.syncRenameThis,
      initial: names.isCustom ? names.value : '',
      hint: DeviceIdentity.defaultName,
      helper:
          '${l10n.syncRenameThisHint} '
          '${l10n.syncNameDefault(DeviceIdentity.defaultName)}',
    );
    if (name == null) return;
    await names.set(name);
    if (mounted) setState(() {});
  }

  Future<void> _renamePeer(SyncPeer peer) async {
    final l10n = AppLocalizations.of(context);
    final name = await _askName(
      title: l10n.syncRenamePeer,
      initial: peer.name,
      helper: l10n.syncRenamePeerHint,
    );
    if (name == null || name.trim().isEmpty) return;
    await _service.renamePeer(peer.id, name);
  }

  static String shortId(String id) =>
      id.length < 8 ? id : '${id.substring(0, 4)} ${id.substring(4, 8)}';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final body = ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final identity = _service.identity;
        final canFind = _service.error == null && !_service.networkDenied;
        final nearby = [
          for (final d in _service.found.values)
            if (!_service.isPaired(d.id)) d,
        ];
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(l10n.syncIntro, style: theme.textTheme.bodyMedium),
            ),
            if (_service.newerVersion)
              Padding(
                key: const ValueKey('sync-newer-version'),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.upgrade, color: theme.colorScheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.syncNewerVersion,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            if (_service.error case final error?)
              SyncHelp.cannotStart(
                context,
                error,
                onRetry: () => unawaited(_service.openPairing()),
              )
            else if (_service.networkDenied)
              SyncHelp.denied(context),
            _Header(l10n.syncThisDevice),
            ListTile(
              key: const ValueKey('sync-this-device'),
              leading: const Icon(Icons.devices_outlined),
              title: Text(_service.deviceName()),
              trailing: IconButton(
                key: const ValueKey('sync-rename-this'),
                tooltip: l10n.syncRenameThis,
                icon: const Icon(Icons.edit_outlined),
                onPressed: _renameThis,
              ),
              subtitle:
                  identity == null
                      ? null
                      : Text(
                        '${_platformLabel(DeviceIdentity.platform)} · ${shortId(identity.id)}',
                      ),
            ),
            _Header(l10n.syncPairedDevices),
            if (_service.peers.isEmpty)
              ListTile(
                title: Text(
                  l10n.syncNoPaired,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            for (final peer in _service.peers)
              ListTile(
                key: ValueKey('sync-peer-${peer.id}'),
                leading: Icon(
                  _service.found.containsKey(peer.id)
                      ? Icons.wifi_tethering
                      : Icons.wifi_tethering_off,
                  color:
                      _service.found.containsKey(peer.id)
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                ),
                title: Text(peer.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _service.syncing.contains(peer.id)
                          ? l10n.syncRunning
                          : peer.lastSync == null
                          ? l10n.syncNever
                          : l10n.syncLast(
                            DateFormat.yMMMd(
                              locale,
                            ).add_Hm().format(peer.lastSync!),
                          ),
                    ),
                    Text(
                      _service.found.containsKey(peer.id)
                          ? l10n.syncOnNetwork
                          : l10n.syncOffNetwork,
                    ),
                    if (peer.lastError case final error?)
                      SyncErrorLine(error: error, peerName: peer.name),
                  ],
                ),
                isThreeLine: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: ValueKey('sync-rename-${peer.id}'),
                      tooltip: l10n.syncRenamePeer,
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _renamePeer(peer),
                    ),
                    IconButton(
                      tooltip: l10n.syncForget,
                      icon: const Icon(Icons.link_off),
                      onPressed: () => _forget(peer),
                    ),
                  ],
                ),
              ),
            if (_service.peers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('sync-now'),
                    // Also when a device is not on the network: it is
                    // looked for again first (#236).
                    onPressed:
                        _service.syncing.isEmpty
                            ? () => _service.syncNow(lookAgain: true)
                            : null,
                    icon: const Icon(Icons.sync),
                    label: Text(l10n.syncNow),
                  ),
                ),
              ),
            // Nothing can be found: the card at the top says why.
            if (nearby.isNotEmpty || canFind) _Header(l10n.syncNearby),
            if (nearby.isEmpty && canFind) ...[
              ListTile(
                leading: const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text(
                  l10n.syncLooking,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              // Not when a paired device is there: the network works.
              if (_lookedLong && _service.found.isEmpty)
                SyncHelp.usualCauses(context),
            ],
            for (final device in nearby)
              ListTile(
                key: ValueKey('sync-nearby-${device.id}'),
                leading: Icon(_platformIcon(device.platform)),
                title: Text(_platformLabel(device.platform)),
                subtitle: Text(shortId(device.id)),
                trailing: FilledButton(
                  onPressed: () => _pair(device),
                  child: Text(l10n.syncPair),
                ),
              ),
          ],
        );
      },
    );
    if (widget.embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(l10n.syncTitle)), body: body);
  }
}

/// The platform names of [FoundDevice.platform], as the user reads them.
String _platformLabel(String platform) => switch (platform) {
  'linux' => 'Linux',
  'macos' => 'macOS',
  'windows' => 'Windows',
  'android' => 'Android',
  'ios' => 'iOS',
  _ => platform,
};

IconData _platformIcon(String platform) => switch (platform) {
  'android' || 'ios' => Icons.smartphone,
  _ => Icons.computer,
};

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// The code, and the user's answer.
class _PairingDialog extends StatefulWidget {
  const _PairingDialog({required this.pairing});

  final Pairing pairing;

  @override
  State<_PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<_PairingDialog> {
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    // The other side refused or went away: nothing to confirm any more.
    widget.pairing.theirAnswer.then((yes) {
      if (!yes && mounted && !_waiting) {
        unawaited(widget.pairing.answer(false));
        Navigator.of(context).pop(false);
      }
    });
  }

  Future<void> _answer(bool yes) async {
    setState(() => _waiting = yes);
    final paired = await widget.pairing.answer(yes);
    if (mounted) Navigator.of(context).pop(paired);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = widget.pairing;
    final code = '${p.code.substring(0, 3)} ${p.code.substring(3)}';
    return AlertDialog(
      title: Text(
        l10n.syncPairTitle(
          p.deviceName.isEmpty ? _platformLabel(p.platform) : p.deviceName,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            code,
            key: const ValueKey('sync-pairing-code'),
            style: theme.textTheme.displaySmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 16),
          Text(_waiting ? l10n.syncPairWaiting : l10n.syncPairCheck),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _waiting ? null : () => _answer(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-codes-match'),
          onPressed: _waiting ? null : () => _answer(true),
          child: Text(l10n.syncCodesMatch),
        ),
      ],
    );
  }
}

/// Asks for a device name; pops it, or null when cancelled.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.helper,
    this.hint,
  });

  final String title;
  final String initial;
  final String helper;
  final String? hint;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('sync-name-field'),
        controller: _controller,
        autofocus: true,
        maxLength: DeviceName.maxLength,
        decoration: InputDecoration(
          labelText: l10n.syncNameLabel,
          hintText: widget.hint,
          helperText: widget.helper,
          helperMaxLines: 3,
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('sync-name-save'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// The last error with a paired device, as a sentence (#189): red when it
/// is a failure, plain when the device only did not answer. A tap shows the
/// error as it was caught, which can be copied.
class SyncErrorLine extends StatelessWidget {
  const SyncErrorLine({super.key, required this.error, required this.peerName});

  final String error;
  final String peerName;

  static String describe(SyncErrorKind kind, AppLocalizations l10n) =>
      switch (kind) {
        SyncErrorKind.unreachable => l10n.syncErrorUnreachable,
        SyncErrorKind.timeout => l10n.syncErrorTimeout,
        SyncErrorKind.unpaired => l10n.syncErrorUnpaired,
        SyncErrorKind.otherVersion => l10n.syncUpdateNeeded,
        SyncErrorKind.interrupted => l10n.syncErrorInterrupted,
        SyncErrorKind.other => l10n.syncErrorOther,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final kind = SyncErrorKind.of(error);
    return InkWell(
      key: const ValueKey('sync-error'),
      onTap: () => _showDetail(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: describe(kind, l10n)),
              TextSpan(
                text: ' · ${l10n.syncErrorDetail}',
                style: const TextStyle(decoration: TextDecoration.underline),
              ),
            ],
          ),
          style: TextStyle(
            color:
                kind.isFailure
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Future<void> _showDetail(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return showDialog<void>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(peerName),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(describe(SyncErrorKind.of(error), l10n)),
                  const SizedBox(height: 12),
                  SelectableText(
                    error,
                    key: const ValueKey('sync-error-text'),
                    style: Theme.of(
                      ctx,
                    ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: error));
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text(l10n.syncErrorCopy),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.syncErrorClose),
              ),
            ],
          ),
    );
  }
}
