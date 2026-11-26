import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// The Noise protocol framework (revision 34), the two patterns sync uses
/// (sync design §7.2): `XX` to pair two devices that do not know each
/// other, and `KK` for the sessions of paired devices, both with X25519,
/// ChaCha20-Poly1305 and SHA-256. Checked against the cacophony test
/// vectors (`test/sync/noise_test.dart`).
enum NoisePattern {
  xx('Noise_XX_25519_ChaChaPoly_SHA256'),
  kk('Noise_KK_25519_ChaChaPoly_SHA256');

  const NoisePattern(this.protocolName);

  final String protocolName;
}

/// A handshake failed: a message that does not decrypt, a key missing, or
/// a message out of turn.
class NoiseException implements Exception {
  const NoiseException(this.message);

  final String message;

  @override
  String toString() => 'NoiseException: $message';
}

final _x25519 = X25519();
final _aead = Chacha20.poly1305Aead();
final _hmac = Hmac.sha256();
final _sha256 = Sha256();

/// The largest Noise message, ciphertext and tag included.
const noiseMaxMessage = 65535;

/// The authentication tag of every encrypted message.
const noiseTagLength = 16;

Future<Uint8List> _hash(List<int> data) async =>
    Uint8List.fromList((await _sha256.hash(data)).bytes);

Future<Uint8List> _hmacOf(List<int> key, List<int> data) async =>
    Uint8List.fromList(
      (await _hmac.calculateMac(data, secretKey: SecretKey(key))).bytes,
    );

/// HKDF as Noise defines it: two outputs of 32 bytes.
Future<(Uint8List, Uint8List)> _hkdf(List<int> ck, List<int> ikm) async {
  final temp = await _hmacOf(ck, ikm);
  final one = await _hmacOf(temp, [1]);
  final two = await _hmacOf(temp, [...one, 2]);
  return (one, two);
}

/// A key pair from its 32-byte private key.
Future<SimpleKeyPair> noiseKeyPair(List<int> privateKey) =>
    _x25519.newKeyPairFromSeed(privateKey);

/// A new random key pair.
Future<SimpleKeyPair> newNoiseKeyPair() => _x25519.newKeyPair();

Future<Uint8List> publicKeyOf(SimpleKeyPair pair) async =>
    Uint8List.fromList((await pair.extractPublicKey()).bytes);

/// One direction of an encrypted channel: a key and a counter.
class NoiseCipher {
  NoiseCipher([this._key]);

  List<int>? _key;
  int _nonce = 0;

  bool get hasKey => _key != null;

  /// The nonce as ChaCha20-Poly1305 takes it: 4 zero bytes, then the
  /// counter in little-endian.
  List<int> _nonceBytes() {
    final bytes = ByteData(12)..setUint64(4, _nonce, Endian.little);
    return bytes.buffer.asUint8List();
  }

  Future<Uint8List> encrypt(
    List<int> plaintext, {
    List<int> ad = const [],
  }) async {
    final key = _key;
    if (key == null) return Uint8List.fromList(plaintext);
    final box = await _aead.encrypt(
      plaintext,
      secretKey: SecretKey(key),
      nonce: _nonceBytes(),
      aad: ad,
    );
    _nonce++;
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  Future<Uint8List> decrypt(
    List<int> ciphertext, {
    List<int> ad = const [],
  }) async {
    final key = _key;
    if (key == null) return Uint8List.fromList(ciphertext);
    if (ciphertext.length < noiseTagLength) {
      throw const NoiseException('message too short');
    }
    final split = ciphertext.length - noiseTagLength;
    try {
      final clear = await _aead.decrypt(
        SecretBox(
          ciphertext.sublist(0, split),
          nonce: _nonceBytes(),
          mac: Mac(ciphertext.sublist(split)),
        ),
        secretKey: SecretKey(key),
        aad: ad,
      );
      _nonce++;
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const NoiseException('message does not authenticate');
    }
  }
}

class _SymmetricState {
  _SymmetricState(this.h) : ck = Uint8List.fromList(h);

  Uint8List h;
  Uint8List ck;
  final cipher = NoiseCipher();

  static Future<_SymmetricState> forProtocol(String name) async {
    final bytes = Uint8List.fromList(name.codeUnits);
    if (bytes.length <= 32) {
      return _SymmetricState(Uint8List(32)..setAll(0, bytes));
    }
    return _SymmetricState(await _hash(bytes));
  }

  Future<void> mixHash(List<int> data) async =>
      h = await _hash([...h, ...data]);

  Future<void> mixKey(List<int> ikm) async {
    final (ck, key) = await _hkdf(this.ck, ikm);
    this.ck = ck;
    cipher._key = key;
    cipher._nonce = 0;
  }

  Future<Uint8List> encryptAndHash(List<int> plaintext) async {
    final out = await cipher.encrypt(plaintext, ad: h);
    await mixHash(out);
    return out;
  }

  Future<Uint8List> decryptAndHash(List<int> ciphertext) async {
    final out = await cipher.decrypt(ciphertext, ad: h);
    await mixHash(ciphertext);
    return out;
  }

  Future<(NoiseCipher, NoiseCipher)> split() async {
    final (one, two) = await _hkdf(ck, const []);
    return (NoiseCipher(one), NoiseCipher(two));
  }
}

enum _Token { e, s, ee, es, se, ss }

const _patterns = {
  NoisePattern.xx: [
    [_Token.e],
    [_Token.e, _Token.ee, _Token.s, _Token.es],
    [_Token.s, _Token.se],
  ],
  NoisePattern.kk: [
    [_Token.e, _Token.es, _Token.ss],
    [_Token.e, _Token.ee, _Token.se],
  ],
};

/// The two ciphers of a finished handshake and its hash.
class NoiseResult {
  const NoiseResult({
    required this.send,
    required this.receive,
    required this.handshakeHash,
    required this.remoteStatic,
  });

  final NoiseCipher send;
  final NoiseCipher receive;

  /// Equal on both sides: the pairing code is derived from it (§7.2).
  final Uint8List handshakeHash;

  /// The other side's long-term public key.
  final Uint8List remoteStatic;
}

/// One side of a handshake. Call [writeMessage] and [readMessage] in turn,
/// the initiator writing first, until [isFinished]; then [result].
class NoiseHandshake {
  NoiseHandshake._(
    this.pattern,
    this.initiator,
    this._s,
    this._ephemeral,
    this._symmetric,
  );

  final NoisePattern pattern;
  final bool initiator;
  final SimpleKeyPair _s;
  final SimpleKeyPair? _ephemeral;
  final _SymmetricState _symmetric;

  SimpleKeyPair? _e;
  Uint8List? _re;
  Uint8List? _rs;
  int _turn = 0;
  NoiseResult? _result;

  /// [remoteStatic] is required by `KK`, which knows the other side's key
  /// beforehand. [ephemeral] is for test vectors only.
  static Future<NoiseHandshake> start({
    required NoisePattern pattern,
    required bool initiator,
    required SimpleKeyPair staticKey,
    List<int>? remoteStatic,
    List<int> prologue = const [],
    SimpleKeyPair? ephemeral,
  }) async {
    final symmetric = await _SymmetricState.forProtocol(pattern.protocolName);
    await symmetric.mixHash(prologue);
    final handshake = NoiseHandshake._(
      pattern,
      initiator,
      staticKey,
      ephemeral,
      symmetric,
    );
    if (pattern == NoisePattern.kk) {
      if (remoteStatic == null) {
        throw const NoiseException('KK needs the remote static key');
      }
      handshake._rs = Uint8List.fromList(remoteStatic);
      final mine = await publicKeyOf(staticKey);
      // Pre-messages: the initiator's key, then the responder's.
      await symmetric.mixHash(initiator ? mine : remoteStatic);
      await symmetric.mixHash(initiator ? remoteStatic : mine);
    }
    return handshake;
  }

  List<List<_Token>> get _messages => _patterns[pattern]!;

  bool get isFinished => _turn >= _messages.length;

  /// Whether this side writes the next message.
  bool get myTurn => !isFinished && (_turn.isEven == initiator);

  NoiseResult get result =>
      _result ?? (throw const NoiseException('handshake not finished'));

  Future<Uint8List> _dh(SimpleKeyPair mine, List<int> theirs) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
    );
    return Uint8List.fromList(await shared.extractBytes());
  }

  Future<void> _mixDh(_Token token) async {
    // ee, es, se, ss: the first letter is the initiator's key.
    final (Uint8List theirs, SimpleKeyPair? pair) = switch ((
      token,
      initiator,
    )) {
      (_Token.ee, _) => (_re!, _e),
      (_Token.ss, _) => (_rs!, _s),
      (_Token.es, true) => (_rs!, _e),
      (_Token.es, false) => (_re!, _s),
      (_Token.se, true) => (_re!, _s),
      (_Token.se, false) => (_rs!, _e),
      _ => throw StateError('not a DH token'),
    };
    await _symmetric.mixKey(await _dh(pair!, theirs));
  }

  Future<Uint8List> writeMessage([List<int> payload = const []]) async {
    if (!myTurn) throw const NoiseException('not this side\'s turn');
    final out = BytesBuilder(copy: false);
    for (final token in _messages[_turn]) {
      switch (token) {
        case _Token.e:
          final e = _ephemeral ?? await newNoiseKeyPair();
          _e = e;
          final pub = await publicKeyOf(e);
          out.add(pub);
          await _symmetric.mixHash(pub);
        case _Token.s:
          out.add(await _symmetric.encryptAndHash(await publicKeyOf(_s)));
        default:
          await _mixDh(token);
      }
    }
    out.add(await _symmetric.encryptAndHash(payload));
    _turn++;
    await _finishIfDone();
    final message = out.takeBytes();
    if (message.length > noiseMaxMessage) {
      throw const NoiseException('message too long');
    }
    return message;
  }

  Future<Uint8List> readMessage(List<int> message) async {
    if (isFinished || myTurn) {
      throw const NoiseException('message out of turn');
    }
    var at = 0;
    Uint8List take(int n) {
      if (at + n > message.length) {
        throw const NoiseException('message too short');
      }
      final out = Uint8List.fromList(message.sublist(at, at + n));
      at += n;
      return out;
    }

    for (final token in _messages[_turn]) {
      switch (token) {
        case _Token.e:
          final re = take(32);
          _re = re;
          await _symmetric.mixHash(re);
        case _Token.s:
          final length = _symmetric.cipher.hasKey ? 32 + noiseTagLength : 32;
          _rs = await _symmetric.decryptAndHash(take(length));
        default:
          await _mixDh(token);
      }
    }
    final payload = await _symmetric.decryptAndHash(message.sublist(at));
    _turn++;
    await _finishIfDone();
    return payload;
  }

  Future<void> _finishIfDone() async {
    if (!isFinished) return;
    final (one, two) = await _symmetric.split();
    _result = NoiseResult(
      send: initiator ? one : two,
      receive: initiator ? two : one,
      handshakeHash: Uint8List.fromList(_symmetric.h),
      remoteStatic: _rs!,
    );
  }
}
