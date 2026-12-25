import 'dart:async';

import 'package:Cephal/vault/vault.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Locks the vault after [after] without use (vault design §5.4): told by
/// [touch] when the user does something in it. A phone stops the timers of an
/// app left, so the time is looked at again when it comes back.
class VaultAutoLock with WidgetsBindingObserver {
  VaultAutoLock(this.vault, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    vault
      ..addListener(_follow)
      ..onUse = touch;
    after.addListener(_restart);
    WidgetsBinding.instance.addObserver(this);
  }

  final Vault vault;
  final DateTime Function() _clock;

  /// How long without use, as set on this device.
  static final after = ValueNotifier(const Duration(minutes: 5));

  /// What can be chosen, in minutes.
  static const choices = [1, 5, 15, 60];
  static const _key = 'vault.auto_lock_minutes';

  static Future<void> load() async {
    final minutes = (await SharedPreferences.getInstance()).getInt(_key);
    if (choices.contains(minutes)) after.value = Duration(minutes: minutes!);
  }

  static Future<void> set(int minutes) async {
    after.value = Duration(minutes: minutes);
    await (await SharedPreferences.getInstance()).setInt(_key, minutes);
  }

  Timer? _timer;
  DateTime? _lastUse;

  void dispose() {
    _timer?.cancel();
    vault
      ..removeListener(_follow)
      ..onUse = null;
    after.removeListener(_restart);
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
    _timer ??= Timer(after.value, _check);
  }

  void _check() {
    _timer = null;
    final since = _lastUse;
    if (since == null) return;
    final left = after.value - _clock().difference(since);
    if (left <= Duration.zero) {
      vault.lock();
    } else {
      _timer = Timer(left, _check);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) check();
  }

  /// Locks the vault now if it was not used for that long: the timer may
  /// have been stopped meanwhile.
  void check() => _restart();

  void _restart() {
    _timer?.cancel();
    _check();
  }
}
