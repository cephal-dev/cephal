import 'package:Cephal/vault/device_keys.dart';
import 'package:flutter/services.dart';

/// The secure storage of a device in a test: a phone with [guards], whose
/// user is recognised or not.
class MemorySecretStore implements SecretStore {
  MemorySecretStore({this.guards = false});

  bool guards;

  /// Whether the phone recognises its user; else they gave up.
  bool recognised = true;

  /// A Linux desktop with no keyring.
  bool broken = false;

  final values = <String, String>{};
  final guarded = <String, String>{};

  @override
  Future<bool> get canGuard async => guards;

  Map<String, String> _of(bool guarded) {
    if (broken) throw PlatformException(code: 'no keyring');
    if (guarded && !recognised) throw PlatformException(code: 'cancelled');
    return guarded ? this.guarded : values;
  }

  @override
  Future<String?> read(
    String name, {
    required bool guarded,
    String? reason,
  }) async => _of(guarded)[name];

  @override
  Future<void> write(
    String name,
    String value, {
    required bool guarded,
    String? reason,
  }) async => _of(guarded)[name] = value;

  @override
  Future<void> delete(String name, {required bool guarded}) async =>
      (guarded ? this.guarded : values).remove(name);
}
