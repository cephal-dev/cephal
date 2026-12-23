import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// The transport (sync design §7.2 to §7.4) over real sockets on this
/// machine: pairing, refusals, and sessions between two databases.
late Directory tmp;
late Replica a;
late Replica b;

/// A connection from a client socket to a server socket on loopback.
Future<(Socket, Socket)> _pair() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = server.first;
  final client = await Socket.connect(
    InternetAddress.loopbackIPv4,
    server.port,
  );
  final other = await accepted;
  await server.close();
  return (client, other);
}

const _infoA = DeviceInfo(name: 'computer', platform: 'linux');
const _infoB = DeviceInfo(name: 'phone', platform: 'android');

/// A sync channel between [a] (connecting) and [b] (answering).
Future<(SecureChannel, SecureChannel)> _syncChannels(
  DeviceIdentity idA,
  DeviceIdentity idB,
) async {
  final (ca, cb) = await _pair();
  final accepted = SecureChannel.accept(
    cb,
    staticKey: idB.keyPair,
    knownKey: (k) async => deviceIdOf(k) == idA.id,
  );
  final channelA = await SecureChannel.connect(
    ca,
    mode: ChannelMode.sync,
    staticKey: idA.keyPair,
    remoteStatic: idB.publicKey,
  );
  return (channelA, await accepted);
}

Future<(SessionResult, SessionResult)> _session(
  DeviceIdentity idA,
  DeviceIdentity idB, {
  int batchSize = 500,
}) async {
  final (ca, cb) = await _syncChannels(idA, idB);
  try {
    final results = await Future.wait([
      SyncSession(
        ca,
        a.applier,
        recoveredTitle: 'Recovered',
        batchSize: batchSize,
      ).run(),
      SyncSession(
        cb,
        b.applier,
        recoveredTitle: 'Recovered',
        batchSize: batchSize,
      ).run(),
    ]);
    return (results[0], results[1]);
  } finally {
    await ca.close();
    await cb.close();
  }
}

void main() {
  sqfliteFfiInit();
  late DeviceIdentity idA;
  late DeviceIdentity idB;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_session_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
    idA = await DeviceIdentity.load(MemoryKeyStore());
    idB = await DeviceIdentity.load(MemoryKeyStore());
  });

  tearDown(() async {
    SyncSession.onBatchApplied = null;
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('a device keeps its key', () async {
    final store = MemoryKeyStore();
    final first = await DeviceIdentity.load(store);
    final again = await DeviceIdentity.load(store);
    expect(again.publicKey, first.publicKey);
    expect(first.id, hasLength(16));
  });

  test('pairing shows the same code on both devices, and each learns the '
      'other\'s key and name', () async {
    final (ca, cb) = await _pair();
    final accepted = SecureChannel.accept(
      cb,
      staticKey: idB.keyPair,
      knownKey: (_) async => false,
      pairingInfo: _infoB,
    );
    final channelA = await SecureChannel.connect(
      ca,
      mode: ChannelMode.pair,
      staticKey: idA.keyPair,
      info: _infoA,
    );
    final channelB = await accepted;
    expect(
      pairingCode(channelA.handshakeHash),
      pairingCode(channelB.handshakeHash),
    );
    expect(pairingCode(channelA.handshakeHash), matches(RegExp(r'^\d{6}$')));
    expect(channelA.remoteStatic, idB.publicKey);
    expect(channelB.remoteStatic, idA.publicKey);
    expect(channelA.remoteInfo!.name, 'phone');
    expect(channelB.remoteInfo!.name, 'computer');

    // The replies travel encrypted.
    await channelA.send(Wire.pairReply(true));
    expect(
      (Wire.read(await channelB.receive()) as PairReply).confirmed,
      isTrue,
    );
    await channelA.close();
    await channelB.close();
  });

  test('pairing is refused while the other device does not show its '
      'pairing screen', () async {
    final (ca, cb) = await _pair();
    final accepted = SecureChannel.accept(
      cb,
      staticKey: idB.keyPair,
      knownKey: (_) async => true,
    );
    final connecting = SecureChannel.connect(
      ca,
      mode: ChannelMode.pair,
      staticKey: idA.keyPair,
      info: _infoA,
    );
    await expectLater(accepted, throwsA(isA<ChannelException>()));
    await expectLater(connecting, throwsA(isA<ChannelException>()));
  });

  test('a device not paired is refused', () async {
    final (ca, cb) = await _pair();
    final accepted = SecureChannel.accept(
      cb,
      staticKey: idB.keyPair,
      knownKey: (_) async => false,
    );
    final connecting = SecureChannel.connect(
      ca,
      mode: ChannelMode.sync,
      staticKey: idA.keyPair,
      remoteStatic: idB.publicKey,
    );
    await expectLater(accepted, throwsA(isA<ChannelException>()));
    await expectLater(connecting, throwsA(isA<ChannelException>()));
  });

  test('a device that only knows a paired key is refused', () async {
    final stranger = await DeviceIdentity.load(MemoryKeyStore());
    final (ca, cb) = await _pair();
    // b knows a; the stranger sends a's public key without its private key.
    final accepted = SecureChannel.accept(
      cb,
      staticKey: idB.keyPair,
      knownKey: (k) async => deviceIdOf(k) == idA.id,
    );
    final preamble = [
      0x43,
      0x50,
      0x48,
      0x4c,
      channelVersion,
      0x53,
      ...idA.publicKey,
    ];
    ca.add([preamble.length >> 8, preamble.length & 0xff, ...preamble]);
    // A KK first message made with the stranger's keys.
    ca.add([0, 64, ...List.filled(64, 1)]);
    // Listen before flushing: the refusal may come first (it does on Windows).
    final refused = expectLater(accepted, throwsA(isA<ChannelException>()));
    await ca.flush();
    await refused;
    ca.destroy();
    expect(stranger.id, isNot(idA.id));
  });

  test('messages longer than one frame arrive whole', () async {
    final (ca, cb) = await _syncChannels(idA, idB);
    final big = Uint8List.fromList(List.generate(300000, (i) => i % 251));
    await ca.send(big);
    await ca.send(Uint8List(0));
    expect(await cb.receive(), big);
    expect(await cb.receive(), isEmpty);
    await ca.close();
    await cb.close();
  });

  // A device that leaves while something is sent to it (a phone put away)
  // must not keep this one busy: nothing would sync until it is quit.
  for (final reset in [false, true]) {
    test('a channel whose other end is gone ends what it sends, and closes '
        '(${reset ? 'reset' : 'closed'})', () async {
      final (phone, computer) = await _pair();
      final accepted = SecureChannel.accept(
        computer,
        staticKey: idB.keyPair,
        knownKey: (_) async => true,
      );
      await SecureChannel.connect(
        phone,
        mode: ChannelMode.sync,
        staticKey: idA.keyPair,
        remoteStatic: idB.publicKey,
      );
      final channel = await accepted;
      if (reset && Platform.isLinux) {
        // SO_LINGER, on for 0 seconds: closing resets the connection.
        phone.setRawOption(
          RawSocketOption(1, 13, Uint8List.fromList([1, 0, 0, 0, 0, 0, 0, 0])),
        );
      }
      phone.destroy();

      const soon = Duration(seconds: 10);
      final sent = <Future<Object?>>[];
      for (var i = 0; i < 3; i++) {
        sent.add(
          channel
              .send(Uint8List(200000))
              .then<Object?>((_) => null, onError: (Object e) => e)
              .timeout(soon),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect((await Future.wait(sent)).last, isA<ChannelException>());
      await channel.close().timeout(soon);
    });
  }

  test('changes survive the wire format', () async {
    await a.note('n', 'Plan', ['one', 'two']);
    await a.block('f', 'folder', 'Projects');
    await a.recorder.enable();
    await a.db.insert('block_property', {
      'id': 'p1',
      'block_id': 'n',
      'key': 'status',
      'value': 'draft',
      'created_at': 0,
      'updated_at': 0,
    });
    await a.run(() => TrashService.instance.moveToTrash('f'));
    final changes = await a.applier.changesFor({});
    final round = Wire.read(Wire.changes(changes)) as SyncChanges;
    expect(Wire.changes(round), Wire.changes(changes));
    expect(round.tombstones, hasLength(1));
    expect(round.properties.map((p) => p.value), contains('draft'));

    await b.recorder.enable();
    await b.applier.apply(round);
    await syncAll([a, b]);
    await expectConverged([a, b]);
  });

  test('batches keep every row, a block with its properties, and the '
      'vector on the last only', () async {
    await a.note('n', 'Plan', [for (var i = 0; i < 9; i++) 'p$i']);
    await a.recorder.enable();
    for (final id in ['n-1', 'n-5']) {
      await a.db.insert('block_property', {
        'id': 'p$id',
        'block_id': id,
        'key': 'k',
        'value': id,
        'created_at': 0,
        'updated_at': 0,
      });
    }
    final changes = await a.applier.changesFor({});
    final batches = Wire.batches(changes, size: 3);
    expect(batches.length, greaterThan(2));
    expect(batches.expand((x) => x.blocks).length, changes.blocks.length);
    expect(
      batches.expand((x) => x.properties).length,
      changes.properties.length,
    );
    for (final batch in batches) {
      final ids = batch.blocks.map((x) => x.id).toSet();
      expect(batch.properties.every((p) => ids.contains(p.blockId)), isTrue);
    }
    expect(batches.last.vector, changes.vector);
    expect(
      batches.take(batches.length - 1).every((x) => x.vector.isEmpty),
      isTrue,
    );
    expect(
      Wire.batches(SyncChanges(replica: 'r', vector: {'r': 'x'})),
      hasLength(1),
    );
  });

  test('a session over the network brings two devices to the same '
      'workspace, both ways at once', () async {
    await a.note('n', 'From the computer', ['one', 'two', 'three']);
    await b.note('m', 'From the phone', ['four']);
    await a.recorder.enable();
    await b.recorder.enable();
    final (ra, rb) = await _session(idA, idB, batchSize: 2);
    expect(await b.text('n-2'), 'two');
    expect(await a.text('m-1'), 'four');
    expect(ra.sent, greaterThan(0));
    expect(rb.received, ra.sent);
    expect(ra.peerVector, await b.applier.vector());
    await expectConverged([a, b]);

    // Nothing new: the next session sends nothing.
    final (again, _) = await _session(idA, idB);
    expect(again.sent, 0);
    expect(again.received, 0);
  });

  test('a newer version heard of travels through a session, even through '
      'a device that never met it (sync design §7.7)', () async {
    await a.recorder.enable();
    await b.recorder.enable();
    final newer = ModelSeen(SyncModel.current + 1, 123456);
    await SyncModel.hear(b.db, newer);
    expect(await SyncModel.seen(a.db), isNot(newer));
    await _session(idA, idB);
    expect(await SyncModel.seen(a.db), newer);
  });

  test('a session cut after a batch resumes and ends the same', () async {
    await a.note('n', 'Plan', [for (var i = 0; i < 12; i++) 'line $i']);
    await a.recorder.enable();
    await b.recorder.enable();
    SyncSession.onBatchApplied = (batch) {
      if (batch == 2) throw const ChannelException('cut');
    };
    await expectLater(_session(idA, idB, batchSize: 3), throwsA(anything));
    SyncSession.onBatchApplied = null;
    // Part of it is there, applied whole.
    expect(await b.exists('n'), isTrue);

    await a.setText('n-3', 'line 2, edited meanwhile');
    await _session(idA, idB, batchSize: 3);
    expect(await b.text('n-3'), 'line 2, edited meanwhile');
    await syncAll([a, b]);
    await expectConverged([a, b]);
  });
}
