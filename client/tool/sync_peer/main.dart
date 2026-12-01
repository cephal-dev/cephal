// One device of a two-process sync check (sync design §11, step 5): the
// real network, mDNS through bonsoir, two app processes on one machine.
//
//   flutter build linux -t tool/sync_peer/main.dart
//   CEPHAL_PEER_ROLE=host CEPHAL_PEER_DIR=/tmp/a build/linux/x64/release/bundle/cephal &
//   CEPHAL_PEER_ROLE=join CEPHAL_PEER_DIR=/tmp/b build/linux/x64/release/bundle/cephal
//
// Each device writes a note, the host also an image of 600 KB (attachments,
// §7.6), they pair (both confirm the code by themselves), sync, and each
// waits for the other's note and the joining device for the image's file.
// Exit code 0 when both notes are on both devices and the file arrived. The keys stay in memory: nothing goes to
// the system's keyring.
import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final role = Platform.environment['CEPHAL_PEER_ROLE'] ?? 'host';
  final dir =
      Platform.environment['CEPHAL_PEER_DIR'] ?? Directory.systemTemp.path;
  final code = await _run(role, dir).timeout(
    const Duration(minutes: 2),
    onTimeout: () {
      stdout.writeln('[$role] timed out');
      return 1;
    },
  );
  stdout.writeln('[$role] exit $code');
  exit(code);
}

Future<int> _run(String role, String dir) async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(
    p.join(dir, 'peer.db'),
    options: OpenDatabaseOptions(
      version: BlockDatabase.schemaVersion,
      onCreate: BlockDatabase.onCreate,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
  final mine = 'note-$role';
  final theirs = role == 'host' ? 'note-join' : 'note-host';
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.insert('block', {
    'id': mine,
    'parent_id': null,
    'type': 'note',
    'order': 0,
    'created_at': now,
    'updated_at': now,
  });
  await db.insert('block_content', {
    'id': 'c-$mine',
    'block_id': mine,
    'content': 'Written on $role',
    'created_at': now,
    'updated_at': now,
  });

  final store = AttachmentStore(dir);
  const image = 'attachments/peer-image/picture.bin';
  final picture = List<int>.generate(600 * 1024, (i) => (i * 31) % 251);
  if (role == 'host') {
    await db.insert('block', {
      'id': 'image-host',
      'parent_id': mine,
      'type': 'image',
      'order': 1,
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('block_content', {
      'id': 'c-image-host',
      'block_id': 'image-host',
      'content': image,
      'created_at': now,
      'updated_at': now,
    });
    final file = File(store.resolve(image));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(picture);
  }

  final service = SyncService(
    attachments: store,
    database: () async => db,
    keys: MemoryKeyStore(),
    discovery: BonsoirNetworkDiscovery(),
    recoveredTitle: () => 'Recovered',
    deviceName: () => 'peer $role',
  );
  service.incomingPairings.listen((pairing) async {
    stdout.writeln('[$role] asked to pair, code ${pairing.code}');
    stdout.writeln('[$role] paired: ${await pairing.answer(true)}');
  });
  await service.openPairing();
  if (service.error != null) {
    stdout.writeln('[$role] cannot start: ${service.error}');
    return 1;
  }
  stdout.writeln('[$role] device ${service.identity!.id} listening');

  if (role == 'join') {
    while (service.found.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final device = service.found.values.first;
    stdout.writeln(
      '[$role] found ${device.id} at ${device.addresses} port ${device.port}',
    );
    final pairing = await service.pair(device);
    stdout.writeln('[$role] code ${pairing.code}');
    stdout.writeln('[$role] paired: ${await pairing.answer(true)}');
  }

  while ((await db.query(
    'block',
    where: 'id = ?',
    whereArgs: [theirs],
  )).isEmpty) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  stdout.writeln('[$role] has the other device\'s note');
  if (role == 'join') {
    final file = File(store.resolve(image));
    while (!file.existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final same = listEquals(await file.readAsBytes(), picture);
    stdout.writeln('[$role] has the image, same bytes: $same');
    if (!same) return 1;
  }
  // Stay a moment for the other side's session to end.
  await Future<void>.delayed(const Duration(seconds: 3));
  final peers = await db.query('sync_peer');
  stdout.writeln(
    '[$role] peers: ${peers.map((r) => '${r['name']} last_sync=${r['last_sync']} error=${r['last_error']}').join('; ')}',
  );
  await service.stop();
  return 0;
}
