import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:cryptography/cryptography.dart';

/// The key of a vault, sealed for one other device (vault design §6.1): how
/// a device opened by its user lets another in, without anything to type.
///
/// It is made for the public key learnt at pairing, checked then by the six
/// digits on both screens, never for one that came with a request. Only that
/// device opens it, so it travels by the sync like the rest, even through a
/// third device.
///
/// X25519 between a key made for this grant alone and the device's, then
/// HKDF and AES-256-GCM.
class VaultGrant {
  const VaultGrant._({
    required this.to,
    required this.vaultId,
    required this.keyId,
    required Uint8List ephemeral,
    required WrappedKey wrapped,
  }) : _ephemeral = ephemeral,
       _wrapped = wrapped;

  /// The id of the device it is for (`deviceIdOf` its public key).
  final String to;
  final String vaultId;

  /// The name of the vault key, in hex.
  final String keyId;
  final Uint8List _ephemeral;
  final WrappedKey _wrapped;

  static final _x25519 = X25519();
  static const _info = 'cephal vault grant v1';

  static Future<VaultGrant> make({
    required VaultHeader header,
    required Uint8List key,
    required Uint8List devicePublicKey,
  }) async {
    final ephemeral = await _x25519.newKeyPair();
    final public = Uint8List.fromList(
      (await ephemeral.extractPublicKey()).bytes,
    );
    final to = deviceIdOf(devicePublicKey);
    final keyId = hexOf(header.keyId);
    final shared = await _x25519.sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey: SimplePublicKey(
        devicePublicKey,
        type: KeyPairType.x25519,
      ),
    );
    return VaultGrant._(
      to: to,
      vaultId: header.vaultId,
      keyId: keyId,
      ephemeral: public,
      wrapped: await WrappedKey.wrap(
        key,
        by: await _wrapping(shared, public, devicePublicKey),
        aad: _aad(header.vaultId, keyId, to),
      ),
    );
  }

  /// The vault key, by the device it was made for. [VaultError.wrongKey]
  /// when it was made for another, or does not hold the key of [header].
  Future<Uint8List> open({
    required VaultHeader header,
    required DeviceIdentity device,
  }) async {
    const wrong = VaultException(VaultError.wrongKey);
    if (vaultId != header.vaultId || to != device.id) throw wrong;
    final SecretKey shared;
    try {
      shared = await _x25519.sharedSecretKey(
        keyPair: device.keyPair,
        remotePublicKey: SimplePublicKey(_ephemeral, type: KeyPairType.x25519),
      );
    } catch (_) {
      throw wrong;
    }
    final key = await _wrapped.unwrap(
      by: await _wrapping(shared, _ephemeral, device.publicKey),
      aad: _aad(vaultId, keyId, to),
    );
    // Another device could seal any key: only the vault's is taken.
    if (!await header.isKey(key)) throw wrong;
    return key;
  }

  static Future<Uint8List> _wrapping(
    SecretKey shared,
    List<int> ephemeral,
    List<int> device,
  ) async => VaultCrypto.derive(
    await shared.extractBytes(),
    salt: [...ephemeral, ...device],
    info: _info,
  );

  static List<int> _aad(String vaultId, String keyId, String to) =>
      utf8.encode('cephal vault grant v1|$vaultId|$keyId|$to');

  Map<String, Object> toJson() => {
    'to': to,
    'vault': vaultId,
    'key': keyId,
    'ephemeral': base64Encode(_ephemeral),
    ..._wrapped.toJson(),
  };

  static VaultGrant fromJson(Map<String, Object?> json) {
    try {
      final ephemeral = base64Decode(json['ephemeral'] as String);
      if (ephemeral.length != 32) throw const FormatException();
      return VaultGrant._(
        to: json['to'] as String,
        vaultId: json['vault'] as String,
        keyId: json['key'] as String,
        ephemeral: ephemeral,
        wrapped: WrappedKey.fromJson(json),
      );
    } on FormatException {
      throw const VaultException(VaultError.damaged);
    } on TypeError {
      throw const VaultException(VaultError.damaged);
    }
  }
}
