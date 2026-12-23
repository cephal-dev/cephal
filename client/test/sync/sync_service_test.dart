import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_errors.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// Two devices in one process, each with its database and its service,
/// found through [LocalDiscovery], talking over loopback sockets.
late Directory tmp;
late Replica a;
late Replica b;
late SyncService sa;
late SyncService sb;

SyncService _service(
  Replica r,
  LocalNetwork network,
  String name, {
  KeyStore? keys,
  Discovery? discovery,
  Future<String> Function()? networkState,
}) => SyncService(
  database: () async => r.db,
  keys: keys ?? MemoryKeyStore(),
  discovery: discovery ?? LocalDiscovery(network),
  recoveredTitle: () => 'Recovered',
  deviceName: () => name,
  interval: const Duration(milliseconds: 200),
  firstRetry: const Duration(milliseconds: 200),
  // Ports the system picks: tests run side by side.
  portPool: const [],
  answerWait: const Duration(milliseconds: 300),
  networkCheck: const Duration(milliseconds: 100),
  networkState: networkState ?? () async => 'test',
);

/// Finds the other devices, but gives them a port that does not answer.
class _DeadPortDiscovery implements Discovery {
  _DeadPortDiscovery(this.inner, this.port);

  final Discovery inner;
  final int port;

  @override
  Stream<FoundDevice> get found => inner.found.map(
    (d) => FoundDevice(
      id: d.id,
      platform: d.platform,
      addresses: d.addresses,
      port: port,
    ),
  );

  @override
  Stream<String> get lost => inner.lost;

  @override
  Stream<bool> get denied => inner.denied;

  @override
  Future<void> start({
    required String id,
    required String platform,
    required int port,
  }) => inner.start(id: id, platform: platform, port: port);

  @override
  Future<void> stop() => inner.stop();

  @override
  Future<void> searchAgain() => inner.searchAgain();
}

Future<void> _until(
  FutureOr<bool> Function() done, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (!await done()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// Pairs a and b, the user confirming on both, and waits for the session
/// that follows.
Future<void> _pairBoth() async {
  await sa.openPairing();
  await sb.openPairing();
  await _until(() => sa.found.containsKey(sb.identity!.id));
  final incoming = sb.incomingPairings.first;
  final asked = await sa.pair(sa.found[sb.identity!.id]!);
  final answered = await incoming;
  expect(asked.code, answered.code);
  expect(asked.deviceName, 'phone');
  expect(answered.deviceName, 'computer');
  final both = await Future.wait([asked.answer(true), answered.answer(true)]);
  expect(both, [true, true]);
  // Their first session: it may not have started yet, and each remembers
  // where it reached the other at its end.
  for (final r in [a, b]) {
    await _until(
      () async => (await SyncPeers(r.db).all()).single.lastSync != null,
    );
  }
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_service_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
    final network = LocalNetwork();
    sa = _service(a, network, 'computer');
    sb = _service(b, network, 'phone');
  });

  tearDown(() async {
    await sa.stop();
    await sb.stop();
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('addresses are tried IPv4 first, and a link-local IPv6 address '
      'with no interface on each interface', () async {
    final hosts = await SyncService.candidates([
      'fe80::1',
      '192.168.1.20',
      '2001:db8::5',
      'fe80::2%eth0',
    ]);
    expect(hosts.take(3), ['192.168.1.20', '2001:db8::5', 'fe80::2%eth0']);
    expect(hosts.skip(3).every((h) => h.startsWith('fe80::1%')), isTrue);
  });

  test('nothing runs while no device is paired', () async {
    await sa.startIfPaired();
    expect(sa.running, isFalse);
    await sa.openPairing();
    expect(sa.running, isTrue);
    await sa.closePairing();
    expect(sa.running, isFalse);
  });

  test('pairing, confirmed on both, turns sync on and brings the two '
      'workspaces together', () async {
    await a.note('n', 'From the computer', ['one']);
    await b.note('m', 'From the phone', ['two']);
    await _pairBoth();
    expect(await a.recorder.enabled, isTrue);
    expect(await b.recorder.enabled, isTrue);
    expect((await SyncPeers(a.db).all()).single.name, 'phone');
    expect((await SyncPeers(b.db).all()).single.name, 'computer');

    // The first session follows the pairing.
    await _until(() async => await b.exists('n') && await a.exists('m'));
    await _until(
      () async => (await SyncPeers(a.db).all()).single.lastSync != null,
    );
    await syncAll([a, b]);
    await expectConverged([a, b]);
  });

  test('a refusal on either side pairs nothing', () async {
    await sa.openPairing();
    await sb.openPairing();
    await _until(() => sa.found.containsKey(sb.identity!.id));
    final incoming = sb.incomingPairings.first;
    final asked = await sa.pair(sa.found[sb.identity!.id]!);
    final answered = await incoming;
    final both = await Future.wait([
      asked.answer(true),
      answered.answer(false),
    ]);
    expect(both, [false, false]);
    expect(await SyncPeers(a.db).isEmpty(), isTrue);
    expect(await SyncPeers(b.db).isEmpty(), isTrue);
  });

  test('a device whose pairing screen is closed cannot be paired', () async {
    await sa.openPairing();
    await sb.openPairing();
    await _until(() => sa.found.containsKey(sb.identity!.id));
    sb.pairingOpen = false;
    await expectLater(sa.pair(sa.found[sb.identity!.id]!), throwsA(anything));
  });

  test('a change made later reaches the other device by itself', () async {
    await a.note('n', 'Plan', ['one']);
    await _pairBoth();
    await _until(() async => await b.exists('n'));
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    await a.setText('n-1', 'one, edited later');
    // The periodic check sees the change waiting and syncs.
    await _until(() async => await b.text('n-1') == 'one, edited later');
    await b.setText('n-1', 'one, edited on the phone');
    await _until(() async => await a.text('n-1') == 'one, edited on the phone');
  });

  test('a forgotten device is refused', () async {
    await a.note('n', 'Plan', ['one']);
    await _pairBoth();
    await _until(() async => await b.exists('n'));
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    await sb.forget(sa.identity!.id);
    await a.setText('n-1', 'not for b');
    await sa.syncNow();
    // A session the periodic check started may still be failing.
    await _until(
      () async => (await SyncPeers(a.db).all()).single.lastError != null,
    );
    expect(await b.text('n-1'), 'one');
  });

  test(
    'a device found but not answering is taken off the network (#189)',
    () async {
      await _pairBoth();
      await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
      final id = sb.identity!.id;
      final live = sa.found[id]!.port;
      // Its announcement outlived it: the port it gave no longer answers.
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = dead.port;
      await dead.close();
      sa.found[id] = FoundDevice(
        id: id,
        platform: 'ios',
        addresses: [InternetAddress.loopbackIPv4.address],
        port: port,
      );
      // Where it was reached before is forgotten: only the stale
      // announcement is left.
      await a.db.delete('sync_meta', where: "key = 'peer_addr:$id'");
      await sa.renamePeer(id, 'phone');
      await sa.syncWith(id);
      final error = (await SyncPeers(a.db).all()).single.lastError!;
      expect(SyncErrorKind.of(error), SyncErrorKind.unreachable);
      // Not a failure for the home screen.
      expect(sa.status.state, isNot(SyncState.error));

      // The search starts again and finds it where it is now (#236).
      await _until(() => sa.found[id]?.port == live);
      await a.note('n', 'Written after the stale address', ['one']);
      await _until(() async => await b.exists('n'));
    },
  );

  test('a stale announcement is passed over: the device is reached where '
      'it was last reached (#236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    final id = sb.identity!.id;
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = dead.port;
    await dead.close();
    sa.found[id] = FoundDevice(
      id: id,
      platform: 'ios',
      addresses: [InternetAddress.loopbackIPv4.address],
      port: port,
    );
    await a.note('n', 'Written with a stale announcement', ['one']);
    // Refused while the session of the timer is under way.
    await _until(() async {
      await sa.syncWith(id);
      return b.exists('n');
    });
    expect((await SyncPeers(a.db).all()).single.lastError, isNull);
  });

  test('a paired device whose announcement never comes is reached where '
      'it was last reached (#236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    // Neither sees the other's announcement any more.
    sa.found.clear();
    sb.found.clear();
    await a.note('n', 'Written while not found', ['one']);
    await b.note('m', 'Written on the other', ['two']);
    await _until(() async => await b.exists('n') && await a.exists('m'));
    // Reached that way, it is shown on the network.
    await _until(
      () =>
          sa.found.containsKey(sb.identity!.id) ||
          sb.found.containsKey(sa.identity!.id),
    );
  });

  test('when the first device cannot reach the other, the other starts the '
      'session (#236)', () async {
    final keysA = MemoryKeyStore();
    final keysB = MemoryKeyStore();
    var network = LocalNetwork();
    await sa.stop();
    await sb.stop();
    sa = _service(a, network, 'computer', keys: keysA);
    sb = _service(b, network, 'phone', keys: keysB);
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    await sa.stop();
    await sb.stop();
    // The one with the smaller id, which starts first, can only see the
    // other at a port that does not answer (a firewall on the other side),
    // and remembers nothing else.
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = dead.port;
    await dead.close();
    final aFirst = sa.identity!.id.compareTo(sb.identity!.id) < 0;
    final firstRep = aFirst ? a : b;
    final secondRep = aFirst ? b : a;
    await firstRep.db.delete('sync_meta', where: "key LIKE 'peer%'");
    network = LocalNetwork();
    Discovery discoveryOf(bool first) =>
        first
            ? _DeadPortDiscovery(LocalDiscovery(network), port)
            : LocalDiscovery(network);
    sa = _service(
      a,
      network,
      'computer',
      keys: keysA,
      discovery: discoveryOf(aFirst),
    );
    sb = _service(
      b,
      network,
      'phone',
      keys: keysB,
      discovery: discoveryOf(!aFirst),
    );
    await firstRep.note('n', 'Written on the first', ['one']);
    await sa.startIfPaired();
    await sb.startIfPaired();
    await _until(() async => await secondRep.exists('n'));
  });

  test(
    'both starting at once and refusing each other, they sync anyway',
    () async {
      await _pairBoth();
      await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
      await a.note('n', 'Written on one', ['one']);
      await b.note('m', 'Written on the other', ['two']);
      await Future.wait([
        sa.syncWith(sb.identity!.id),
        sb.syncWith(sa.identity!.id),
      ]);
      await _until(() async => await b.exists('n') && await a.exists('m'));
    },
  );

  test('on another network, the devices are looked for again (#236)', () async {
    var networkA = 'wifi-1';
    final network = LocalNetwork();
    await sa.stop();
    await sb.stop();
    sa = _service(a, network, 'computer', networkState: () async => networkA);
    sb = _service(b, network, 'phone');
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    // Neither sees the other any more, nor remembers where it was.
    await a.db.delete('sync_meta', where: "key LIKE 'peer%'");
    await b.db.delete('sync_meta', where: "key LIKE 'peer%'");
    await sa.renamePeer(sb.identity!.id, 'phone');
    await sb.renamePeer(sa.identity!.id, 'computer');
    sa.found.clear();
    sb.found.clear();
    await a.note('n', 'Written before the new network', ['one']);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await b.exists('n'), isFalse);
    networkA = 'wifi-2';
    await _until(() async => await b.exists('n'));
  });

  test('a refresh of the search finds the other device again, and is '
      'found again (#236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    // A phone back from the background: what it found before is dropped
    // and asked again.
    await sa.refreshDiscovery();
    await _until(
      () =>
          sa.found.containsKey(sb.identity!.id) &&
          sb.found.containsKey(sa.identity!.id),
    );
    await a.note('n', 'Written after the refresh', ['one']);
    await _until(() async => await b.exists('n'));
  });

  test('a phone back from the background listens on a new port, and the '
      'other device syncs with it there (#236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    final before = sb.port;
    await sb.refreshDiscovery(rebind: true);
    expect(sb.port, isNot(before));
    await _until(() => sa.found[sb.identity!.id]?.port == sb.port);
    await a.note('n', 'Written after the phone came back', ['one']);
    await b.note('m', 'Written on the phone', ['two']);
    await _until(() async => await b.exists('n') && await a.exists('m'));
  });

  test('the socket closed under sync is opened again and announced '
      '(iOS, #236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    final before = sb.serverForTesting;
    await sb.loseServerForTesting();
    await _until(() => !identical(sb.serverForTesting, before));
    expect(sb.running, isTrue);
    await _until(() => sa.found[sb.identity!.id]?.port == sb.port);
    await a.note('n', 'Written after the socket was lost', ['one']);
    await _until(() async => await b.exists('n'));
  });

  test('"Sync now" looks again for a paired device not on the network '
      '(#236)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    final id = sb.identity!.id;
    // Taken off the network, and no announcement comes by itself.
    sa.found.remove(id);
    await a.note('n', 'Written while the other was not found', ['one']);
    await sa.syncNow(lookAgain: true);
    expect(sa.found.containsKey(id), isTrue);
    await _until(() async => await b.exists('n'));
  });

  test('what is written while a session runs is sent without another edit '
      '(#254)', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    await a.note('n', 'Plan', ['one']);
    await _until(() async => await b.exists('n-1'));
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);

    // Both write when the first batch of the next session is applied: after
    // what each sends was read, before the session ends.
    SyncSession.onBatchApplied = (_) {
      SyncSession.onBatchApplied = null;
      unawaited(a.setText('n-1', 'late on a'));
      unawaited(b.setText('n-2', 'late on b'));
    };
    addTearDown(() => SyncSession.onBatchApplied = null);
    await b.block('n-2', 'paragraph', 'two', parentId: 'n', order: 9);
    Future<Object?> text(Replica r, String id) async =>
        (await r.db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [id],
        )).firstOrNull?['content'];
    await _until(
      () async =>
          await text(b, 'n-1') == 'late on a' &&
          await text(a, 'n-2') == 'late on b',
      timeout: const Duration(seconds: 5),
    );
  });

  test('a device that stays busy is asked less and less, and syncs once it '
      'is free', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    final (ida, idb) = (sa.identity!.id, sb.identity!.id);
    // As if a session with b had never ended on a.
    sa.syncing.add(idb);
    var asked = 0;
    var running = false;
    void count() {
      final now = sb.syncing.contains(ida);
      if (now && !running) asked++;
      running = now;
    }

    sb.addListener(count);
    addTearDown(() => sb.removeListener(count));
    unawaited(sb.syncWith(ida));
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(asked, inInclusiveRange(2, 8));

    sa.syncing.remove(idb);
    await b.note('n', 'Written meanwhile', ['one']);
    await _until(() async => await a.exists('n'));
  });

  test('stopping does not open the socket again', () async {
    await _pairBoth();
    await sb.stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(sb.running, isFalse);
    expect(sb.port, isNull);
  });

  test('after a restart, the paired devices sync again', () async {
    await _pairBoth();
    await _until(() => sa.syncing.isEmpty && sb.syncing.isEmpty);
    await sa.stop();
    await sb.stop();
    await a.note('n', 'Written while apart', ['one']);
    await sa.startIfPaired();
    await sb.startIfPaired();
    expect(sa.running && sb.running, isTrue);
    await _until(() async => await b.exists('n'));
  });
}
