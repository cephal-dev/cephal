import 'dart:async';

import 'package:Cephal/vault/vault.dart';
import 'package:flutter/widgets.dart';

/// Locks the vault after [after] without use (vault design §5.4): told by
/// [touch] when the user does something in it. A phone stops the timers of an
/// app left, so the time is looked at again when it comes back.
class VaultAutoLock with WidgetsBindingObserver {
  VaultAutoLock(this.vault, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    vault
      ..addListener(_follow)
      ..onUse = touch;
    WidgetsBinding.instance.addObserver(this);
  }

  final Vault vault;
  final DateTime Function() _clock;

  static const after = Duration(minutes: 5);

  Timer? _timer;
  DateTime? _lastUse;

  void dispose() {
    _timer?.cancel();
    vault
      ..removeListener(_follow)
      ..onUse = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _follow() {
    if (vault.state != VaultState.open) {
      _timer?.cancel();
      _timer = null;
      _lastUse = null;
    } else if (_lastUse == null) {
      touch();
    }
  }

  /// The vault was used.
  void touch() {
    if (vault.state != VaultState.open) return;
    _lastUse = _clock();
    _timer ??= Timer(after, _check);
  }

  void _check() {
    _timer = null;
    final since = _lastUse;
    if (since == null) return;
    final left = after - _clock().difference(since);
    if (left <= Duration.zero) {
      vault.lock();
    } else {
      _timer = Timer(left, _check);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _timer?.cancel();
    _check();
  }
}
