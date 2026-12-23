import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// How this device opens the vault (vault design §5).
enum UnlockWay {
  /// The phone itself asks: Face ID, the fingerprint, or the phone's code
  /// when they do not work.
  device,

  /// A code of the vault's own, on a computer or a phone with no lock.
  code,
}

/// The secrets of this device, in the storage of the system made for them.
/// [guarded] ones are given back only once the phone has recognised its
/// user: the system checks it, not Cephal.
abstract class SecretStore {
  /// Whether [guarded] secrets can be kept here.
  Future<bool> get canGuard;
  Future<String?> read(String name, {required bool guarded, String? reason});
  Future<void> write(
    String name,
    String value, {
    required bool guarded,
    String? reason,
  });
  Future<void> delete(String name, {required bool guarded});
}

/// Keychain, Keystore, libsecret, Windows' own. Apart from the other secrets
/// of the app: nothing done for those touches these.
class SystemSecretStore implements SecretStore {
  static const _account = 'cephal_vault';

  static FlutterSecureStorage _storage({
    required bool guarded,
    String? reason,
  }) => FlutterSecureStorage(
    iOptions: IOSOptions(
      accountName: guarded ? '${_account}_guarded' : _account,
      // Gone with the phone's code, never in an iCloud or computer backup.
      accessibility:
          guarded
              ? KeychainAccessibility.passcode
              : KeychainAccessibility.unlocked_this_device,
      accessControlFlags: [if (guarded) AccessControlFlag.userPresence],
    ),
    aOptions:
        guarded
            ? AndroidOptions.biometric(
              storageNamespace: '${_account}_guarded',
              enforceBiometrics: true,
              // An error must never erase the key of the vault.
              resetOnError: false,
              biometricPromptTitle: reason,
              biometricPromptSubtitle: '',
            )
            : const AndroidOptions(
              storageNamespace: _account,
              resetOnError: false,
            ),
  );

  @override
  Future<bool> get canGuard async => Platform.isIOS || Platform.isAndroid;

  @override
  Future<String?> read(String name, {required bool guarded, String? reason}) =>
      _storage(guarded: guarded, reason: reason).read(key: name);

  @override
  Future<void> write(
    String name,
    String value, {
    required bool guarded,
    String? reason,
  }) =>
      _storage(guarded: guarded, reason: reason).write(key: name, value: value);

  @override
  Future<void> delete(String name, {required bool guarded}) =>
      _storage(guarded: guarded).delete(key: name);
}

/// Where this device keeps the key of the vault, once it was made here or
/// given by another device: behind Face ID or the fingerprint on a phone, or
/// behind a code.
///
/// The code alone would be quickly guessed. What it protects never leaves the
/// keyring of the system, which itself opens with the user's session: a copy
/// of Cephal's files is of no use, with or without the code.
class DeviceKeys {
  DeviceKeys({
    SecretStore? store,
    DateTime Function()? clock,
    this.kdf = const VaultKdf(),
  }) : _store = store ?? SystemSecretStore(),
       _clock = clock ?? DateTime.now;

  final SecretStore _store;
  final DateTime Function() _clock;
  final VaultKdf kdf;

  static const minCodeLength = 6;

  /// Wrong codes allowed before the app makes the user wait, as its lock does
  /// (FR-11.11).
  static const freeAttempts = 5;
  static const firstWait = Duration(seconds: 30);
  static const maxWait = Duration(minutes: 15);

  static bool isValidCode(String code) =>
      VaultKdf.canonical(code).length >= minCodeLength;

  static String _wayName(String vault) => 'way:$vault';
  static String _keyName(String vault) => 'key:$vault';

  /// Whether [UnlockWay.device] can be offered.
  Future<bool> get canUseDevice => _store.canGuard;

  Future<Map<String, Object?>?> _way(String vault) async {
    final String? text;
    try {
      text = await _store.read(_wayName(vault), guarded: false);
    } catch (e) {
      debugPrint('Vault: no secure storage: ${e.runtimeType}');
      throw const VaultException(VaultError.noKeyring);
    }
    if (text == null) return null;
    try {
      return jsonDecode(text) as Map<String, Object?>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeWay(String vault, Map<String, Object?> way) async {
    try {
      await _store.write(_wayName(vault), jsonEncode(way), guarded: false);
    } catch (e) {
      debugPrint('Vault: no secure storage: ${e.runtimeType}');
      throw const VaultException(VaultError.noKeyring);
    }
  }

  /// How [vault] opens here; null when this device does not have its key.
  Future<UnlockWay?> wayOf(String vault) async =>
      UnlockWay.values.asNameMap()[(await _way(vault))?['way']];

  /// Keeps [key] behind Face ID, the fingerprint or the phone's code. The
  /// phone may ask for it now, with [reason].
  Future<void> keepWithDevice(
    String vault,
    Uint8List key, {
    String? reason,
  }) async {
    await _store.write(
      _keyName(vault),
      base64Encode(key),
      guarded: true,
      reason: reason,
    );
    await _writeWay(vault, {'way': UnlockWay.device.name});
  }

  /// Keeps [key] behind [code].
  Future<void> keepWithCode(String vault, Uint8List key, String code) async {
    if (!isValidCode(code)) throw ArgumentError('the code is too short');
    final salt = VaultCrypto.randomBytes(16);
    final wrapped = await WrappedKey.wrap(
      key,
      by: await _codeKey(kdf, code, salt),
      aad: _aad(vault),
    );
    await _writeWay(vault, {
      'way': UnlockWay.code.name,
      'kdf': kdf.toJson(),
      'salt': base64Encode(salt),
      'wrapped': wrapped.toJson(),
    });
    // The phone's own way before, if any.
    if (await _store.canGuard) {
      await _store.delete(_keyName(vault), guarded: true);
    }
  }

  static List<int> _aad(String vault) =>
      utf8.encode('cephal vault device code v1|$vault');

  static Future<Uint8List> _codeKey(
    VaultKdf kdf,
    String code,
    List<int> salt,
  ) async => VaultCrypto.derive(
    await kdf.derive(code, salt),
    info: 'cephal vault device code v1',
  );

  /// The key, once the phone has recognised its user; null when they gave
  /// up or it did not. [VaultError.keyLost] when the phone no longer has it:
  /// its code was removed, or the app came from a backup of another phone.
  Future<Uint8List?> openWithDevice(String vault, {String? reason}) async {
    final String? text;
    try {
      text = await _store.read(_keyName(vault), guarded: true, reason: reason);
    } catch (e) {
      // Cancelled, or not recognised: the systems do not say it alike.
      debugPrint('Vault: the device did not open it: ${e.runtimeType}');
      return null;
    }
    if (text == null) throw const VaultException(VaultError.keyLost);
    return base64Decode(text);
  }

  /// Until when no code is taken, after too many wrong ones; null when one
  /// can be typed.
  Future<DateTime?> waitUntil(String vault) async => _waitOf(await _way(vault));

  DateTime? _waitOf(Map<String, Object?>? way) {
    final at = way?['waitUntil'];
    if (at is! int) return null;
    final until = DateTime.fromMillisecondsSinceEpoch(at);
    return until.isAfter(_clock()) ? until : null;
  }

  /// The key, or [VaultError.wrongKey]; [VaultError.wait] after too many
  /// wrong codes.
  Future<Uint8List> openWithCode(String vault, String code) async {
    final way = await _way(vault);
    if (way == null || way['way'] != UnlockWay.code.name) {
      throw const VaultException(VaultError.keyLost);
    }
    if (_waitOf(way) != null) throw const VaultException(VaultError.wait);
    final Uint8List key;
    try {
      key = await WrappedKey.fromJson(way['wrapped']).unwrap(
        by: await _codeKey(
          VaultKdf.fromJson(way['kdf'] as Map<String, Object?>),
          code,
          base64Decode(way['salt'] as String),
        ),
        aad: _aad(vault),
      );
    } on VaultException {
      await _failed(vault, way);
      rethrow;
    } on FormatException {
      throw const VaultException(VaultError.keyLost);
    } on TypeError {
      throw const VaultException(VaultError.keyLost);
    }
    if (way.containsKey('failures')) {
      await _writeWay(vault, {
        for (final MapEntry(:key, :value) in way.entries)
          if (key != 'failures' && key != 'waitUntil') key: value,
      });
    }
    return key;
  }

  /// 30 s after the fifth wrong code, then twice as long each time. Kept, so
  /// that quitting the app does not reset it.
  Future<void> _failed(String vault, Map<String, Object?> way) async {
    final failures = (way['failures'] as int? ?? 0) + 1;
    final extra = failures - freeAttempts;
    final seconds = min(
      firstWait.inSeconds * pow(2, max(0, min(extra, 10))).toInt(),
      maxWait.inSeconds,
    );
    await _writeWay(vault, {
      ...way,
      'failures': failures,
      if (extra >= 0)
        'waitUntil':
            _clock().add(Duration(seconds: seconds)).millisecondsSinceEpoch,
    });
  }

  /// Forgets the key of [vault] on this device.
  Future<void> forget(String vault) async {
    await _store.delete(_wayName(vault), guarded: false);
    if (await _store.canGuard) {
      await _store.delete(_keyName(vault), guarded: true);
    }
  }
}
