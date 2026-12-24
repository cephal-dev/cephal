import 'dart:math';

import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:flutter_test/flutter_test.dart';

/// An item made of its versions (vault design §6.3): what two devices changed
/// apart is merged, and no password is ever dropped in silence.
VaultRevision _version(
  String id,
  List<String> after,
  int at,
  Map<String, Object?> fields, {
  bool deleted = false,
  String device = 'Phone',
}) => VaultRevision(
  id: id,
  after: after,
  at: at,
  device: device,
  data: VaultData({'kind': 'login', 'name': 'Site', ...fields}),
  deleted: deleted,
);

void main() {
  test('versions that follow each other: the last one is the item', () {
    final item = VaultItem.of('i', [
      _version('b', ['a'], 2, {'password': 'two'}),
      _version('c', ['b'], 3, {'password': 'three', 'username': 'me'}),
      _version('a', [], 1, {'password': 'one'}),
    ]);
    expect(item.data.password, 'three');
    expect(item.data.username, 'me');
    expect(item.heads, ['c']);
    expect(item.otherPasswords, isEmpty);
    expect(item.passwordHistory.map((h) => h.password), ['two', 'one']);
  });

  test('two devices changed different fields: both changes are there', () {
    final item = VaultItem.of('i', [
      _version('a', [], 1, {'password': 'p', 'username': 'old', 'note': 'n'}),
      _version(
        'b',
        ['a'],
        2,
        {'password': 'p', 'username': 'new', 'note': 'n'},
      ),
      _version('c', ['a'], 3, {'password': 'q', 'username': 'old'}),
    ]);
    expect(item.data.username, 'new');
    expect(item.data.password, 'q');
    expect(
      item.data.note,
      '',
      reason: 'emptied on one, untouched on the other',
    );
    expect(item.otherPasswords, isEmpty);
    expect(item.heads, unorderedEquals(['b', 'c']));
  });

  test('both changed the password: the later one, and the other is told', () {
    final item = VaultItem.of('i', [
      _version('a', [], 1, {'password': 'p'}),
      _version('b', ['a'], 2, {'password': 'home'}, device: 'Computer'),
      _version('c', ['a'], 3, {'password': 'office'}, device: 'Phone'),
    ]);
    expect(item.data.password, 'office');
    expect(item.otherPasswords.single.password, 'home');
    expect(item.otherPasswords.single.device, 'Computer');
    // The next version follows both: the choice is made.
    final chosen = VaultItem.of('i', [
      ...item.revisions,
      _version('d', item.heads, 4, {'password': 'home'}),
    ]);
    expect(chosen.data.password, 'home');
    expect(chosen.otherPasswords, isEmpty);
    expect(chosen.passwordHistory.map((h) => h.password), ['office', 'p']);
  });

  test('the same password saved on both is no conflict', () {
    final item = VaultItem.of('i', [
      _version('a', [], 1, {'password': 'p'}),
      _version('b', ['a'], 2, {'password': 'new'}),
      _version('c', ['a'], 3, {'password': 'new'}),
    ]);
    expect(item.data.password, 'new');
    expect(item.otherPasswords, isEmpty);
  });

  test('deleted here, changed there: it comes back with the change', () {
    final versions = [
      _version('a', [], 1, {'password': 'p'}),
      _version('b', ['a'], 5, {'password': 'p'}, deleted: true),
      _version('c', ['a'], 2, {'password': 'new'}),
    ];
    final item = VaultItem.of('i', versions);
    expect(item.deleted, isFalse);
    expect(item.data.password, 'new');
    final both = VaultItem.of('i', [
      ...versions,
      _version('d', ['c'], 6, {'password': 'new'}, deleted: true),
    ]);
    expect(both.deleted, isTrue);
  });

  test('without the version they come from, no value is lost', () {
    // The common version was erased with the old ones.
    final item = VaultItem.of('i', [
      _version('b', ['gone'], 2, {'password': 'one', 'username': 'me'}),
      _version('c', ['gone'], 3, {'password': 'two'}),
    ]);
    expect(item.data.password, 'two');
    expect(item.data.username, 'me');
    expect(item.otherPasswords.single.password, 'one');
  });

  test('a field of a newer version of Cephal is kept', () {
    final item = VaultItem.of('i', [
      _version('a', [], 1, {
        'passkey': {'rp': 'x'},
      }),
    ]);
    final changed = item.data.copyWith({'username': 'me', 'note': ''});
    expect(changed.fields['passkey'], {'rp': 'x'});
    expect(changed.fields.containsKey('note'), isFalse);
  });

  test('any order of the versions makes the same item, and every password '
      'ever set is in it', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final versions = [
        _version('v0', [], 1, {'password': 'p0'}),
      ];
      final set = {'p0'};
      for (var i = 1; i < 12; i++) {
        // Made from any one or two of those before, as devices apart do.
        final after = {
          for (var k = 0; k <= random.nextInt(2); k++)
            versions[random.nextInt(versions.length)].id,
        };
        final from = versions.firstWhere((v) => v.id == after.first);
        final password = random.nextBool() ? 'p$i' : from.data.password;
        set.add(password);
        versions.add(
          _version('v$i', after.toList(), 1 + random.nextInt(20) + i, {
            'password': password,
            if (random.nextBool()) 'username': 'u$i',
          }, deleted: random.nextInt(6) == 0),
        );
      }
      final item = VaultItem.of('i', versions);
      final other = VaultItem.of('i', [...versions]..shuffle(random));
      expect(other.data.fields, item.data.fields, reason: 'seed $seed');
      expect(other.heads, item.heads);
      expect(other.deleted, item.deleted);
      expect(
        {
          item.data.password,
          for (final o in item.otherPasswords) o.password,
          for (final h in item.passwordHistory) h.password,
        },
        set,
        reason: 'seed $seed',
      );
    }
  });

  test('old versions go, but not the last ones nor those of last month', () {
    final now = DateTime(2027, 6);
    int days(int n) => now.subtract(Duration(days: n)).millisecondsSinceEpoch;
    VaultItem chain(int count, int Function(int) age) => VaultItem.of('i', [
      for (var i = 0; i < count; i++)
        _version(
          'v$i',
          [if (i > 0) 'v${i - 1}'],
          days(age(i)),
          {'password': 'p$i'},
        ),
    ]);
    expect(chain(10, (i) => 400 - i).outdated(now), isEmpty);
    expect(
      chain(13, (i) => 400 - i).outdated(now),
      unorderedEquals(['v0', 'v1', 'v2']),
    );
    expect(chain(13, (i) => 20 - i).outdated(now), isEmpty);

    final deleted = VaultItem.of('i', [
      _version('a', [], days(90), {}),
      _version('b', ['a'], days(31), {}, deleted: true),
    ]);
    expect(deleted.isGone(now), isTrue);
    expect(deleted.isGone(now.subtract(const Duration(days: 2))), isFalse);
  });

  test('what is written is read back; anything else is refused', () {
    final version = _version(
      'a',
      ['x', 'y'],
      7,
      {
        'password': 'é🔑',
        'urls': ['https://example.com'],
      },
      deleted: true,
    );
    final read = VaultRevision.decode('a', version.encode());
    expect(read.after, ['x', 'y']);
    expect(read.at, 7);
    expect(read.deleted, isTrue);
    expect(read.data.password, 'é🔑');
    expect(read.data.urls, ['https://example.com']);
    for (final bad in ['', '3', '{}', '{"after":[1],"at":1,"data":{}}']) {
      expect(
        () => VaultRevision.decode('a', bad),
        throwsA(isA<VaultException>()),
        reason: bad,
      );
    }
  });

  test('no secret in what a log could show', () {
    final item = VaultItem.of('i', [
      _version('a', [], 1, {'password': 'p'}),
      _version('b', ['a'], 2, {'password': 'hunter2', 'note': 'hunter2'}),
      _version('c', ['a'], 3, {'password': 'hunter3'}),
    ]);
    for (final o in [
      item,
      item.data,
      item.revisions.first,
      item.otherPasswords.first,
    ]) {
      expect('$o', isNot(contains('hunter')));
    }
  });
}
