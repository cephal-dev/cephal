import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';

/// The encryption of the vault (vault design §4 and §12): against vectors
/// made with other libraries (`tool/vault/vectors.py`), then everything that
/// must be refused.
void main() {
  final vectors =
      jsonDecode(File('test/vault/vectors.json').readAsStringSync())
          as Map<String, Object?>;
  Uint8List b64(Object? s) => base64Decode(s as String);
  final vault = vectors['vault'] as String;
  final vaultKey = b64(vectors['vaultKey']);
  final revisions = (vectors['revisions'] as List).cast<Map<String, Object?>>();

  /// Fast, for the tests that do not look at the passphrase's strength.
  const fast = VaultKdf(memory: 19 * 1024, iterations: 2);

  Matcher fails(VaultError error) =>
      throwsA(isA<VaultException>().having((e) => e.error, 'error', error));

  VaultPlace place(Map<String, Object?> r) => VaultPlace(
    vault: vault,
    item: r['item'] as String,
    id: r['revision'] as String,
  );

  group('Argon2id', () {
    test('the vector of RFC 9106', () async {
      final key = await const DartArgon2id(
        memory: 32,
        iterations: 3,
        parallelism: 4,
        hashLength: 32,
      ).deriveKey(
        secretKey: SecretKey(List.filled(32, 1)),
        nonce: List.filled(16, 2),
        optionalSecret: List.filled(8, 3),
        associatedData: List.filled(12, 4),
      );
      expect(
        (await key.extractBytes())
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join(),
        '0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659',
      );
    });

    test('the same keys as the reference library', () async {
      for (final v in (vectors['argon2id'] as List).cast<Map>()) {
        final kdf = VaultKdf(
          memory: v['m'] as int,
          iterations: v['t'] as int,
          parallelism: v['p'] as int,
        );
        expect(
          await kdf.derive(v['password'] as String, b64(v['salt'])),
          b64(v['key']),
        );
      }
    });
  });

  group('one version of an item', () {
    test('sealed byte for byte as the vectors, and opened', () async {
      for (final r in revisions) {
        final envelope = await VaultCrypto.seal(
          r['text'] as String,
          vaultKey: vaultKey,
          place: place(r),
          salt: b64(r['salt']),
          nonce: b64(r['nonce']),
        );
        expect(base64Encode(envelope), r['envelope']);
        expect(
          await VaultCrypto.open(envelope, vaultKey: vaultKey, place: place(r)),
          r['text'],
        );
      }
    });

    test('never twice the same, and its length says little', () async {
      final at = place(revisions.first);
      final lengths = <int>{};
      final seen = <String>{};
      for (final text in ['a', 'a', 'a' * 100, 'a' * 200]) {
        final e = await VaultCrypto.seal(text, vaultKey: vaultKey, place: at);
        lengths.add(e.length);
        seen.add(base64Encode(e));
      }
      expect(lengths, hasLength(1));
      expect(seen, hasLength(4));
    });

    test('any byte changed, and any cut, is refused', () async {
      final r = revisions[1];
      final envelope = b64(r['envelope']);
      Future<String> open(Uint8List e) =>
          VaultCrypto.open(e, vaultKey: vaultKey, place: place(r));
      for (var i = 0; i < envelope.length; i++) {
        // The name of the key is not part of what is opened.
        if (i >= 1 && i <= VaultCrypto.keyIdLength) continue;
        final changed = Uint8List.fromList(envelope)..[i] ^= 1;
        // Version 0, or a flipped bit elsewhere.
        await expectLater(open(changed), fails(VaultError.damaged));
      }
      for (final length in [0, 1, 40, 68, envelope.length - 1]) {
        await expectLater(
          open(Uint8List.sublistView(envelope, 0, length)),
          fails(VaultError.damaged),
        );
      }
      await expectLater(
        open(Uint8List.fromList(envelope)..[0] = 2),
        fails(VaultError.newer),
      );
    });

    test('moved to another item, version or vault, it does not open', () async {
      final r = revisions[1];
      final at = place(r);
      for (final other in [
        VaultPlace(vault: 'x', item: at.item, id: at.id),
        VaultPlace(vault: at.vault, item: 'item-2', id: at.id),
        VaultPlace(vault: at.vault, item: at.item, id: 'revision-2'),
        // The same letters, cut elsewhere.
        VaultPlace(vault: at.vault, item: '${at.item}r', id: 'evision-1'),
      ]) {
        await expectLater(
          VaultCrypto.open(
            b64(r['envelope']),
            vaultKey: vaultKey,
            place: other,
          ),
          fails(VaultError.damaged),
        );
      }
    });

    test('another key does not open it; its own is named in it', () async {
      final r = revisions[1];
      final envelope = b64(r['envelope']);
      await expectLater(
        VaultCrypto.open(
          envelope,
          vaultKey: VaultCrypto.randomBytes(32),
          place: place(r),
        ),
        fails(VaultError.damaged),
      );
      expect(VaultCrypto.keyIdOf(envelope), await VaultCrypto.keyId(vaultKey));
    });
  });

  group('the header', () {
    final text = vectors['header'] as String;
    final passphrase = vectors['passphrase'] as String;

    test('made elsewhere, it opens with the passphrase and with the recovery '
        'key', () async {
      final header = VaultHeader.decode(text);
      expect(header.vaultId, vault);
      expect(await header.openWithPassphrase(passphrase), vaultKey);
      final recovery = RecoveryKey.parse(vectors['recoveryLetters'] as String);
      expect(recovery.bytes, b64(vectors['recoveryKey']));
      expect(await header.openWithRecoveryKey(recovery), vaultKey);
      expect(jsonDecode(header.encode()), jsonDecode(text));
    });

    test('a passphrase typed on another keyboard is the same', () async {
      // The accents apart from their letters, and more spaces.
      const typed = '  fore\u0302t  lampe E\u0301te\u0301 cuivre\tnoe\u0308l ';
      expect(typed, isNot(passphrase));
      expect(VaultKdf.canonical(typed), passphrase);
      expect(
        await VaultHeader.decode(text).openWithPassphrase(typed),
        vaultKey,
      );
    });

    test('a wrong passphrase or recovery key is told as such', () async {
      final header = VaultHeader.decode(text);
      await expectLater(
        header.openWithPassphrase('foret lampe ete cuivre noel'),
        fails(VaultError.wrongKey),
      );
      await expectLater(
        header.openWithRecoveryKey(RecoveryKey.random()),
        fails(VaultError.wrongKey),
      );
    });

    test('a new passphrase keeps the key and the recovery key', () async {
      final made = await VaultHeader.create(
        vaultId: 'v',
        passphrase: 'first one',
        kdf: fast,
      );
      final changed = VaultHeader.decode(
        (await made.header.withPassphrase(
          made.key,
          'second one',
          kdf: fast,
        )).encode(),
      );
      expect(await changed.openWithPassphrase('second one'), made.key);
      expect(await changed.openWithRecoveryKey(made.recovery), made.key);
      await expectLater(
        changed.openWithPassphrase('first one'),
        fails(VaultError.wrongKey),
      );
      // The one before, in an old backup, still opens with the old one.
      expect(await made.header.openWithPassphrase('first one'), made.key);
    });

    test('a new recovery key closes the old sheet', () async {
      final made = await VaultHeader.create(
        vaultId: 'v',
        passphrase: 'a passphrase',
        kdf: fast,
      );
      final next = await made.header.withNewRecoveryKey(made.key);
      expect(await next.header.openWithRecoveryKey(next.recovery), made.key);
      expect(await next.header.openWithPassphrase('a passphrase'), made.key);
      await expectLater(
        next.header.openWithRecoveryKey(made.recovery),
        fails(VaultError.wrongKey),
      );
    });

    test('nothing of the key, the passphrase or the recovery key is in it', () {
      final hex = vaultKey.map((b) => b.toRadixString(16).padLeft(2, '0'));
      expect(text, isNot(contains(base64Encode(vaultKey))));
      expect(text, isNot(contains(hex.join())));
      expect(text, isNot(contains('forêt')));
      expect(text, isNot(contains(vectors['recoveryKey'] as String)));
    });

    test('what is not a sound header is refused', () {
      Map<String, Object?> json() => jsonDecode(text) as Map<String, Object?>;
      Map<String, Object?> kdf(Map<String, Object?> change) => {
        ...json(),
        'kdf': {...json()['kdf'] as Map<String, Object?>, ...change},
      };
      for (final bad in <Object?>[
        '',
        '[]',
        '{}',
        '{"format":"1"}',
        jsonEncode({...json(), 'format': 0}),
        jsonEncode({...json(), 'vault': 3}),
        jsonEncode({...json(), 'key': '../..'}),
        jsonEncode({...json(), 'recovery': null}),
        jsonEncode({
          ...json(),
          'passphrase': {'nonce': 'AAAA', 'box': 'AAAA'},
        }),
        // Too weak, or all the memory of the phone.
        jsonEncode(kdf({'m': 8})),
        jsonEncode(kdf({'t': 1})),
        jsonEncode(kdf({'m': 1 << 30})),
        jsonEncode(kdf({'t': 1 << 30})),
        jsonEncode(kdf({'p': 0})),
        jsonEncode(kdf({'salt': 'AAAA'})),
      ]) {
        expect(
          () => VaultHeader.decode(bad as String),
          fails(VaultError.damaged),
          reason: '$bad',
        );
      }
      expect(
        () => VaultHeader.decode(jsonEncode({...json(), 'format': 2})),
        fails(VaultError.newer),
      );
      expect(
        () => VaultHeader.decode(jsonEncode(kdf({'name': 'argon3'}))),
        fails(VaultError.newer),
      );
    });

    test('the settings given by default are sound', () {
      expect(const VaultKdf().isSound, isTrue);
      expect(const VaultKdf().memory, 64 * 1024);
    });
  });

  group('the recovery key', () {
    test('is written and read back, also as people copy it', () {
      final random = Random(1);
      for (var i = 0; i < 200; i++) {
        final key = RecoveryKey(
          Uint8List.fromList([
            for (var j = 0; j < 16; j++) random.nextInt(256),
          ]),
        );
        final printed = '$key';
        expect(printed, matches(RegExp(r'^([0-9A-HJKMNP-TV-Z]{4}-?){7}$')));
        expect(RecoveryKey.parse(printed).bytes, key.bytes);
        final copied = printed
            .toLowerCase()
            .replaceAll('-', ' ')
            .replaceAll('0', 'o')
            .replaceAll('1', 'l');
        expect(RecoveryKey.parse(' $copied\n').bytes, key.bytes);
      }
    });

    test('a letter wrong, missing or swapped is told', () {
      final letters = (vectors['recoveryLetters'] as String).replaceAll(
        '-',
        '',
      );
      const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
      var missed = 0;
      for (var i = 0; i < letters.length; i++) {
        for (final other in alphabet.split('')) {
          if (other == letters[i]) continue;
          final typed = letters.replaceRange(i, i + 1, other);
          try {
            RecoveryKey.parse(typed);
            missed++;
          } on VaultException catch (e) {
            expect(e.error, VaultError.badRecoveryKey);
          }
        }
      }
      // One in 1024 by chance, of 868.
      expect(missed, lessThan(5));
      for (final bad in ['', 'U$letters', letters.substring(1), '$letters 0']) {
        expect(() => RecoveryKey.parse(bad), fails(VaultError.badRecoveryKey));
      }
    });
  });

  test('an error says nothing of what it was about', () {
    for (final error in VaultError.values) {
      expect('${VaultException(error)}', 'VaultException: ${error.name}');
    }
  });
}
