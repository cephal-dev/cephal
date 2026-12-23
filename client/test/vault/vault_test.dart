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
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_harness.dart';

/// The vault in the database and over the sync (vault design §3 and §6).
late Directory tmp;

const _fast = VaultKdf(memory: 19 * 1024, iterations: 2);
const _passphrase = 'cuivre lampe forêt';

class _Device {
  _Device(this.replica) {
    vault = Vault(
      database: () async => replica.db,
      deviceName: () => replica.name,
      clock: () => now,
    );
  }

  final Replica replica;
  late final Vault vault;
  DateTime now = DateTime(2027);

  static Future<_Device> open(String name) async =>
      _Device(await Replica.open(tmp, name));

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
    final recovery = await d.vault.create(_passphrase, kdf: _fast);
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
    await expectLater(d.vault.unlock('wrong'), _fails(VaultError.wrongKey));
    expect(d.vault.state, VaultState.locked);

    await d.vault.unlock(_passphrase);
    expect(d.vault.items.single.data.password, 'two');
    expect(d.vault.items.single.data.username, 'me');
    d.vault.lock();
    // As copied from the sheet.
    await d.vault.unlockWithRecoveryKey(RecoveryKey.parse('$recovery'));
    expect(d.vault.items.single.passwordHistory.single.password, 'one');

    // The app started again.
    final again = _Device(d.replica);
    addTearDown(again.vault.dispose);
    await again.vault.reload();
    expect(again.vault.state, VaultState.locked);
    await again.vault.unlock(_passphrase);
    expect(again.vault.items.single.data.password, 'two');
  });

  test('locked while the passphrase is at work, it stays locked', () async {
    final d = await device('a');
    await d.vault.create(_passphrase, kdf: _fast);
    d.vault.lock();
    final opening = d.vault.unlock(_passphrase);
    await Future<void>.delayed(Duration.zero);
    d.vault.lock();
    await opening;
    expect(d.vault.state, VaultState.locked);
    expect(d.vault.items, isEmpty);
  });

  test('changes made at once each follow the other', () async {
    final d = await device('a');
    await d.vault.create(_passphrase, kdf: _fast);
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

  test('deleted, it is in the trash for 30 days, then nowhere', () async {
    final d = await device('a');
    await d.vault.create(_passphrase, kdf: _fast);
    final id = await d.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await d.vault.delete(id);
    expect(d.vault.items, isEmpty);
    expect(d.vault.trash.single.data.name, 'Site');
    await d.vault.restore(id);
    expect(d.vault.items.single.data.password, 'p');
    await d.vault.delete(id);

    d.vault.lock();
    d.now = d.now.add(const Duration(days: 31));
    await d.vault.unlock(_passphrase);
    expect(d.vault.trash, isEmpty);
    expect(await d.replica.count('block', "type != 'vault'"), 0);
    expect(await d.replica.count('block_content'), 1);
  });

  test('on another device: opened with the passphrase typed once, changed on '
      'both, nothing lost', () async {
    final a = await device('Computer');
    final b = await device('Phone');
    await a.replica.recorder.enable();
    await b.replica.recorder.enable();
    await a.vault.create(_passphrase, kdf: _fast);
    final id = await a.vault.add(
      VaultData.login(name: 'Site', username: 'me', password: 'one'),
    );
    await b.take(a);
    expect(b.vault.state, VaultState.locked);
    await b.vault.unlock(_passphrase);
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
    await a.replica.recorder.enable();
    await b.replica.recorder.enable();
    await a.vault.create(_passphrase, kdf: _fast);
    final id = await a.vault.add(VaultData.login(name: 'S', password: 'p'));
    await a.vault.delete(id);
    await b.take(a);
    await b.vault.unlock(_passphrase);

    a.vault.lock();
    a.now = a.now.add(const Duration(days: 40));
    await a.vault.unlock(_passphrase);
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

  test('a passphrase changed on one device opens the vault of the other, open '
      'or not', () async {
    final a = await device('a');
    final b = await device('b');
    await a.replica.recorder.enable();
    await b.replica.recorder.enable();
    await a.vault.create(_passphrase, kdf: _fast);
    await a.vault.add(VaultData.login(name: 'Site', password: 'p'));
    await b.take(a);
    await b.vault.unlock(_passphrase);
    await a.vault.changePassphrase('a new one', kdf: _fast);
    await b.take(a);
    expect(b.vault.state, VaultState.open, reason: 'the key is the same');
    b.vault.lock();
    await expectLater(b.vault.unlock(_passphrase), _fails(VaultError.wrongKey));
    await b.vault.unlock('a new one');
    expect(b.vault.items, hasLength(1));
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
      for (final d in three) {
        await d.replica.recorder.enable();
      }
      await three.first.vault.create(_passphrase, kdf: _fast);
      for (final d in three.skip(1)) {
        await d.take(three.first);
        await d.vault.unlock(_passphrase);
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
    await d.vault.create(_passphrase, kdf: _fast);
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
      await d.vault.unlock(_passphrase);
      expect(d.vault.items.single.data.password, 'p');
      d.vault.lock();
    }
    expect(await store.revisions((await store.vaults()).single), hasLength(2));
  });

  test('back from the readable file of a backup, the vault opens', () async {
    final d = await device('a');
    await d.vault.create(_passphrase, kdf: _fast);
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
    await back.vault.unlock(_passphrase);
    expect(back.vault.items.single.data.password, 'q');
    expect(back.vault.items.single.passwordHistory.single.password, 'p');
    expect(await back.replica.count('block_content_fts', "content != ''"), 0);
  });

  test('no secret, name or site anywhere but in the open vault: tables, '
      'files, backup, export', () async {
    final d = await device('leak');
    final other = await device('peer');
    await d.replica.recorder.enable();
    await other.replica.recorder.enable();
    BlockDatabase.useDatabaseForTesting(d.replica.db);
    await d.replica.note('n', 'Trip', ['A note next to the vault']);
    final recovery = await d.vault.create(_passphrase, kdf: _fast);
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
    await other.take(d);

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
      _passphrase,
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
