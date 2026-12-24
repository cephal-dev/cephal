import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/vault/vault_errors.dart';
import 'package:cryptography/cryptography.dart';

/// The encryption of the vault (vault design §4): standard constructions
/// only, which Kotlin, Swift and a script read too, from the same vectors
/// (`test/vault/vectors.json`).
class VaultCrypto {
  VaultCrypto._();

  static const keyLength = 32;
  static const saltLength = 32;
  static const nonceLength = 12;
  static const tagLength = 16;
  static const keyIdLength = 8;

  /// The version of [seal]'s envelope.
  static const version = 1;

  /// What is encrypted is filled up to a multiple of this, so that its
  /// length does not tell the password's.
  static const padding = 256;

  static final _random = Random.secure();

  static Uint8List randomBytes(int length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) _random.nextInt(256),
  ]);

  static final _aes = AesGcm.with256bits();

  /// HKDF-SHA256 of [key], for one use named by [info].
  static Future<Uint8List> derive(
    List<int> key, {
    List<int> salt = const [],
    required String info,
    int length = keyLength,
  }) async {
    final out = await Hkdf(hmac: Hmac.sha256(), outputLength: length).deriveKey(
      secretKey: SecretKey(key),
      nonce: salt,
      info: utf8.encode(info),
    );
    return Uint8List.fromList(await out.extractBytes());
  }

  /// The name of a vault key, written with what it encrypted: not a secret,
  /// and nothing of the key can be learnt from it.
  static Future<Uint8List> keyId(List<int> vaultKey) =>
      derive(vaultKey, info: 'cephal vault key id v1', length: keyIdLength);

  /// Several texts as one, so that no two lists give the same bytes.
  static Uint8List _joined(List<String> parts) {
    final out = BytesBuilder();
    for (final part in parts) {
      final bytes = utf8.encode(part);
      out
        ..add((ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List())
        ..add(bytes);
    }
    return out.takeBytes();
  }

  /// AES-256-GCM of [plain] with [key], which must never encrypt twice with
  /// the same [nonce]: `ciphertext | tag`.
  static Future<Uint8List> encrypt(
    List<int> plain, {
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
  }) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: aad,
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  /// Null when it was not made with [key], [nonce] and [aad], or was changed.
  static Future<Uint8List?> decrypt(
    Uint8List sealed, {
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
  }) async {
    if (sealed.length < tagLength) return null;
    final end = sealed.length - tagLength;
    try {
      final plain = await _aes.decrypt(
        SecretBox(
          Uint8List.sublistView(sealed, 0, end),
          nonce: nonce,
          mac: Mac(Uint8List.sublistView(sealed, end)),
        ),
        secretKey: SecretKey(key),
        aad: aad,
      );
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  /// What binds an envelope to its place: moved to another vault, item or
  /// revision, it does not open.
  static Uint8List aadOf(VaultPlace place) =>
      _joined(['cephal vault revision v1', place.vault, place.item, place.id]);

  /// Encrypts [text], one version of an item (§4.2):
  ///
  /// `version (1) | key id (8) | salt (32) | nonce (12) | ciphertext | tag`
  ///
  /// The key is new for each envelope, so no nonce can repeat under one.
  static Future<Uint8List> seal(
    String text, {
    required List<int> vaultKey,
    required VaultPlace place,
    @visibleForVectors Uint8List? salt,
    @visibleForVectors Uint8List? nonce,
  }) async {
    salt ??= randomBytes(saltLength);
    nonce ??= randomBytes(nonceLength);
    final sealed = await encrypt(
      pad(utf8.encode(text)),
      key: await derive(vaultKey, salt: salt, info: _revisionInfo),
      nonce: nonce,
      aad: aadOf(place),
    );
    return Uint8List.fromList([
      version,
      ...await keyId(vaultKey),
      ...salt,
      ...nonce,
      ...sealed,
    ]);
  }

  static const _revisionInfo = 'cephal vault revision v1';
  static const _headLength = 1 + keyIdLength + saltLength + nonceLength;

  /// The id of the key that opens [envelope].
  static Uint8List keyIdOf(Uint8List envelope) {
    _checkHead(envelope);
    return Uint8List.sublistView(envelope, 1, 1 + keyIdLength);
  }

  static void _checkHead(Uint8List envelope) {
    if (envelope.isEmpty) throw const VaultException(VaultError.damaged);
    if (envelope[0] > version) throw const VaultException(VaultError.newer);
    if (envelope[0] != version || envelope.length < _headLength + tagLength) {
      throw const VaultException(VaultError.damaged);
    }
  }

  /// The text of [seal], or a [VaultException].
  static Future<String> open(
    Uint8List envelope, {
    required List<int> vaultKey,
    required VaultPlace place,
  }) async {
    _checkHead(envelope);
    const saltAt = 1 + keyIdLength;
    const nonceAt = saltAt + saltLength;
    final plain = await decrypt(
      Uint8List.sublistView(envelope, _headLength),
      key: await derive(
        vaultKey,
        salt: Uint8List.sublistView(envelope, saltAt, nonceAt),
        info: _revisionInfo,
      ),
      nonce: Uint8List.sublistView(envelope, nonceAt, _headLength),
      aad: aadOf(place),
    );
    if (plain == null) throw const VaultException(VaultError.damaged);
    try {
      return utf8.decode(unpad(plain));
    } on FormatException {
      throw const VaultException(VaultError.damaged);
    }
  }

  /// The length of [bytes] on 4 bytes, [bytes], then zeros.
  static Uint8List pad(List<int> bytes) {
    final length = 4 + bytes.length;
    final out = Uint8List((length + padding - 1) ~/ padding * padding);
    ByteData.sublistView(out).setUint32(0, bytes.length);
    out.setRange(4, length, bytes);
    return out;
  }

  static Uint8List unpad(Uint8List padded) {
    if (padded.length < 4) throw const VaultException(VaultError.damaged);
    final length = ByteData.sublistView(padded).getUint32(0);
    if (length > padded.length - 4) {
      throw const VaultException(VaultError.damaged);
    }
    return Uint8List.sublistView(padded, 4, 4 + length);
  }
}

/// Where an encrypted version of an item is.
class VaultPlace {
  const VaultPlace({required this.vault, required this.item, required this.id});

  /// The id of the vault, of the item, and of this version of it.
  final String vault;
  final String item;
  final String id;
}

/// A parameter given by the test vectors only: chosen by the caller, a salt
/// or a nonce that comes twice gives the secrets away.
const visibleForVectors = _VisibleForVectors();

class _VisibleForVectors {
  const _VisibleForVectors();
}
