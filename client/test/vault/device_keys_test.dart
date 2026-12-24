import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_secret_store.dart';

/// Where a device keeps the key of the vault (vault design §5).
void main() {
  late MemorySecretStore store;
  late DateTime now;
  late DeviceKeys keys;
  final key = VaultCrypto.randomBytes(32);

  Matcher fails(VaultError error) =>
      throwsA(isA<VaultException>().having((e) => e.error, 'error', error));

  setUp(() {
    store = MemorySecretStore();
    now = DateTime(2027);
    keys = DeviceKeys(
      store: store,
      clock: () => now,
      kdf: const VaultKdf(memory: 19 * 1024, iterations: 2),
    );
  });

  test('behind a code: the key is not in the keyring as it is', () async {
    expect(await keys.wayOf('v'), isNull);
    await keys.keepWithCode('v', key, '482 913');
    expect(await keys.wayOf('v'), UnlockWay.code);
    expect(await keys.openWithCode('v', '482 913'), key);
    final kept = store.values.values.join();
    expect(kept, isNot(contains(base64Encode(key))));
    expect(kept, isNot(contains('482')));
    // Another vault, restored from a backup, is another matter.
    expect(await keys.wayOf('w'), isNull);
    await expectLater(
      keys.openWithCode('w', '482 913'),
      fails(VaultError.keyLost),
    );
  });

  test('a code typed on another keyboard is the same', () async {
    await keys.keepWithCode('v', key, 'été bleu');
    const typed = ' e\u0301te\u0301  bleu ';
    expect(VaultKdf.canonical(typed), 'été bleu');
    expect(await keys.openWithCode('v', typed), key);
  });

  test('too short a code is refused', () async {
    expect(DeviceKeys.isValidCode('12345'), isFalse);
    expect(DeviceKeys.isValidCode('1234 '), isFalse);
    expect(DeviceKeys.isValidCode('123456'), isTrue);
    await expectLater(
      keys.keepWithCode('v', key, '12345'),
      throwsArgumentError,
    );
  });

  test(
    'wrong codes: five, then a wait that grows and outlives the app',
    () async {
      await keys.keepWithCode('v', key, '482913');
      Future<void> wrong() => expectLater(
        keys.openWithCode('v', '000000'),
        fails(VaultError.wrongKey),
      );
      for (var i = 0; i < 4; i++) {
        await wrong();
        expect(await keys.waitUntil('v'), isNull);
      }
      await wrong();
      expect(await keys.waitUntil('v'), now.add(const Duration(seconds: 30)));
      // Not even the right one, meanwhile; nor after a restart.
      final again = DeviceKeys(store: store, clock: () => now, kdf: keys.kdf);
      await expectLater(
        again.openWithCode('v', '482913'),
        fails(VaultError.wait),
      );
      now = now.add(const Duration(seconds: 31));
      await wrong();
      expect(await keys.waitUntil('v'), now.add(const Duration(minutes: 1)));
      now = now.add(const Duration(minutes: 2));
      expect(await keys.openWithCode('v', '482913'), key);
      // Opened: the count starts again.
      for (var i = 0; i < 4; i++) {
        await wrong();
      }
      expect(await keys.waitUntil('v'), isNull);
    },
  );

  test('behind the phone: given only once its user is recognised', () async {
    expect(await keys.canUseDevice, isFalse);
    store.guards = true;
    expect(await keys.canUseDevice, isTrue);
    await keys.keepWithDevice('v', key);
    expect(await keys.wayOf('v'), UnlockWay.device);
    expect(store.values.values.join(), isNot(contains(base64Encode(key))));
    expect(await keys.openWithDevice('v'), key);
    store.recognised = false;
    expect(await keys.openWithDevice('v'), isNull);
    // The code of the phone was removed: the system erased the key.
    store
      ..recognised = true
      ..guarded.clear();
    await expectLater(keys.openWithDevice('v'), fails(VaultError.keyLost));
  });

  test('not recognised while the key is being kept: nothing is kept', () async {
    store
      ..guards = true
      ..recognised = false;
    await expectLater(keys.keepWithDevice('v', key), throwsA(anything));
    expect(await keys.wayOf('v'), isNull);
  });

  test('from the phone to a code, and forgotten: nothing stays', () async {
    store.guards = true;
    await keys.keepWithDevice('v', key);
    await keys.keepWithCode('v', key, '482913');
    expect(store.guarded, isEmpty);
    expect(await keys.openWithCode('v', '482913'), key);
    await keys.forget('v');
    expect(store.values, isEmpty);
    expect(await keys.wayOf('v'), isNull);
  });

  test('without a keyring, it says so and puts the key nowhere', () async {
    store.broken = true;
    await expectLater(keys.wayOf('v'), fails(VaultError.noKeyring));
    await expectLater(
      keys.keepWithCode('v', Uint8List.fromList(key), '482913'),
      fails(VaultError.noKeyring),
    );
  });

  test(
    'what the keyring holds is checked: weak settings are refused',
    () async {
      await keys.keepWithCode('v', key, '482913');
      final way = jsonDecode(store.values['way:v']!) as Map<String, Object?>;
      for (final kdf in [
        {'name': 'argon2id', 'm': 8, 't': 1, 'p': 1},
        {'name': 'argon2id', 'm': 1 << 30, 't': 3, 'p': 1},
        {'name': 'other', 'm': 65536, 't': 3, 'p': 1},
        {'name': 'argon2id'},
      ]) {
        store.values['way:v'] = jsonEncode({...way, 'kdf': kdf});
        await expectLater(
          keys.openWithCode('v', '482913'),
          fails(VaultError.keyLost),
          reason: '$kdf',
        );
      }
    },
  );
}
