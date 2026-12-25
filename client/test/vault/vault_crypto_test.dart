import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_grant.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:Cephal/vault/vault_kdf.dart';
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

    test('made elsewhere, it opens with the recovery key', () async {
      final header = VaultHeader.decode(text);
      expect(header.vaultId, vault);
      final recovery = RecoveryKey.parse(vectors['recoveryLetters'] as String);
      expect(recovery.bytes, b64(vectors['recoveryKey']));
      expect(await header.openWithRecoveryKey(recovery), vaultKey);
      expect(await header.isKey(vaultKey), isTrue);
      expect(await header.isKey(VaultCrypto.randomBytes(32)), isFalse);
      expect(jsonDecode(header.encode()), jsonDecode(text));
      await expectLater(
        header.openWithRecoveryKey(RecoveryKey.random()),
        fails(VaultError.wrongKey),
      );
    });

    test('a new recovery key closes the old sheet', () async {
      final made = await VaultHeader.create(vaultId: 'v');
      final next = await made.header.withNewRecoveryKey(made.key);
      final read = VaultHeader.decode(next.header.encode());
      expect(await read.openWithRecoveryKey(next.recovery), made.key);
      await expectLater(
        read.openWithRecoveryKey(made.recovery),
        fails(VaultError.wrongKey),
      );
      // The one before, in an old backup, still opens with the old sheet.
      expect(await made.header.openWithRecoveryKey(made.recovery), made.key);
    });

    test('nothing of the key or of the recovery key is in it', () {
      expect(text, isNot(contains(base64Encode(vaultKey))));
      expect(text, isNot(contains(hexOf(vaultKey))));
      expect(text, isNot(contains(vectors['recoveryKey'] as String)));
    });

    test('what is not a sound header is refused', () {
      Map<String, Object?> json() => jsonDecode(text) as Map<String, Object?>;
      for (final bad in [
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
          'recovery': {'nonce': 'AAAA', 'box': 'AAAA'},
        }),
      ]) {
        expect(
          () => VaultHeader.decode(bad),
          fails(VaultError.damaged),
          reason: bad,
        );
      }
      expect(
        () => VaultHeader.decode(jsonEncode({...json(), 'format': 2})),
        fails(VaultError.newer),
      );
    });
  });

  group('the key given to another device', () {
    final header = VaultHeader.decode(vectors['header'] as String);
    Map<String, Object?> grant() => {
      ...vectors['grant'] as Map<String, Object?>,
    };
    Future<DeviceIdentity> theDevice() async {
      final store = MemoryKeyStore();
      await store.write(
        'cephal_sync_private_key',
        vectors['devicePrivateKey'] as String,
      );
      return DeviceIdentity.load(store);
    }

    test('made elsewhere, it opens on that device', () async {
      final device = await theDevice();
      expect(grant()['to'], device.id);
      final read = VaultGrant.fromJson(grant());
      expect(await read.open(header: header, device: device), vaultKey);
      expect(read.toJson(), grant());
    });

    test('made here, only the device it is for opens it', () async {
      final device = await DeviceIdentity.load(MemoryKeyStore());
      final other = await DeviceIdentity.load(MemoryKeyStore());
      final made = VaultGrant.fromJson(
        jsonDecode(
              jsonEncode(
                (await VaultGrant.make(
                  header: header,
                  key: vaultKey,
                  devicePublicKey: device.publicKey,
                )).toJson(),
              ),
            )
            as Map<String, Object?>,
      );
      expect(await made.open(header: header, device: device), vaultKey);
      await expectLater(
        made.open(header: header, device: other),
        fails(VaultError.wrongKey),
      );
      // Even when it says it is for that one.
      await expectLater(
        VaultGrant.fromJson({
          ...made.toJson(),
          'to': other.id,
        }).open(header: header, device: other),
        fails(VaultError.wrongKey),
      );
    });

    test('changed, for another vault, or with another key: refused', () async {
      final device = await theDevice();
      for (final MapEntry(:key, :value)
          in {
            'ephemeral': base64Encode(List.filled(32, 0)),
            'nonce': base64Encode(List.filled(12, 0)),
            'box': base64Encode(List.filled(48, 0)),
            'key': '0000000000000000',
            'vault': 'x',
          }.entries) {
        await expectLater(
          VaultGrant.fromJson({
            ...grant(),
            key: value,
          }).open(header: header, device: device),
          fails(VaultError.wrongKey),
          reason: key,
        );
      }
      // A key that is not the vault's, sealed as it should be.
      final false_ = await VaultGrant.make(
        header: header,
        key: VaultCrypto.randomBytes(32),
        devicePublicKey: device.publicKey,
      );
      await expectLater(
        false_.open(header: header, device: device),
        fails(VaultError.wrongKey),
      );
      for (final bad in [
        <String, Object?>{},
        {...grant(), 'ephemeral': 'AAAA'},
        {...grant(), 'to': 3},
      ]) {
        expect(() => VaultGrant.fromJson(bad), fails(VaultError.damaged));
      }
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
