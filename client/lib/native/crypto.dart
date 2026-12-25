import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as dart_crypto;
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:ffi/ffi.dart';

/// The encryption of the sync (sync design §7.2) and of the vault (vault
/// design §4), by the RustCrypto libraries (`rust/`, built by
/// `hook/build.dart`): about a hundred times faster than the same in Dart,
/// which runs where the library is missing and gives the same bytes.
class NativeCrypto {
  NativeCrypto._();

  static const keyLength = 32;
  static const nonceLength = 12;
  static const tagLength = 16;

  /// In Dart: set by tests, and here when the library is missing.
  static bool useDart = false;

  /// Runs [call], which goes to the library; null when it is not there.
  static T? _native<T extends Object>(T Function() call) {
    if (useDart) return null;
    try {
      return call();
    } on ArgumentError catch (e) {
      // No such library or function: only looked for once.
      developer.log('The encryption runs in Dart: $e', name: 'native');
      useDart = true;
      return null;
    }
  }

  static void _check(List<int> key, List<int> nonce) {
    // The library trusts these.
    if (key.length != keyLength || nonce.length != nonceLength) {
      throw StateError('a key or a nonce of the wrong length');
    }
  }

  static Uint8List _bytes(List<int> list) =>
      list is Uint8List ? list : Uint8List.fromList(list);

  static final _dart = {
    AeadCipher.chacha20Poly1305: Chacha20.poly1305Aead(),
    AeadCipher.aes256Gcm: AesGcm.with256bits(),
  };

  /// [plain] encrypted with [key], then its tag of 16 bytes. The same [key]
  /// must never encrypt twice with the same [nonce]. [aad] is not encrypted,
  /// and must be the same to [open] it.
  static Future<Uint8List> seal(
    AeadCipher cipher,
    List<int> plain, {
    required List<int> key,
    required List<int> nonce,
    List<int> aad = const [],
  }) async {
    _check(key, nonce);
    final out = Uint8List(plain.length + tagLength)
      ..setRange(0, plain.length, plain);
    final (k, n, a) = (_bytes(key), _bytes(nonce), _bytes(aad));
    final done = _native(
      () => _seal(
        cipher.index,
        k.address,
        n.address,
        a.address,
        a.length,
        out.address,
        plain.length,
        Uint8List.sublistView(out, plain.length).address,
      ),
    );
    if (done == 0) return out;
    if (done != null) throw StateError('nothing was encrypted ($done)');
    final box = await _dart[cipher]!.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: aad,
    );
    return out
      ..setAll(0, box.cipherText)
      ..setAll(plain.length, box.mac.bytes);
  }

  /// What [seal] encrypted; null when it was changed, or made with another
  /// [key], [nonce] or [aad].
  static Future<Uint8List?> open(
    AeadCipher cipher,
    List<int> sealed, {
    required List<int> key,
    required List<int> nonce,
    List<int> aad = const [],
  }) async {
    _check(key, nonce);
    final length = sealed.length - tagLength;
    if (length < 0) return null;
    final (k, n, a) = (_bytes(key), _bytes(nonce), _bytes(aad));
    final out = Uint8List(length)..setRange(0, length, sealed);
    final tag = Uint8List(tagLength)..setRange(0, tagLength, sealed, length);
    final done = _native(
      () => _open(
        cipher.index,
        k.address,
        n.address,
        a.address,
        a.length,
        out.address,
        length,
        tag.address,
      ),
    );
    if (done == 0) return out;
    if (done == 1) return null;
    if (done != null) throw StateError('nothing was decrypted ($done)');
    try {
      final plain = await _dart[cipher]!.decrypt(
        SecretBox(out, nonce: nonce, mac: Mac(tag)),
        secretKey: SecretKey(key),
        aad: aad,
      );
      return _bytes(plain);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  /// Argon2id (RFC 9106) of [password], in [memory] KiB. A long call: from an
  /// isolate of its own.
  static Future<Uint8List> argon2id(
    List<int> password,
    List<int> salt, {
    required int memory,
    required int iterations,
    required int parallelism,
    int length = keyLength,
  }) async {
    // Not a leaf call, for which the whole app would wait: it needs memory
    // that Dart does not move.
    final made = _native(
      () => using((arena) {
        Pointer<Uint8> copy(List<int> bytes) {
          final at = arena<Uint8>(math.max(1, bytes.length));
          at.asTypedList(math.max(1, bytes.length)).setAll(0, bytes);
          return at;
        }

        final out = arena<Uint8>(length);
        final done = _argon2id(
          copy(password),
          password.length,
          copy(salt),
          salt.length,
          memory,
          iterations,
          parallelism,
          out,
          length,
        );
        if (done != 0) throw StateError('no key was made ($done)');
        final key = Uint8List.fromList(out.asTypedList(length));
        out.asTypedList(length).fillRange(0, length, 0);
        return key;
      }, calloc),
    );
    if (made != null) return made;
    final key = await DartArgon2id(
      memory: memory,
      iterations: iterations,
      parallelism: parallelism,
      hashLength: length,
      maxIsolates: 0,
    ).deriveKey(secretKey: SecretKey(password), nonce: salt);
    return Uint8List.fromList(await key.extractBytes());
  }

  /// The SHA-256 of all [parts], such as a file being read.
  static Future<Uint8List> sha256Of(Stream<List<int>> parts) async {
    final hash = Sha256Hash();
    await parts.forEach(hash.add);
    return hash.end();
  }
}

/// [bytes] in small hexadecimal letters.
String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

enum AeadCipher { chacha20Poly1305, aes256Gcm }

/// A SHA-256 given what it hashes bit by bit.
class Sha256Hash implements Finalizable {
  Sha256Hash() {
    final state = NativeCrypto._native(_shaStart);
    if (state == null) return;
    _state = state;
    _finalizer.attach(this, state, detach: this, externalSize: 256);
  }

  static final _finalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(_shaDrop),
  );

  /// Null in Dart, and once ended.
  Pointer<Void>? _state;
  final _result = _Last();
  late final _dart = dart_crypto.sha256.startChunkedConversion(_result);
  var _ended = false;

  void add(List<int> part) {
    if (_ended) throw StateError('the hash is ended');
    final state = _state;
    if (state == null) return _dart.add(part);
    final bytes = NativeCrypto._bytes(part);
    // A slice at a time: the garbage collector waits for the end of the call.
    for (var at = 0; at < bytes.length; at += _slice) {
      final slice = Uint8List.sublistView(
        bytes,
        at,
        math.min(at + _slice, bytes.length),
      );
      _shaAdd(state, slice.address, slice.length);
    }
  }

  static const _slice = 64 * 1024;

  /// The hash; nothing can be added after.
  Uint8List end() {
    if (_ended) throw StateError('the hash is ended');
    _ended = true;
    final state = _state;
    if (state == null) {
      _dart.close();
      return Uint8List.fromList(_result.value.bytes);
    }
    _finalizer.detach(this);
    _state = null;
    final out = Uint8List(32);
    _shaEnd(state, out.address);
    return out;
  }
}

class _Last implements Sink<dart_crypto.Digest> {
  late dart_crypto.Digest value;

  @override
  void add(dart_crypto.Digest data) => value = data;

  @override
  void close() {}
}

typedef _Bytes = Pointer<Uint8>;

@Native<
  Int32 Function(Int32, _Bytes, _Bytes, _Bytes, Size, _Bytes, Size, _Bytes)
>(symbol: 'cephal_seal', isLeaf: true)
external int _seal(
  int aes,
  _Bytes key,
  _Bytes nonce,
  _Bytes aad,
  int aadLength,
  _Bytes data,
  int length,
  _Bytes tag,
);

@Native<
  Int32 Function(Int32, _Bytes, _Bytes, _Bytes, Size, _Bytes, Size, _Bytes)
>(symbol: 'cephal_open', isLeaf: true)
external int _open(
  int aes,
  _Bytes key,
  _Bytes nonce,
  _Bytes aad,
  int aadLength,
  _Bytes data,
  int length,
  _Bytes tag,
);

@Native<
  Int32 Function(
    _Bytes,
    Size,
    _Bytes,
    Size,
    Uint32,
    Uint32,
    Uint32,
    _Bytes,
    Size,
  )
>(symbol: 'cephal_argon2id')
external int _argon2id(
  _Bytes password,
  int passwordLength,
  _Bytes salt,
  int saltLength,
  int memory,
  int iterations,
  int parallelism,
  _Bytes out,
  int outLength,
);

@Native<Pointer<Void> Function()>(symbol: 'cephal_sha256_start')
external Pointer<Void> _shaStart();

@Native<Void Function(Pointer<Void>, _Bytes, Size)>(
  symbol: 'cephal_sha256_add',
  isLeaf: true,
)
external void _shaAdd(Pointer<Void> state, _Bytes data, int length);

@Native<Void Function(Pointer<Void>, _Bytes)>(
  symbol: 'cephal_sha256_end',
  isLeaf: true,
)
external void _shaEnd(Pointer<Void> state, _Bytes out);

@Native<Void Function(Pointer<Void>)>(symbol: 'cephal_sha256_drop')
external void _shaDrop(Pointer<Void> state);
