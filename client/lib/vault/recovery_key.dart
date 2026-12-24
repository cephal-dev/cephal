import 'dart:typed_data';

import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:cryptography/dart.dart';

/// The recovery key of the vault (vault design §5.3): 128 random bits,
/// printed on a sheet of paper as 7 groups of 4 letters and digits.
///
/// The letters are Crockford's: no I, L, O nor U. What someone copies by hand
/// is read all the same: small letters, spaces, `O` for `0`, `I` or `L` for
/// `1`. The last two letters are a check: a mistake is told as one, not as a
/// wrong key.
class RecoveryKey {
  RecoveryKey(this.bytes) : assert(bytes.length == length);

  factory RecoveryKey.random() => RecoveryKey(VaultCrypto.randomBytes(length));

  static const length = 16;
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  final Uint8List bytes;

  /// The 128 bits on 26 letters (two bits left at zero), then the check.
  String get letters {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = buffer << 8 | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        out.write(_alphabet[buffer >> bits & 31]);
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) out.write(_alphabet[buffer << (5 - bits) & 31]);
    final check = _check(bytes);
    return '$out${_alphabet[check >> 5]}${_alphabet[check & 31]}';
  }

  /// `XXXX-XXXX-…`, as printed.
  @override
  String toString() {
    final all = letters;
    return [
      for (var i = 0; i < all.length; i += 4) all.substring(i, i + 4),
    ].join('-');
  }

  /// 10 bits of SHA-256.
  static int _check(Uint8List bytes) {
    final hash = const DartSha256().hashSync(bytes).bytes;
    return (hash[0] << 8 | hash[1]) >> 6;
  }

  /// The key as it can be read in [text], the words of a photo of the sheet:
  /// its 28 letters, which may hold a mistake ([parse] tells). Null when
  /// there is no such thing in it.
  static String? lettersIn(String text) {
    // The key is in capitals, in groups of 4, on two lines; two groups are
    // read as one when the dash between them is missed.
    final words = text.split(RegExp(r'[\s\-–—_.·•]+'));
    var run = '';
    String? found;
    for (final word in [...words, '']) {
      if (RegExp(r'^(?:[0-9A-Z]{4})+$').hasMatch(word)) {
        run += word;
        continue;
      }
      if (run.length >= 28) found ??= run.substring(0, 28);
      run = '';
    }
    if (found == null) return null;
    return [
      for (var i = 0; i < 28; i += 4) found.substring(i, i + 4),
    ].join('-');
  }

  /// Reads what someone typed, or throws [VaultError.badRecoveryKey].
  static RecoveryKey parse(String text) {
    const bad = VaultException(VaultError.badRecoveryKey);
    final values = <int>[];
    for (final char in text.toUpperCase().split('')) {
      if (char.trim().isEmpty || char == '-') continue;
      final read = switch (char) {
        'O' => '0',
        'I' || 'L' => '1',
        _ => char,
      };
      final value = _alphabet.indexOf(read);
      if (value < 0) throw bad;
      values.add(value);
    }
    if (values.length != 28) throw bad;
    final bytes = Uint8List(length);
    var buffer = 0;
    var bits = 0;
    var at = 0;
    for (final value in values.take(26)) {
      buffer = buffer << 5 | value;
      bits += 5;
      if (bits >= 8 && at < length) {
        bits -= 8;
        bytes[at++] = buffer >> bits & 255;
        buffer &= (1 << bits) - 1;
      }
    }
    if (buffer != 0 || _check(bytes) != (values[26] << 5 | values[27])) {
      throw bad;
    }
    return RecoveryKey(bytes);
  }
}
