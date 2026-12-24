import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:Cephal/vault/vault_crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// How slowly the code of a device becomes a key (Argon2id, RFC 9106): what
/// makes guessing it expensive for who got into the keyring of the system.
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

  /// The least OWASP asks for: settings with less were not made by us.
  static const _minMemory = 19 * 1024;
  static const _minIterations = 2;

  /// Settings that ask for all the memory of the device are refused.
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
  Future<Uint8List> derive(String code, List<int> salt) {
    final secret = utf8.encode(canonical(code));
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

  /// The code as every keyboard writes it: spaces at the ends left out,
  /// several as one, and a letter with its accent as one character, which
  /// some keyboards send as two.
  static String canonical(String code) {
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
    final text = code.trim().replaceAll(RegExp(r'\s+'), ' ');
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

  /// Reads [toJson]; a [FormatException] or a [TypeError] when it is not.
  static VaultKdf fromJson(Map<String, Object?> json) {
    final kdf = VaultKdf(
      memory: json['m'] as int,
      iterations: json['t'] as int,
      parallelism: json['p'] as int,
    );
    if (json['name'] != 'argon2id' || !kdf.isSound) {
      throw const FormatException('not sound');
    }
    return kdf;
  }
}
