import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';

/// The header of a vault (vault design §4.1): the name of its key, and the
/// key wrapped by the recovery key. It is stored and synced as it is: without
/// the recovery sheet, it opens nothing.
///
/// The devices keep the key themselves (`DeviceKeys`) and give it to each
/// other (`VaultGrant`): there is no passphrase to remember, nor one to
/// guess from a stolen backup.
class VaultHeader {
  VaultHeader._({
    required this.vaultId,
    required this.keyId,
    required WrappedKey byRecovery,
  }) : _byRecovery = byRecovery;

  static const format = 1;

  final String vaultId;

  /// The name of the vault key ([VaultCrypto.keyId]).
  final Uint8List keyId;
  final WrappedKey _byRecovery;

  /// A new vault, with the key to use now and the recovery key to print.
  static Future<({VaultHeader header, Uint8List key, RecoveryKey recovery})>
  create({required String vaultId}) async {
    final key = VaultCrypto.randomBytes(VaultCrypto.keyLength);
    final keyId = await VaultCrypto.keyId(key);
    final made = await _withRecovery(vaultId, keyId, key);
    return (header: made.header, key: key, recovery: made.recovery);
  }

  /// The same vault with a new recovery key, for a sheet lost or seen. A
  /// backup made before still opens with the old sheet.
  Future<({VaultHeader header, RecoveryKey recovery})> withNewRecoveryKey(
    Uint8List key,
  ) => _withRecovery(vaultId, keyId, key);

  static Future<({VaultHeader header, RecoveryKey recovery})> _withRecovery(
    String vaultId,
    Uint8List keyId,
    Uint8List key,
  ) async {
    final recovery = RecoveryKey.random();
    return (
      header: VaultHeader._(
        vaultId: vaultId,
        keyId: keyId,
        byRecovery: await WrappedKey.wrap(
          key,
          by: await _recoveryKey(recovery),
          aad: _aad(vaultId, keyId),
        ),
      ),
      recovery: recovery,
    );
  }

  /// The vault key, or [VaultError.wrongKey].
  Future<Uint8List> openWithRecoveryKey(RecoveryKey recovery) async =>
      _byRecovery.unwrap(
        by: await _recoveryKey(recovery),
        aad: _aad(vaultId, keyId),
      );

  /// Whether [key] is the key of this vault.
  Future<bool> isKey(List<int> key) async =>
      hexOf(await VaultCrypto.keyId(key)) == hexOf(keyId);

  static Future<Uint8List> _recoveryKey(RecoveryKey recovery) =>
      VaultCrypto.derive(recovery.bytes, info: 'cephal vault wrap recovery v1');

  static List<int> _aad(String vaultId, Uint8List keyId) =>
      utf8.encode('cephal vault header v1|$vaultId|${hexOf(keyId)}|recovery');

  String encode() => jsonEncode({
    'format': format,
    'vault': vaultId,
    'key': hexOf(keyId),
    'recovery': _byRecovery.toJson(),
  });

  /// Reads a header, whoever wrote it.
  static VaultHeader decode(String text) {
    const damaged = VaultException(VaultError.damaged);
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      if ((json['format'] as int) > format) {
        throw const VaultException(VaultError.newer);
      }
      final id = json['key'] as String;
      if (json['format'] != format || !RegExp(r'^[0-9a-f]{16}$').hasMatch(id)) {
        throw damaged;
      }
      return VaultHeader._(
        vaultId: json['vault'] as String,
        keyId: Uint8List.fromList([
          for (var i = 0; i < id.length; i += 2)
            int.parse(id.substring(i, i + 2), radix: 16),
        ]),
        byRecovery: WrappedKey.fromJson(json['recovery']),
      );
    } on FormatException {
      throw damaged;
    } on TypeError {
      throw damaged;
    }
  }
}

String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// A vault key, encrypted by another key.
class WrappedKey {
  const WrappedKey(this.nonce, this.box);

  final Uint8List nonce;
  final Uint8List box;

  static Future<WrappedKey> wrap(
    Uint8List key, {
    required List<int> by,
    required List<int> aad,
  }) async {
    final nonce = VaultCrypto.randomBytes(VaultCrypto.nonceLength);
    return WrappedKey(
      nonce,
      await VaultCrypto.encrypt(key, key: by, nonce: nonce, aad: aad),
    );
  }

  Future<Uint8List> unwrap({
    required List<int> by,
    required List<int> aad,
  }) async =>
      await VaultCrypto.decrypt(box, key: by, nonce: nonce, aad: aad) ??
      (throw const VaultException(VaultError.wrongKey));

  Map<String, String> toJson() => {
    'nonce': base64Encode(nonce),
    'box': base64Encode(box),
  };

  /// A [FormatException] or a [TypeError] when [json] is not [toJson]'s.
  static WrappedKey fromJson(Object? json) {
    final map = json as Map<String, Object?>;
    final nonce = base64Decode(map['nonce'] as String);
    final box = base64Decode(map['box'] as String);
    if (nonce.length != VaultCrypto.nonceLength ||
        box.length != VaultCrypto.keyLength + VaultCrypto.tagLength) {
      throw const FormatException();
    }
    return WrappedKey(nonce, box);
  }
}
