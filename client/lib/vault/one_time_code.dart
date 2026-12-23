import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The one-time codes of a login (RFC 6238): the six digits a site asks for
/// after the password, that change every 30 seconds.
class OneTimeCode {
  const OneTimeCode._({
    required this.secret,
    required this.digits,
    required this.period,
    required Hash hash,
  }) : _hash = hash;

  final Uint8List secret;
  final int digits;

  /// In seconds.
  final int period;
  final Hash _hash;

  /// Reads what a site gives: the letters under the QR code, or the whole
  /// `otpauth://` address in it. Null when it is neither.
  static OneTimeCode? parse(String text) {
    final trimmed = text.trim();
    if (!trimmed.toLowerCase().startsWith('otpauth://')) {
      final secret = _base32(trimmed);
      return secret == null
          ? null
          : OneTimeCode._(secret: secret, digits: 6, period: 30, hash: sha1);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.toLowerCase() != 'totp') return null;
    final query = {
      for (final MapEntry(:key, :value) in uri.queryParameters.entries)
        key.toLowerCase(): value,
    };
    final secret = _base32(query['secret'] ?? '');
    final digits = int.tryParse(query['digits'] ?? '6');
    final period = int.tryParse(query['period'] ?? '30');
    final hash = switch ((query['algorithm'] ?? 'SHA1').toUpperCase()) {
      'SHA1' => sha1,
      'SHA256' => sha256,
      'SHA512' => sha512,
      _ => null,
    };
    if (secret == null ||
        hash == null ||
        digits == null ||
        digits < 6 ||
        digits > 8 ||
        period == null ||
        period < 5 ||
        period > 300) {
      return null;
    }
    return OneTimeCode._(
      secret: secret,
      digits: digits,
      period: period,
      hash: hash,
    );
  }

  static Uint8List? _base32(String text) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final letters = text.toUpperCase().replaceAll(RegExp(r'[\s=-]'), '');
    if (letters.length < 8) return null;
    final out = BytesBuilder();
    var buffer = 0;
    var bits = 0;
    for (final letter in letters.split('')) {
      final value = alphabet.indexOf(letter);
      if (value < 0) return null;
      buffer = (buffer << 5 | value) & 0xfff;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.addByte(buffer >> bits & 0xff);
      }
    }
    return out.takeBytes();
  }

  /// The code at [time].
  String at(DateTime time) {
    final counter = time.millisecondsSinceEpoch ~/ 1000 ~/ period;
    final message =
        ByteData(8)
          ..setUint32(0, counter ~/ 0x100000000)
          ..setUint32(4, counter & 0xffffffff);
    final mac = Hmac(_hash, secret).convert(message.buffer.asUint8List()).bytes;
    final offset = mac.last & 0xf;
    final number =
        (mac[offset] & 0x7f) << 24 |
        mac[offset + 1] << 16 |
        mac[offset + 2] << 8 |
        mac[offset + 3];
    var modulo = 1;
    for (var i = 0; i < digits; i++) {
      modulo *= 10;
    }
    return (number % modulo).toString().padLeft(digits, '0');
  }

  /// How many seconds the code of [time] has left.
  int secondsLeft(DateTime time) =>
      period - time.millisecondsSinceEpoch ~/ 1000 % period;

  @override
  String toString() => 'OneTimeCode';
}
