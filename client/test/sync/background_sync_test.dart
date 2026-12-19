import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/background_sync.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// One run of the background sync (sync design §7.4, step 7), without the
/// platform's scheduler: what the task does once iOS or Android starts it.
late Directory tmp;
late Replica computer;
late Replica phone;
late LocalNetwork network;
late MemoryKeyStore computerKeys;
late MemoryKeyStore phoneKeys;
final _services = <SyncService>[];

SyncService _service(
  Replica r,
  MemoryKeyStore keys,
  String name, {
  bool createKey = true,
}) {
  final service = SyncService(
    database: () async => r.db,
    keys: keys,
    discovery: LocalDiscovery(network),
    recoveredTitle: () => 'Recovered',
    deviceName: () => name,
    attachments: AttachmentStore(p.join(tmp.path, 'files-$name')),
    createKey: createKey,
    // Ports the system picks: tests run side by side.
    portPool: const [],
  );
  _services.add(service);
  return service;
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

/// Pairs the two devices with the app open on both, then the phone's app
/// goes to the background: its service stops. Returns the computer's.
Future<SyncService> _pairThenLeave() async {
  final onComputer = _service(computer, computerKeys, 'computer');
  final onPhone = _service(phone, phoneKeys, 'phone');
  await onComputer.openPairing();
  await onPhone.openPairing();
  await _until(() => onComputer.found.containsKey(onPhone.identity!.id));
  final incoming = onPhone.incomingPairings.first;
  final asked = await onComputer.pair(onComputer.found[onPhone.identity!.id]!);
  await Future.wait([asked.answer(true), (await incoming).answer(true)]);
  await _until(() => onComputer.syncing.isEmpty && onPhone.syncing.isEmpty);
  await onPhone.stop();
  await onComputer.closePairing();
  return onComputer;
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_background_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    computer = await Replica.open(tmp, 'computer');
    phone = await Replica.open(tmp, 'phone');
    network = LocalNetwork();
    computerKeys = MemoryKeyStore();
    phoneKeys = MemoryKeyStore();
  });

  tearDown(() async {
    for (final s in _services) {
      await s.stop();
    }
    _services.clear();
    await computer.db.close();
    await phone.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('a run finds the paired computer, syncs both ways, and stops', () async {
    final onComputer = await _pairThenLeave();
    // Written while the phone's app is in the background.
    await phone.note('p', 'Written on the train', ['an idea']);
    await computer.note('c', 'Written at the desk', ['a plan']);

    final run = _service(phone, phoneKeys, 'phone', createKey: false);
    final synced = await BackgroundSync.runWith(
      run,
      budget: const Duration(seconds: 20),
    );
    expect(synced, {onComputer.identity!.id});
    expect(run.running, isFalse);
    expect(await computer.text('p-1'), 'an idea');
    expect(await phone.text('c-1'), 'a plan');
    await expectConverged([computer, phone]);
  });

  test('a run starts the session itself when the computer, which still '
      'holds the phone as seen, does not', () async {
    final onComputer = await _pairThenLeave();
    final phoneId = (await DeviceIdentity.load(phoneKeys)).id;
    // The phone went away without a goodbye: the computer still holds it.
    onComputer.found[phoneId] = FoundDevice(
      id: phoneId,
      platform: 'android',
      addresses: const ['127.0.0.1'],
      port: 1,
    );
    await phone.note('p', 'Written on the train', ['an idea']);

    final run = _service(phone, phoneKeys, 'phone', createKey: false);
    final synced = await BackgroundSync.runWith(
      run,
      budget: const Duration(seconds: 20),
      grace: const Duration(milliseconds: 300),
    );
    expect(synced, {onComputer.identity!.id});
    expect(await computer.text('p-1'), 'an idea');
  });

  test('a run with no device paired starts nothing and makes no key', () async {
    final run = _service(phone, phoneKeys, 'phone', createKey: false);
    expect(
      await BackgroundSync.runWith(run, budget: const Duration(seconds: 5)),
      isEmpty,
    );
    expect(run.running, isFalse);
    expect(await phoneKeys.read('cephal_sync_private_key'), isNull);
  });

  test('a run gives up when the paired device is not on the network', () async {
    final onComputer = await _pairThenLeave();
    await onComputer.stop();
    final run = _service(phone, phoneKeys, 'phone', createKey: false);
    final started = DateTime.now();
    final synced = await BackgroundSync.runWith(
      run,
      budget: const Duration(seconds: 1),
    );
    expect(synced, isEmpty);
    expect(run.running, isFalse);
    expect(
      DateTime.now().difference(started),
      lessThan(const Duration(seconds: 5)),
    );
  });

  test('the background never makes a new key in place of a lost one', () async {
    await expectLater(
      DeviceIdentity.load(MemoryKeyStore(), create: false),
      throwsStateError,
    );
    final run = _service(phone, MemoryKeyStore(), 'phone', createKey: false);
    await run.start();
    expect(run.running, isFalse);
    expect(run.error, contains('no device key'));
  });
}
