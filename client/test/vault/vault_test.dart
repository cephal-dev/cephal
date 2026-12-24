import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/export/cephal_tree.dart';
import 'package:Cephal/services/export/item_export.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_kdf.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_harness.dart';
import 'memory_secret_store.dart';

/// The vault in the database and over the sync (vault design §3 and §6).
late Directory tmp;

const _fast = VaultKdf(memory: 19 * 1024, iterations: 2);
const _code = '482913';
const _keep = KeepWithCode(_code);

class _Device {
  _Device(this.replica, this.identity, {MemorySecretStore? store})
    : store = store ?? MemorySecretStore() {
    keys = DeviceKeys(store: this.store, clock: () => now, kdf: _fast);
    vault = Vault(
      database: () async => replica.db,
      deviceName: () => replica.name,
      identity: () async => identity,
      keys: keys,
      clock: () => now,
    );
  }

  final Replica replica;
  final DeviceIdentity identity;
  final MemorySecretStore store;
  late final DeviceKeys keys;
  late final Vault vault;
  DateTime now = DateTime(2027);

  static Future<_Device> open(String name) async => _Device(
    await Replica.open(tmp, name),
    await DeviceIdentity.load(MemoryKeyStore()),
  );

  /// Pairs this device with [other], as the six digits do.
  Future<void> pair(_Device other) async {
    for (final (d, o) in [(this, other), (other, this)]) {
      await d.replica.recorder.enable();
      await SyncPeers(
        d.replica.db,
      ).add(o.identity.id, o.replica.name, o.identity.publicKey);
    }
  }

  /// Lets [other] in: it asks, this one gives, it accepts.
  Future<void> letIn(_Device other) async {
    await other.take(this);
    await other.vault.ask();
    await take(other);
    await vault.grant(other.identity.id);
    await other.take(this);
    await other.vault.accept(const KeepWithCode(_code));
  }

  /// Takes what [other] has and this one lacks, as a session does.
  Future<void> take(_Device other) async {
    final changes = await other.replica.applier.changesFor(
      await replica.applier.vector(),
    );
    for (final batch in Wire.batches(changes)) {
      await replica.applier.apply(
        Wire.read(Wire.changes(batch))! as SyncChanges,
      );
    }
    await replica.applier.repairOrphans(recoveredTitle: 'Recovered');
    await vault.reload();
  }
}

/// Why the script cannot run here; it is checked where it can.
final Object _noPython = () {
  try {
    final found = Process.runSync('python3', ['-c', 'import cryptography']);
    if (found.exitCode == 0) return false;
  } on ProcessException {
    // No Python.
  }
  return 'needs python3 with the cryptography package';
}();

Matcher _fails(VaultError error) =>
    throwsA(isA<VaultException>().having((e) => e.error, 'error', error));

void main() {
  sqfliteFfiInit();
  final devices = <_Device>[];

  Future<_Device> device(String name) async {
    final d = await _Device.open(name);
    devices.add(d);
    return d;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactoryFfiNoIsolate;
    tmp = await Directory.systemTemp.createTemp('cephal_vault_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
  });

  tearDown(() async {
    for (final d in devices) {
      d.vault.dispose();
      await d.replica.db.close();
    }
    devices.clear();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('made, locked, opened: the items are there', () async {
    final d = await device('a');
    await d.vault.reload();
    expect(d.vault.state, VaultState.none);
    final recovery = await d.vault.create(_keep);
    expect(d.vault.state, VaultState.open);
    final id = await d.vault.add(
      VaultData.login(name: 'Site', username: 'me', password: 'one'),
    );
    await d.vault.change(id, {'password': 'two'});

    d.vault.lock();
    expect(d.vault.state, VaultState.locked);
    expect(d.vault.items, isEmpty);
    await expectLater(
      d.vault.add(VaultData.note(name: 'x', note: 'y')),
      throwsStateError,
    );
    await expectLater(
      d.vault.unlockWithCode('000000'),
      _fails(VaultError.wrongKey),
    );
    expect(d.vault.state, VaultState.locked);

    await d.vault.unlockWithCode(_code);
    expect(d.vault.items.single.data.password, 'two');
    expect(d.vault.items.single.data.username, 'me');
    d.vault.lock();
    // As copied from the sheet.
    await d.vault.unlockWithRecoveryKey(RecoveryKey.parse('$recovery'));
    expect(d.vault.items.single.passwordHistory.single.password, 'one');

    // The app started again.
    final again = _Device(d.replica, d.identity, store: d.store);
    addTearDown(again.vault.dispose);
    await again.vault.reload();
    expect(again.vault.state, VaultState.locked);
    await again.vault.unlockWithCode(_code);
    expect(again.vault.items.single.data.password, 'two');
  });

  test('locked while the code is at work, it stays locked', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    d.vault.lock();
    final opening = d.vault.unlockWithCode(_code);
    await Future<void>.delayed(Duration.zero);
    d.vault.lock();
    await opening;
    expect(d.vault.state, VaultState.locked);
    expect(d.vault.items, isEmpty);
  });

  test('changes made at once each follow the other', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    final id = await d.vault.add(VaultData.login(name: 'Site'));
    await Future.wait([
      d.vault.change(id, {'username': 'me'}),
      d.vault.change(id, {'password': 'p'}),
      d.vault.change(id, {'note': 'n'}),
    ]);
    final item = d.vault.item(id)!;
    expect(
      (item.data.username, item.data.password, item.data.note),
      ('me', 'p', 'n'),
    );
    expect(item.heads, hasLength(1));
  });

  test('the items are in the order of their names, accents left out', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    for (final name in ['Impôts', 'Électricité', 'banque', 'Zoo', 'eau']) {
      await d.vault.add(VaultData.login(name: name));
    }
    expect(d.vault.items.map((i) => i.data.name), [
      'banque',
      'eau',
      'Électricité',
      'Impôts',
      'Zoo',
    ]);
  });

  test('deleted, it is in the trash for 30 days, then nowhere', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    final id = await d.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await d.vault.delete(id);
    expect(d.vault.items, isEmpty);
    expect(d.vault.trash.single.data.name, 'Site');
    await d.vault.restore(id);
    expect(d.vault.items.single.data.password, 'p');
    await d.vault.delete(id);

    d.vault.lock();
    d.now = d.now.add(const Duration(days: 31));
    await d.vault.unlockWithCode(_code);
    expect(d.vault.trash, isEmpty);
    expect(await d.replica.count('block', "type != 'vault'"), 0);
    expect(await d.replica.count('block_content'), 1);
  });

  test('on another device: opened with the passphrase typed once, changed on '
      'both, nothing lost', () async {
    final a = await device('Computer');
    final b = await device('Phone');
    await a.pair(b);
    await a.vault.create(_keep);
    final id = await a.vault.add(
      VaultData.login(name: 'Site', username: 'me', password: 'one'),
    );
    await a.letIn(b);
    expect(b.vault.items.single.data.password, 'one');

    // Apart: one renames it, both change the password.
    a.now = a.now.add(const Duration(minutes: 1));
    b.now = b.now.add(const Duration(minutes: 2));
    await a.vault.change(id, {'password': 'computer', 'name': 'The site'});
    await b.vault.change(id, {'password': 'phone'});
    await b.take(a);
    await a.take(b);
    for (final d in [a, b]) {
      final item = d.vault.items.single;
      expect(item.data.name, 'The site');
      expect(item.data.password, 'phone');
      expect(item.otherPasswords.single.password, 'computer');
      expect(item.otherPasswords.single.device, 'Computer');
    }
    // Chosen on one, settled on both.
    await a.vault.change(id, {'password': 'computer'});
    await b.take(a);
    expect(b.vault.items.single.data.password, 'computer');
    expect(b.vault.items.single.otherPasswords, isEmpty);
    // The vault makes no note, and is in none.
    expect(await b.replica.count('block', "type = 'note'"), 0);
    expect(
      await BlockContentDatabase.instance
          .selectBlockContent(id)
          .then((c) => c.content, onError: (_) => ''),
      anyOf('', isNull),
    );
  });

  test('erased here while changed there, the item stays', () async {
    final a = await device('a');
    final b = await device('b');
    await a.pair(b);
    await a.vault.create(_keep);
    final id = await a.vault.add(VaultData.login(name: 'S', password: 'p'));
    await a.vault.delete(id);
    await a.letIn(b);

    a.vault.lock();
    a.now = a.now.add(const Duration(days: 40));
    await a.vault.unlockWithCode(_code);
    expect(await a.replica.exists(id), isFalse);
    b.now = b.now.add(const Duration(days: 20));
    await b.vault.restore(id);
    await b.vault.change(id, {'password': 'new'});

    await b.take(a);
    await a.take(b);
    await b.take(a);
    for (final d in [a, b]) {
      expect(d.vault.items.single.data.password, 'new', reason: d.replica.name);
      expect(d.vault.unreadable, 0);
    }
  });

  test('a paired device asks, the other gives, and nothing is typed but the '
      'code of the new one', () async {
    final a = await device('Computer');
    final b = await device('Phone');
    await a.pair(b);
    await a.vault.create(_keep);
    await a.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await b.take(a);
    expect(b.vault.state, VaultState.away);
    expect(b.vault.items, isEmpty);
    await b.vault.ask();
    await b.vault.ask();
    expect(b.vault.hasAsked, isTrue);

    await a.take(b);
    expect(a.vault.requests.single.name, 'Phone');
    await a.vault.grant(b.identity.id);
    expect(a.vault.requests, isEmpty);
    await b.take(a);
    expect(b.vault.isGiven, isTrue);
    b.store.guards = true;
    await b.vault.accept(const KeepWithDevice());
    expect(b.vault.state, VaultState.open);
    expect(b.vault.items.single.data.password, 'p');
    expect(b.vault.way, UnlockWay.device);

    // Used, it is gone everywhere.
    await a.take(b);
    for (final d in [a, b]) {
      expect(await d.replica.count('block', "type = 'vaultAccess'"), 0);
    }
    b.vault.lock();
    expect(b.vault.state, VaultState.locked);
    b.store.recognised = false;
    expect(await b.vault.unlockWithDevice(), isFalse);
    expect(b.vault.state, VaultState.locked);
    b.store.recognised = true;
    expect(await b.vault.unlockWithDevice(), isTrue);
    expect(b.vault.items, hasLength(1));

    // The phone lost it (its own code was removed): it can ask again.
    b.vault.lock();
    b.store.guarded.clear();
    await expectLater(b.vault.unlockWithDevice(), _fails(VaultError.keyLost));
    expect(b.vault.state, VaultState.away);
    await a.letIn(b);
    expect(b.vault.items, hasLength(1));
  });

  test('a device not paired here gets nothing, whatever it writes; a refusal '
      'erases the request', () async {
    final a = await device('Computer');
    final b = await device('Phone');
    final stranger = await device('Stranger');
    await a.pair(b);
    await b.pair(stranger);
    await a.vault.create(_keep);
    await b.take(a);
    await stranger.take(b);
    // Through the phone, which knows it.
    await stranger.vault.ask();
    await b.take(stranger);
    await a.take(b);
    expect(a.vault.requests, isEmpty);
    await expectLater(a.vault.grant(stranger.identity.id), throwsStateError);
    // Another device's place, with its own name in it.
    await VaultStore(stranger.replica.db).writeAccess(
      (await VaultStore(stranger.replica.db).vaults()).single,
      stranger.identity.id,
      {
        'kind': 'request',
        'device': b.identity.id,
        'at': stranger.now.millisecondsSinceEpoch,
      },
    );
    await b.take(stranger);
    await a.take(b);
    expect(a.vault.requests, isEmpty);

    await b.vault.ask();
    await a.take(b);
    expect(a.vault.requests, hasLength(1));
    // Forgotten for a week.
    a.now = a.now.add(const Duration(days: 8));
    await a.vault.reload();
    expect(a.vault.requests, isEmpty);
    a.now = a.now.subtract(const Duration(days: 8));
    await a.vault.reload();
    await a.vault.refuse(b.identity.id);
    expect(a.vault.requests, isEmpty);
    await b.take(a);
    expect(b.vault.hasAsked, isFalse);
    expect(b.vault.state, VaultState.away);
  });

  test('a phone that does not recognise its user makes no vault', () async {
    final d = await device('a');
    d.store
      ..guards = true
      ..recognised = false;
    await expectLater(
      d.vault.create(const KeepWithDevice()),
      throwsA(anything),
    );
    await d.vault.reload();
    expect(d.vault.state, VaultState.none);
    expect(await d.replica.count('block'), 0);
  });

  test('locked while something is written, it is written with the key, not '
      'with what locking left of it', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    for (var i = 0; i < 10; i++) {
      final writing = d.vault.add(VaultData.login(name: 'n$i', password: 'p'));
      for (var wait = 0; wait < i; wait++) {
        await Future<void>.delayed(Duration.zero);
      }
      d.vault.lock();
      // Too early, it is refused; else it is written whole.
      await writing.then<Object?>((id) => id, onError: (Object e) => e);
      expect(d.vault.state, VaultState.locked);
      expect(d.vault.items, isEmpty);
      await d.vault.unlockWithCode(_code);
      expect(d.vault.unreadable, 0, reason: 'step $i');
    }
    expect(d.vault.items, isNotEmpty);
  });

  test('three devices, changes and syncs at random: the same vault, and no '
      'password missing', () async {
    // 3 are enough for each run; `CEPHAL_VAULT_FUZZ_ROUNDS` for more.
    final rounds =
        int.tryParse(Platform.environment['CEPHAL_VAULT_FUZZ_ROUNDS'] ?? '') ??
        3;
    for (var seed = 0; seed < rounds; seed++) {
      final random = Random(seed);
      final three = [
        for (final name in ['a', 'b', 'c']) await device('$name$seed'),
      ];
      await three[0].pair(three[1]);
      await three[0].pair(three[2]);
      await three[1].pair(three[2]);
      await three.first.vault.create(_keep);
      for (final d in three.skip(1)) {
        await three.first.letIn(d);
      }
      final set = <String, Set<String>>{};
      for (var step = 0; step < 40; step++) {
        final d = three[random.nextInt(3)];
        d.now = d.now.add(Duration(minutes: random.nextInt(9)));
        final all = [...d.vault.items, ...d.vault.trash];
        final id = all.isEmpty ? null : all[random.nextInt(all.length)].id;
        switch (random.nextInt(6)) {
          case 0 when set.length < 4:
            final made = await d.vault.add(
              VaultData.login(name: 'n$step', password: 'p$step'),
            );
            set[made] = {'p$step'};
          case 1 || 2 when id != null:
            await d.vault.change(id, {'password': 'p$step'});
            set[id]!.add('p$step');
          case 3 when id != null:
            await d.vault.delete(id);
          case _:
            final other = three[random.nextInt(3)];
            if (other != d) await d.take(other);
        }
      }
      for (var round = 0; round < 2; round++) {
        for (final d in three) {
          for (final other in three) {
            if (other != d) await d.take(other);
          }
        }
      }
      String seen(_Device d) => jsonEncode([
        for (final i in [...d.vault.items, ...d.vault.trash])
          [i.id, i.deleted, i.data.fields, i.heads],
      ]);
      expect(seen(three[1]), seen(three[0]), reason: 'seed $seed');
      expect(seen(three[2]), seen(three[0]), reason: 'seed $seed');
      for (final MapEntry(key: id, value: passwords) in set.entries) {
        final item = three[0].vault.item(id)!;
        expect(
          {
            item.data.password,
            for (final o in item.otherPasswords) o.password,
            for (final h in item.passwordHistory) h.password,
          },
          passwords,
          reason: 'seed $seed',
        );
      }
    }
  });

  test('a version damaged in the database is left out and counted', () async {
    final d = await device('a');
    await d.vault.create(_keep);
    final id = await d.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await d.vault.change(id, {'password': 'q'});
    final store = VaultStore(d.replica.db);
    final last = d.vault.item(id)!.heads.single;
    d.vault.lock();
    for (final bad in ['not base64!', base64Encode(List.filled(400, 1))]) {
      await d.replica.db.update(
        'block_content',
        {'content': bad},
        where: 'block_id = ?',
        whereArgs: [last],
      );
      await d.vault.unlockWithCode(_code);
      expect(d.vault.items.single.data.password, 'p');
      d.vault.lock();
    }
    expect(await store.revisions((await store.vaults()).single), hasLength(2));
  });

  test('back from the readable file of a backup, the vault opens with the '
      'recovery sheet', () async {
    final d = await device('a');
    final recovery = await d.vault.create(_keep);
    final id = await d.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await d.vault.change(id, {'password': 'q'});
    final json =
        jsonDecode(
              jsonEncode(
                CephalTree.toJson(await WorkspaceSnapshot.read(d.replica.db)),
              ),
            )
            as Map<String, dynamic>;
    final back = await device('back');
    await CephalTree.restoreInto(back.replica.db, json);
    await back.vault.reload();
    // Another device: its keyring knows nothing of this vault.
    expect(back.vault.state, VaultState.away);
    await back.vault.unlockWithRecoveryKey(recovery);
    await back.vault.keep(_keep);
    back.vault.lock();
    await back.vault.unlockWithCode(_code);
    expect(back.vault.items.single.data.password, 'q');
    expect(back.vault.items.single.passwordHistory.single.password, 'p');
    expect(await back.replica.count('block_content_fts', "content != ''"), 0);
  });

  /// Two devices that each made a vault, with one item in it, then met: the
  /// vault of [_Device] `b` is the newer.
  Future<(_Device, _Device, RecoveryKey, RecoveryKey)> apart() async {
    final a = await device('Computer');
    final b = await device('Phone');
    final sheetA = await a.vault.create(_keep);
    await a.vault.add(VaultData.login(name: 'Old', password: 'old'));
    // The blocks keep the milliseconds of the clock.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final sheetB = await b.vault.create(_keep);
    await b.vault.add(VaultData.login(name: 'New', password: 'new'));
    await a.pair(b);
    return (a, b, sheetA, sheetB);
  }

  List<String> names(_Device d) => [for (final i in d.vault.items) i.data.name];

  test('two vaults made apart: each device keeps its own open, then the newer '
      'joins the older, and a change made on a third is not lost', () async {
    final (a, b, _, sheetB) = await apart();
    // It opens the vault of the phone only.
    final c = await device('Tablet');
    await b.pair(c);
    await b.letIn(c);
    await b.take(a);
    await a.take(b);
    expect(names(a), ['Old']);
    expect(names(b), ['New']);
    expect((a.vault.canJoin, a.vault.isOtherApart), (false, true));
    expect((b.vault.canJoin, b.vault.isOtherApart), (true, false));
    b.vault.lock();
    await b.vault.reload();
    expect(b.vault.state, VaultState.locked);
    expect(b.vault.canJoin, isFalse, reason: 'locked');
    await b.vault.unlockWithCode(_code);

    await b.vault.ask();
    expect(b.vault.hasAsked, isTrue);
    await a.take(b);
    expect(a.vault.requests.single.name, 'Phone');
    await a.vault.grant(b.identity.id);
    await b.take(a);
    expect(b.vault.isGiven, isTrue);
    await b.vault.accept(const KeepWithCode('another code'));
    expect(names(b), ['New', 'Old']);
    expect((b.vault.canJoin, b.vault.isGiven), (false, false));
    b.vault.lock();
    await b.vault.unlockWithCode('another code');
    expect(names(b), ['New', 'Old']);

    // The tablet, not told yet, changes an item of the newer vault.
    await c.vault.change(c.vault.items.single.id, {'password': 'newer'});
    await b.take(c);
    await a.take(b);
    expect(a.vault.isOtherApart, isFalse);
    expect(a.vault.unreadable, 0);
    expect(names(a), ['New', 'Old']);
    expect(a.vault.items.first.data.password, 'newer');
    // Changed where it came, and there it is.
    await a.vault.change(a.vault.items.first.id, {'username': 'me'});
    await b.take(a);
    await c.take(b);
    expect(b.vault.items.first.data.username, 'me');
    expect(names(c), ['New'], reason: 'its own, until it joins too');
    expect(c.vault.items.single.data.username, 'me');
    expect(c.vault.canJoin, isTrue);

    // One new sheet closes both the old ones.
    final sheet = await a.vault.newRecoveryKey();
    final store = VaultStore(a.replica.db);
    for (final id in await store.vaults()) {
      final header = (await store.header(id))!;
      await expectLater(
        header.openWithRecoveryKey(sheetB),
        _fails(VaultError.wrongKey),
      );
    }
    a.vault.lock();
    await a.vault.unlockWithRecoveryKey(sheet);
    expect(names(a), ['New', 'Old']);
  });

  test('two vaults made apart, joined with the sheet of the older', () async {
    final (a, b, sheetA, sheetB) = await apart();
    await b.take(a);
    expect(await b.vault.takesRecoveryKey(sheetB, join: true), isFalse);
    expect(await b.vault.takesRecoveryKey(sheetA, join: true), isTrue);
    await expectLater(
      b.vault.joinWithRecoveryKey(sheetB, _keep),
      _fails(VaultError.wrongKey),
    );
    expect(names(b), ['New']);
    // A phone that does not recognise its user: nothing is lost, and it can
    // be tried again.
    b.store
      ..guards = true
      ..recognised = false;
    await expectLater(
      b.vault.joinWithRecoveryKey(sheetA, const KeepWithDevice()),
      throwsA(anything),
    );
    expect(b.vault.way, UnlockWay.code);
    b.store.recognised = true;
    await b.vault.joinWithRecoveryKey(sheetA, const KeepWithDevice());
    expect(names(b), ['New', 'Old']);
    await a.take(b);
    expect(names(a), ['New', 'Old']);
    // A device that had none asks for the older, and gets all.
    final c = await device('Tablet');
    await a.pair(c);
    await a.letIn(c);
    expect(names(c), ['New', 'Old']);
  });

  test('a backup restored: the newer sheet of a peer wins; with no peer, the '
      'sheet of the backup opens it', () async {
    final a = await device('Computer');
    final b = await device('Phone');
    await a.pair(b);
    final first = await a.vault.create(_keep);
    await a.vault.add(VaultData.login(name: 'Before', password: 'p'));
    await a.letIn(b);
    await a.take(b);
    await a.replica.recorder.flush();
    final copy = p.join(tmp.path, 'restored.db');
    await a.replica.db.execute('VACUUM INTO ?', [copy]);

    final second = await a.vault.newRecoveryKey();
    await a.vault.add(VaultData.login(name: 'After', password: 'q'));
    await b.take(a);

    // The backup, on the same computer: its keyring still has the key.
    final back = _Device(
      await Replica.open(tmp, 'restored'),
      a.identity,
      store: a.store,
    );
    devices.add(back);
    await back.replica.recorder.afterRestore();
    await back.vault.reload();
    expect(await back.vault.takesRecoveryKey(first), isTrue);
    expect(await back.vault.takesRecoveryKey(second), isFalse);
    await back.vault.unlockWithCode(_code);
    expect(names(back), ['Before']);
    final made = await back.vault.add(VaultData.note(name: 'Since', note: 'n'));

    await back.take(b);
    await b.take(back);
    for (final d in [back, b]) {
      expect(names(d), ['After', 'Before', 'Since']);
      expect(d.vault.item(made)!.data.note, 'n');
      expect(await d.vault.takesRecoveryKey(first), isFalse);
      expect(await d.vault.takesRecoveryKey(second), isTrue);
    }
  });

  test('the script of docs/FORMATS.md opens a vault, and the one joined to '
      'it, without Cephal', () async {
    final (a, b, sheetA, sheetB) = await apart();
    await b.take(a);
    await b.vault.joinWithRecoveryKey(sheetA, _keep);
    await a.take(b);
    await a.vault.change(a.vault.items.first.id, {'password': 'né à 🔑'});
    await a.vault.delete(a.vault.items.last.id);
    final json = p.join(tmp.path, 'cephal.json');
    await File(json).writeAsString(
      jsonEncode(CephalTree.toJson(await WorkspaceSnapshot.read(a.replica.db))),
    );
    final copy = p.join(tmp.path, 'copy.db');
    await a.replica.db.execute('VACUUM INTO ?', [copy]);
    Future<(int, String)> run(String file, String key) async {
      final process = await Process.start('python3', [
        '-I',
        '-X',
        'utf8',
        p.join('tool', 'vault', 'open_vault.py'),
        file,
      ]);
      process.stdin.writeln(key);
      await process.stdin.close();
      final out = process.stdout.transform(utf8.decoder).join();
      final err = process.stderr.transform(utf8.decoder).join();
      return (await process.exitCode, '${await out}${await err}');
    }

    for (final file in [json, copy]) {
      final (code, out) = await run(file, '$sheetA'.toLowerCase());
      expect(code, 0, reason: out);
      final items = (jsonDecode(out) as List).cast<Map<String, Object?>>();
      expect(items.map((i) => i['name']), ['New', 'Old']);
      expect(items.first['password'], 'né à 🔑');
      expect(items.first['olderPasswords'], ['new']);
      expect(items.last['deleted'], isTrue);
      // The sheet of the newer vault opens that one only.
      final (_, own) = await run(file, '$sheetB');
      expect((jsonDecode(own) as List), hasLength(1));
      final (failed, why) = await run(file, '${RecoveryKey.random()}');
      expect(failed, isNot(0));
      expect(why, contains('does not open'));
    }
  }, skip: _noPython);

  test('no secret, name or site anywhere but in the open vault: tables, '
      'files, backup, export', () async {
    final d = await device('leak');
    final other = await device('peer');
    await d.pair(other);
    BlockDatabase.useDatabaseForTesting(d.replica.db);
    await d.replica.note('n', 'Trip', ['A note next to the vault']);
    final recovery = await d.vault.create(_keep);
    const secrets = [
      'Zanzibank',
      'zed.user',
      'hunter2-first',
      'hunter2-second',
      'zanzibank.example',
      'JBSWY3DPEHPK3PXP',
      'my secret note',
    ];
    final id = await d.vault.add(
      VaultData.login(
        name: secrets[0],
        username: secrets[1],
        password: secrets[2],
        urls: ['https://${secrets[4]}'],
        totp: secrets[5],
        note: secrets[6],
      ),
    );
    await d.vault.change(id, {'password': secrets[3]});
    final gone = await d.vault.add(VaultData.note(name: secrets[0], note: 'x'));
    await d.vault.delete(gone);
    await d.letIn(other);
    await d.take(other);
    // The key itself, as given to the other device.
    final key = d.store.values.values.join();
    expect(key, isNotEmpty);

    final zips = <String, List<int>>{};
    final backup = p.join(tmp.path, 'backup.zip');
    // The app's folder, as it is on a device.
    final base = AttachmentStore.instance.baseDir;
    await Directory(base).create(recursive: true);
    await File(
      p.join(tmp.path, 'leak.db'),
    ).copy(p.join(base, BlockDatabase.fileName));
    await BackupService(
      baseDir: AttachmentStore.instance.baseDir,
    ).create(backup);
    zips['backup'] = await File(backup).readAsBytes();
    zips['export'] = (await ItemExport.workspace(d.replica.db)).bytes;

    final looked = [
      ...secrets,
      _code,
      '$recovery',
      recovery.letters,
      base64Encode(recovery.bytes),
    ];
    // The text of the note, not secret: it must be found, or this looks at
    // nothing.
    final control = <String>{};
    void check(String where, String text) {
      if (text.contains('A note next to the vault')) control.add(where);
      for (final s in looked) {
        for (final form in {
          s,
          base64Encode(utf8.encode(s)).replaceAll('=', ''),
        }) {
          expect(text.contains(form), isFalse, reason: '$s in $where');
        }
      }
    }

    for (final device in [d, other]) {
      for (final t in await device.replica.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      )) {
        final table = t['name'] as String;
        for (final row in await device.replica.db.rawQuery(
          'SELECT * FROM "$table"',
        )) {
          for (final MapEntry(:key, :value) in row.entries) {
            check(
              '${device.replica.name}.$table.$key',
              value is List<int> ? latin1.decode(value) : '$value',
            );
          }
        }
      }
    }
    final names = <String>[];
    for (final MapEntry(key: zip, value: bytes) in zips.entries) {
      for (final f in ZipDecoder().decodeBytes(bytes)) {
        names.add('$zip/${f.name}');
        check('$zip/${f.name}', latin1.decode(f.content as List<int>));
      }
    }
    expect(names, contains('backup/cephal.json'));
    expect(names, contains('backup/pkm_database.db'));
    expect(names.where((n) => n.endsWith('.md')), hasLength(2));
    for (final f in tmp.listSync(recursive: true).whereType<File>()) {
      check(f.path, latin1.decode(f.readAsBytesSync()));
    }

    expect(control, contains('leak.block_content.content'));
    expect(control, contains('peer.block_content.content'));
    expect(control, contains('backup/cephal.json'));
    expect(control, contains('backup/pkm_database.db'));
    expect(control, contains(p.join(tmp.path, 'leak.db')));

    // Neither in the search, the home list nor the Markdown.
    expect(
      await BlockContentDatabase.instance.searchBlocks('Zanzibank'),
      isEmpty,
    );
    expect(
      (await BlockDatabase.instance.listChildHomeBlocks(null)).map((b) => b.id),
      ['n'],
    );
  });
}
