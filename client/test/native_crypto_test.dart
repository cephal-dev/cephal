import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/native/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _hex(String text) {
  final digits = text.replaceAll(RegExp(r'\s'), '');
  return Uint8List.fromList([
    for (var i = 0; i < digits.length; i += 2)
      int.parse(digits.substring(i, i + 2), radix: 16),
  ]);
}

/// The encryption in Rust (`rust/`) and in Dart: the published vectors, then
/// the two against each other. The sync's own vectors are in
/// `test/sync/noise_test.dart`, the vault's in `test/vault/`.
void main() {
  tearDown(() => NativeCrypto.useDart = false);

  test('the Rust library is there', () async {
    await NativeCrypto.sha256Of(const Stream.empty());
    await NativeCrypto.seal(
      AeadCipher.aes256Gcm,
      [1],
      key: Uint8List(32),
      nonce: Uint8List(12),
    );
    await NativeCrypto.argon2id(
      [1],
      Uint8List(16),
      memory: 32,
      iterations: 1,
      parallelism: 1,
    );
    expect(NativeCrypto.useDart, isFalse);
  });

  for (final dart in [false, true]) {
    group(dart ? 'in Dart' : 'in Rust', () {
      setUp(() => NativeCrypto.useDart = dart);

      test('ChaCha20-Poly1305 of RFC 8439 §2.8.2', () async {
        final sealed = await NativeCrypto.seal(
          AeadCipher.chacha20Poly1305,
          ascii.encode(
            "Ladies and Gentlemen of the class of '99: If I could offer you "
            'only one tip for the future, sunscreen would be it.',
          ),
          key: [for (var i = 0; i < 32; i++) 0x80 + i],
          nonce: _hex('070000004041424344454647'),
          aad: _hex('50515253c0c1c2c3c4c5c6c7'),
        );
        expect(
          sealed,
          _hex('''
            d31a8d34648e60db7b86afbc53ef7ec2 a4aded51296e08fea9e2b5a736ee62d6
            3dbea45e8ca9671282fafb69da92728b 1a71de0a9e060b2905d6a5b67ecd3b36
            92ddbd7f2d778b8c9803aee328091b58 fab324e4fad675945585808b4831d7bc
            3ff4def08e4b7a9de576d26586cec64b 6116
            1ae10b594f09e26a7e902ecbd0600691'''),
        );
      });

      test('AES-256-GCM, cases 13, 14 and 16 of its designers', () async {
        Future<String> seal(
          String key,
          String nonce,
          String plain, [
          String aad = '',
        ]) async => hexOf(
          await NativeCrypto.seal(
            AeadCipher.aes256Gcm,
            _hex(plain),
            key: _hex(key),
            nonce: _hex(nonce),
            aad: _hex(aad),
          ),
        );
        final zeros = '00' * 32;
        expect(
          await seal(zeros, '00' * 12, ''),
          '530f8afbc74536b9a963b4f1c4cb738b',
        );
        expect(
          await seal(zeros, '00' * 12, '00' * 16),
          'cea7403d4d606b6e074ec5d3baf39d18'
          'd0d1c8a799996bf0265b98b5d48ab919',
        );
        expect(
          await seal(
            'feffe9928665731c6d6a8f9467308308' * 2,
            'cafebabefacedbaddecaf888',
            'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
                '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39',
            'feedfacedeadbeeffeedfacedeadbeefabaddad2',
          ),
          '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
          '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662'
          '76fc6ece0f4e1768cddf8853bb2d551b',
        );
      });

      test('SHA-256, given in parts', () async {
        expect(
          hexOf(await NativeCrypto.sha256Of(const Stream.empty())),
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        );
        expect(
          hexOf(
            await NativeCrypto.sha256Of(
              Stream.fromIterable([ascii.encode('a'), [], ascii.encode('bc')]),
            ),
          ),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
        );
        // One million times the letter a, larger than a slice.
        expect(
          hexOf(
            await NativeCrypto.sha256Of(
              Stream.value(Uint8List(1000000)..fillRange(0, 1000000, 97)),
            ),
          ),
          'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
        );
        final ended = Sha256Hash()..end();
        expect(() => ended.add([1]), throwsStateError);
        expect(ended.end, throwsStateError);
      });

      test('what was changed does not open', () async {
        for (final cipher in AeadCipher.values) {
          final key = Uint8List(32)..[3] = 9;
          final nonce = Uint8List(12)..[0] = 4;
          final sealed = await NativeCrypto.seal(
            cipher,
            [1, 2, 3],
            key: key,
            nonce: nonce,
            aad: [7],
          );
          Future<Uint8List?> open({
            List<int>? data,
            List<int>? withKey,
            List<int>? withNonce,
            List<int> aad = const [7],
          }) => NativeCrypto.open(
            cipher,
            data ?? sealed,
            key: withKey ?? key,
            nonce: withNonce ?? nonce,
            aad: aad,
          );
          expect(await open(), [1, 2, 3]);
          for (var i = 0; i < sealed.length; i++) {
            final changed = Uint8List.fromList(sealed)..[i] ^= 1;
            expect(await open(data: changed), isNull, reason: 'byte $i');
          }
          expect(await open(withKey: Uint8List(32)), isNull);
          expect(await open(withNonce: Uint8List(12)), isNull);
          expect(await open(aad: const []), isNull);
          expect(await open(data: sealed.sublist(0, 10)), isNull);
          expect(await open(data: const []), isNull);
          expect(open(withKey: Uint8List(16)), throwsStateError);
          expect(open(withNonce: Uint8List(8)), throwsStateError);
        }
      });
    });
  }

  test('Rust and Dart give the same bytes, at every length', () async {
    final r = Random(7);
    Uint8List some(int n) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
    for (final length in [
      for (var i = 0; i < 70; i++) i,
      255,
      256,
      1000,
      65519,
    ]) {
      for (final cipher in AeadCipher.values) {
        final (plain, key, nonce) = (some(length), some(32), some(12));
        final aad = some(length % 40);
        final before = Uint8List.fromList(plain);
        final sealed = <Uint8List>[];
        for (final dart in [false, true]) {
          NativeCrypto.useDart = dart;
          sealed.add(
            await NativeCrypto.seal(
              cipher,
              plain,
              key: key,
              nonce: nonce,
              aad: aad,
            ),
          );
        }
        expect(sealed[0], sealed[1], reason: '$cipher $length');
        expect(plain, before);
        for (final dart in [false, true]) {
          NativeCrypto.useDart = dart;
          final opened = await NativeCrypto.open(
            cipher,
            sealed[0],
            key: key,
            nonce: nonce,
            aad: aad,
          );
          expect(opened, plain);
        }
      }
    }
  });

  test('a key from a code is the same in Rust and in Dart', () async {
    for (final (code, memory, iterations, parallelism) in [
      ('', 32, 1, 1),
      ('482913', 256, 3, 1),
      ('été', 512, 2, 2),
    ]) {
      final made = <Uint8List>[];
      for (final dart in [false, true]) {
        NativeCrypto.useDart = dart;
        made.add(
          await NativeCrypto.argon2id(
            utf8.encode(code),
            [for (var i = 0; i < 16; i++) i],
            memory: memory,
            iterations: iterations,
            parallelism: parallelism,
          ),
        );
      }
      expect(made[0], made[1], reason: code);
    }
  });
}
