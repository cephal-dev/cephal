import 'dart:convert';
import 'dart:io';

import 'package:Cephal/sync/net/noise.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the device's private key is kept.
abstract class KeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// For tests and tools.
class MemoryKeyStore implements KeyStore {
  final _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

/// The platform's secure storage (Keychain, Keystore, libsecret, DPAPI).
/// Where it does not work (a Linux desktop with no keyring), a file only
/// the user can read, next to the database.
class SecureKeyStore implements KeyStore {
  SecureKeyStore(this.fallbackDirectory);

  final String fallbackDirectory;

  /// Readable after the first unlock, so that a sync in the background
  /// (§7.4) reads the key while the phone is locked.
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  /// How the key was written before step 7: readable while unlocked only.
  static const _unlockedOnly = FlutterSecureStorage();

  File _file(String key) => File('$fallbackDirectory/.$key');

  /// On a phone the secure storage is always there: when it fails (locked,
  /// an error), reading must fail too, never look like "no key yet", or a
  /// new key would replace the paired one.
  static bool get _mustHaveStorage => Platform.isIOS || Platform.isAndroid;

  @override
  Future<String?> read(String key) async {
    try {
      final value = await _storage.read(key: key);
      if (value != null) return value;
      if (Platform.isIOS) {
        final old = await _unlockedOnly.read(key: key);
        if (old != null) {
          await _storage.write(key: key, value: old);
          await _unlockedOnly.delete(key: key);
          return old;
        }
      }
    } catch (e) {
      if (_mustHaveStorage) rethrow;
      debugPrint('secure storage unavailable: $e');
    }
    final file = _file(key);
    return await file.exists() ? (await file.readAsString()).trim() : null;
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      return;
    } catch (e) {
      if (_mustHaveStorage) rethrow;
      debugPrint('secure storage unavailable, using a file: $e');
    }
    final file = _file(key);
    await file.writeAsString(value, flush: true);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['600', file.path]);
    }
  }
}

/// The short id of a device: the first 8 bytes of the SHA-256 of its public
/// key, in hex. It is what the network announcement carries (§7.1) and the
/// `peer_id` of `sync_peer`.
String deviceIdOf(List<int> publicKey) =>
    crypto.sha256.convert(publicKey).toString().substring(0, 16);

/// The 6 digits both screens show while pairing (§7.2), from the handshake
/// hash: equal on both devices unless someone sits in the middle.
String pairingCode(Uint8List handshakeHash) {
  final digest =
      crypto.sha256.convert([
        ...utf8.encode('cephal-pairing-code'),
        ...handshakeHash,
      ]).bytes;
  var n = 0;
  for (var i = 0; i < 6; i++) {
    n = n * 256 + digest[i];
  }
  return (n % 1000000).toString().padLeft(6, '0');
}

/// This device's long-term key pair (§7.2), made on first use.
class DeviceIdentity {
  DeviceIdentity._(this.keyPair, this.publicKey);

  final SimpleKeyPair keyPair;
  final Uint8List publicKey;

  String get id => deviceIdOf(publicKey);

  static const _storeKey = 'cephal_sync_private_key';

  /// The device's key, made and saved the first time unless [create] is
  /// false: a sync in the background never makes one (no key means no
  /// device paired).
  static Future<DeviceIdentity> load(
    KeyStore store, {
    bool create = true,
  }) async {
    final saved = await store.read(_storeKey);
    if (saved != null) {
      final pair = await noiseKeyPair(base64Decode(saved));
      return DeviceIdentity._(pair, await publicKeyOf(pair));
    }
    if (!create) throw StateError('no device key');
    final pair = await newNoiseKeyPair();
    await store.write(
      _storeKey,
      base64Encode(await pair.extractPrivateKeyBytes()),
    );
    return DeviceIdentity._(pair, await publicKeyOf(pair));
  }

  /// The platform, for the list of devices found: never a name of the
  /// user's (§7.1).
  static String get platform {
    if (kIsWeb) return 'web';
    return Platform.operatingSystem;
  }

  /// The default name shown on the other device once paired: the
  /// computer's name, sent only inside the encrypted pairing.
  static String get defaultName {
    try {
      return Platform.localHostname;
    } catch (_) {
      return platform;
    }
  }
}
