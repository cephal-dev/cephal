import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// How slowly the passphrase becomes a key (Argon2id, RFC 9106): what makes
/// guessing it expensive for who has a copy of the vault.
class VaultKdf {
  const VaultKdf({
    this.memory = 64 * 1024,
    this.iterations = 3,
    this.parallelism = 1,
  });

  /// In KiB.
  final int memory;
  final int iterations;
  final int parallelism;

  /// The least OWASP asks for: a header with less was not made by us.
  static const _minMemory = 19 * 1024;
  static const _minIterations = 2;

  /// A header comes from the sync or a backup: one that asks for all the
  /// memory of the phone is refused.
  static const _maxMemory = 512 * 1024;
  static const _maxIterations = 20;
  static const _maxParallelism = 8;

  bool get isSound =>
      memory >= _minMemory &&
      memory <= _maxMemory &&
      iterations >= _minIterations &&
      iterations <= _maxIterations &&
      parallelism >= 1 &&
      parallelism <= _maxParallelism;

  /// About a second of work and [memory]: in an isolate of its own.
  Future<Uint8List> derive(String passphrase, List<int> salt) {
    final secret = utf8.encode(canonical(passphrase));
    final (m, t, p) = (memory, iterations, parallelism);
    return Isolate.run(() async {
      final key = await DartArgon2id(
        memory: m,
        iterations: t,
        parallelism: p,
        hashLength: VaultCrypto.keyLength,
        maxIsolates: 0,
      ).deriveKey(secretKey: SecretKey(secret), nonce: salt);
      return Uint8List.fromList(await key.extractBytes());
    });
  }

  /// The passphrase as every device writes it: spaces at the ends left out,
  /// several as one, and a letter with its accent as one character, which
  /// some keyboards send as two.
  static String canonical(String passphrase) {
    const marks = {
      '\u0300': ('aeiounAEIOUN', 'àèìòùǹÀÈÌÒÙǸ'),
      '\u0301': ('aeiouycnszAEIOUYCNSZ', 'áéíóúýćńśźÁÉÍÓÚÝĆŃŚŹ'),
      '\u0302': ('aeiouAEIOU', 'âêîôûÂÊÎÔÛ'),
      '\u0303': ('anoANO', 'ãñõÃÑÕ'),
      '\u0308': ('aeiouyAEIOUY', 'äëïöüÿÄËÏÖÜŸ'),
      '\u030a': ('auAU', 'åůÅŮ'),
      '\u030c': ('cenrszCENRSZ', 'čěňřšžČĚŇŘŠŽ'),
      '\u0327': ('csCS', 'çşÇŞ'),
    };
    final out = StringBuffer();
    final text = passphrase.trim().replaceAll(RegExp(r'\s+'), ' ');
    for (var i = 0; i < text.length; i++) {
      final mark = i + 1 < text.length ? marks[text[i + 1]] : null;
      final at = mark == null ? -1 : mark.$1.indexOf(text[i]);
      if (at < 0) {
        out.write(text[i]);
      } else {
        out.write(mark!.$2[at]);
        i++;
      }
    }
    return out.toString();
  }

  Map<String, Object> toJson() => {
    'name': 'argon2id',
    'm': memory,
    't': iterations,
    'p': parallelism,
  };
}

/// The header of a vault (vault design §4.1): its key, wrapped once by the
/// passphrase and once by the recovery key. It is stored and synced as it
/// is: without one of the two, it opens nothing.
class VaultHeader {
  VaultHeader._({
    required this.vaultId,
    required this.keyId,
    required this.kdf,
    required Uint8List salt,
    required _Wrapped byPassphrase,
    required _Wrapped byRecovery,
  }) : _salt = salt,
       _byPassphrase = byPassphrase,
       _byRecovery = byRecovery;

  static const format = 1;

  final String vaultId;

  /// The name of the vault key ([VaultCrypto.keyId]).
  final Uint8List keyId;
  final VaultKdf kdf;
  final Uint8List _salt;
  final _Wrapped _byPassphrase;
  final _Wrapped _byRecovery;

  /// A new vault, with the key to use now and the recovery key to print.
  static Future<({VaultHeader header, Uint8List key, RecoveryKey recovery})>
  create({
    required String vaultId,
    required String passphrase,
    VaultKdf kdf = const VaultKdf(),
  }) async {
    final key = VaultCrypto.randomBytes(VaultCrypto.keyLength);
    final recovery = RecoveryKey.random();
    final keyId = await VaultCrypto.keyId(key);
    final salt = VaultCrypto.randomBytes(16);
    final header = VaultHeader._(
      vaultId: vaultId,
      keyId: keyId,
      kdf: kdf,
      salt: salt,
      byPassphrase: await _Wrapped.wrap(
        key,
        by: await _passphraseKey(kdf, passphrase, salt),
        aad: _aad(vaultId, keyId, 'passphrase'),
      ),
      byRecovery: await _Wrapped.wrap(
        key,
        by: await _recoveryKey(recovery),
        aad: _aad(vaultId, keyId, 'recovery'),
      ),
    );
    return (header: header, key: key, recovery: recovery);
  }

  /// The vault key, or [VaultError.wrongKey].
  Future<Uint8List> openWithPassphrase(String passphrase) async =>
      _byPassphrase.unwrap(
        by: await _passphraseKey(kdf, passphrase, _salt),
        aad: _aad(vaultId, keyId, 'passphrase'),
      );

  Future<Uint8List> openWithRecoveryKey(RecoveryKey recovery) async =>
      _byRecovery.unwrap(
        by: await _recoveryKey(recovery),
        aad: _aad(vaultId, keyId, 'recovery'),
      );

  /// The same vault, opened by another passphrase: no item is touched. The
  /// recovery key stays the same. Copies made before open with the old one.
  Future<VaultHeader> withPassphrase(
    Uint8List key,
    String passphrase, {
    VaultKdf kdf = const VaultKdf(),
  }) async {
    final salt = VaultCrypto.randomBytes(16);
    return VaultHeader._(
      vaultId: vaultId,
      keyId: keyId,
      kdf: kdf,
      salt: salt,
      byPassphrase: await _Wrapped.wrap(
        key,
        by: await _passphraseKey(kdf, passphrase, salt),
        aad: _aad(vaultId, keyId, 'passphrase'),
      ),
      byRecovery: _byRecovery,
    );
  }

  /// The same vault with a new recovery key, for a sheet lost or seen.
  Future<({VaultHeader header, RecoveryKey recovery})> withNewRecoveryKey(
    Uint8List key,
  ) async {
    final recovery = RecoveryKey.random();
    return (
      header: VaultHeader._(
        vaultId: vaultId,
        keyId: keyId,
        kdf: kdf,
        salt: _salt,
        byPassphrase: _byPassphrase,
        byRecovery: await _Wrapped.wrap(
          key,
          by: await _recoveryKey(recovery),
          aad: _aad(vaultId, keyId, 'recovery'),
        ),
      ),
      recovery: recovery,
    );
  }

  static Future<Uint8List> _passphraseKey(
    VaultKdf kdf,
    String passphrase,
    List<int> salt,
  ) async => VaultCrypto.derive(
    await kdf.derive(passphrase, salt),
    info: 'cephal vault wrap passphrase v1',
  );

  static Future<Uint8List> _recoveryKey(RecoveryKey recovery) =>
      VaultCrypto.derive(recovery.bytes, info: 'cephal vault wrap recovery v1');

  static List<int> _aad(String vaultId, Uint8List keyId, String by) =>
      utf8.encode('cephal vault header v1|$vaultId|${_hex(keyId)}|$by');

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  String encode() => jsonEncode({
    'format': format,
    'vault': vaultId,
    'key': _hex(keyId),
    'kdf': {...kdf.toJson(), 'salt': base64Encode(_salt)},
    'passphrase': _byPassphrase.toJson(),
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
      final k = json['kdf'] as Map<String, Object?>;
      if (k['name'] != 'argon2id') throw const VaultException(VaultError.newer);
      final kdf = VaultKdf(
        memory: k['m'] as int,
        iterations: k['t'] as int,
        parallelism: k['p'] as int,
      );
      final salt = base64Decode(k['salt'] as String);
      final id = json['key'] as String;
      if (json['format'] != format ||
          !kdf.isSound ||
          salt.length < 16 ||
          !RegExp(r'^[0-9a-f]{16}$').hasMatch(id)) {
        throw damaged;
      }
      return VaultHeader._(
        vaultId: json['vault'] as String,
        keyId: Uint8List.fromList([
          for (var i = 0; i < id.length; i += 2)
            int.parse(id.substring(i, i + 2), radix: 16),
        ]),
        kdf: kdf,
        salt: salt,
        byPassphrase: _Wrapped.fromJson(json['passphrase']),
        byRecovery: _Wrapped.fromJson(json['recovery']),
      );
    } on FormatException {
      throw damaged;
    } on TypeError {
      throw damaged;
    }
  }
}

/// The vault key, encrypted by another key.
class _Wrapped {
  const _Wrapped(this.nonce, this.box);

  final Uint8List nonce;
  final Uint8List box;

  static Future<_Wrapped> wrap(
    Uint8List key, {
    required List<int> by,
    required List<int> aad,
  }) async {
    final nonce = VaultCrypto.randomBytes(VaultCrypto.nonceLength);
    return _Wrapped(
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

  static _Wrapped fromJson(Object? json) {
    final map = json as Map<String, Object?>;
    final nonce = base64Decode(map['nonce'] as String);
    final box = base64Decode(map['box'] as String);
    if (nonce.length != VaultCrypto.nonceLength ||
        box.length != VaultCrypto.keyLength + VaultCrypto.tagLength) {
      throw const FormatException();
    }
    return _Wrapped(nonce, box);
  }
}
