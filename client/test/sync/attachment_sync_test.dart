import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/attachment_files.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// Attachment files across a sync session (sync design §7.6): asked for by
/// the device that lacks them, in chunks, resumed, checked by SHA-256.
late Directory tmp;
late Replica a;
late Replica b;
late AttachmentStore filesA;
late AttachmentStore filesB;
late DeviceIdentity idA;
late DeviceIdentity idB;

Future<(SecureChannel, SecureChannel)> _channels() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = server.first;
  final client = await Socket.connect(
    InternetAddress.loopbackIPv4,
    server.port,
  );
  final other = await accepted;
  await server.close();
  final answering = SecureChannel.accept(
    other,
    staticKey: idB.keyPair,
    knownKey: (k) async => deviceIdOf(k) == idA.id,
  );
  final connecting = await SecureChannel.connect(
    client,
    mode: ChannelMode.sync,
    staticKey: idA.keyPair,
    remoteStatic: idB.publicKey,
  );
  return (connecting, await answering);
}

Future<(SessionResult, SessionResult)> _session() async {
  final (ca, cb) = await _channels();
  try {
    final results = await Future.wait([
      SyncSession(
        ca,
        a.applier,
        recoveredTitle: 'Recovered',
        attachments: filesA,
      ).run(),
      SyncSession(
        cb,
        b.applier,
        recoveredTitle: 'Recovered',
        attachments: filesB,
      ).run(),
    ]);
    return (results[0], results[1]);
  } finally {
    await ca.close();
    await cb.close();
  }
}

Uint8List _bytes(int length, [int seed = 1]) {
  final random = Random(seed);
  return Uint8List.fromList([
    for (var i = 0; i < length; i++) random.nextInt(256),
  ]);
}

/// A note with an image block on [r], and the image's file in [store].
Future<String> _noteWithImage(
  Replica r,
  AttachmentStore store,
  Uint8List data, {
  String id = 'n',
  String name = 'photo.png',
}) async {
  final reference = 'attachments/$id-file/$name';
  await r.note(id, 'Trip $id', ['the beach']);
  await r.block('$id-img', 'image', reference, parentId: id, order: 5);
  final file = File(store.resolve(reference));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data);
  return reference;
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_attachments_');
    filesA = AttachmentStore(p.join(tmp.path, 'files-a'));
    filesB = AttachmentStore(p.join(tmp.path, 'files-b'));
    AttachmentStore.instance = filesA;
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
    idA = await DeviceIdentity.load(MemoryKeyStore());
    idB = await DeviceIdentity.load(MemoryKeyStore());
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test(
    'an image comes with its note, larger than a chunk, both ways',
    () async {
      final photo = _bytes(AttachmentFiles.chunkSize * 2 + 1234);
      final scan = _bytes(5000, 2);
      final onA = await _noteWithImage(a, filesA, photo);
      final onB = await _noteWithImage(b, filesB, scan, id: 'm', name: 's.png');
      await a.recorder.enable();
      await b.recorder.enable();
      final arrived = <String>[];
      final listening = AttachmentStore.arrived.listen(arrived.add);

      final (ra, rb) = await _session();
      await listening.cancel();
      expect(await File(filesB.resolve(onA)).readAsBytes(), photo);
      expect(await File(filesA.resolve(onB)).readAsBytes(), scan);
      expect(ra.filesReceived, 1);
      expect(rb.filesReceived, 1);
      expect(ra.filesSent, 1);
      expect(arrived, unorderedEquals([onA, onB]));
      // No partial file is left, and the hash is known for next time.
      expect(
        Directory(
          p.join(filesB.baseDir, AttachmentFiles.partialFolder),
        ).listSync(),
        isEmpty,
      );
      expect(await b.count('attachment_meta', "reference = '$onA'"), 1);

      // Nothing is missing now: nothing is asked for again.
      final (again, _) = await _session();
      expect(again.filesReceived, 0);
      expect(again.filesSent, 0);
    },
  );

  test('a file the other device lacks too is skipped, then fetched once it '
      'is there', () async {
    final data = _bytes(3000);
    final reference = await _noteWithImage(a, filesA, data);
    await File(filesA.resolve(reference)).delete();
    await a.recorder.enable();
    await b.recorder.enable();

    final (_, rb) = await _session();
    expect(rb.filesUnavailable, 1);
    expect(filesB.has(reference), isFalse);

    await File(filesA.resolve(reference)).writeAsBytes(data);
    final (_, again) = await _session();
    expect(again.filesReceived, 1);
    expect(await File(filesB.resolve(reference)).readAsBytes(), data);
  });

  test('a transfer cut midway resumes from what arrived', () async {
    final data = _bytes(AttachmentFiles.chunkSize * 3);
    final reference = await _noteWithImage(a, filesA, data);
    await a.recorder.enable();
    await b.recorder.enable();
    // An earlier session got the first chunk and a half.
    final partial = AttachmentFiles(b.db, filesB).partial(reference);
    await partial.parent.create(recursive: true);
    final kept = AttachmentFiles.chunkSize * 3 ~/ 2;
    await partial.writeAsBytes(data.sublist(0, kept));

    final (ra, rb) = await _session();
    expect(rb.filesReceived, 1);
    expect(ra.filesSent, 1);
    expect(await File(filesB.resolve(reference)).readAsBytes(), data);
  });

  test('a file whose hash does not match is not kept, and is asked for '
      'again', () async {
    final data = _bytes(4000);
    final reference = await _noteWithImage(a, filesA, data);
    await a.recorder.enable();
    await b.recorder.enable();
    // A partial file from an earlier session, wrong.
    final partial = AttachmentFiles(b.db, filesB).partial(reference);
    await partial.parent.create(recursive: true);
    await partial.writeAsBytes(List.filled(1000, 7));

    final (_, rb) = await _session();
    expect(rb.filesFailed, 1);
    expect(filesB.has(reference), isFalse);
    expect(partial.existsSync(), isFalse);

    final (_, again) = await _session();
    expect(again.filesReceived, 1);
    expect(await File(filesB.resolve(reference)).readAsBytes(), data);
  });

  test('the file of a deleted block is not asked for', () async {
    final reference = await _noteWithImage(a, filesA, _bytes(100));
    await a.recorder.enable();
    await b.recorder.enable();
    await a.db.delete(
      'block_content',
      where: 'block_id = ?',
      whereArgs: ['n-img'],
    );
    await a.db.delete('block', where: 'id = ?', whereArgs: ['n-img']);

    final (_, rb) = await _session();
    expect(await b.exists('n'), isTrue);
    expect(await b.exists('n-img'), isFalse);
    expect(rb.filesReceived + rb.filesUnavailable, 0);
    expect(filesB.has(reference), isFalse);
  });

  test('only safe references of the workspace are served or written', () async {
    await _noteWithImage(a, filesA, _bytes(100));
    final files = AttachmentFiles(a.db, filesA);
    // A file of the store that no block uses.
    final stray = File(filesA.resolve('attachments/x/stray.png'));
    await stray.parent.create(recursive: true);
    await stray.writeAsBytes([1, 2, 3]);
    expect(await files.meta('attachments/x/stray.png'), isNull);
    expect(await files.meta('attachments/n-file/photo.png'), isNotNull);

    for (final bad in [
      'attachments/../../a.db',
      'attachments/x/../y',
      'attachments/x',
      'attachments//y',
      'other/x/y',
      'attachments/x/y/z',
      r'attachments/x\..\y',
    ]) {
      expect(AttachmentStore.isSafeReference(bad), isFalse, reason: bad);
    }
    // A block from another device with such a reference is never fetched.
    await a.block(
      'evil',
      'image',
      'attachments/../../outside.png',
      parentId: 'n',
      order: 9,
    );
    expect(await files.missing(), isEmpty);
  });

  testWidgets('an image waiting for sync shows a placeholder, then the '
      'picture once its file arrives', (tester) async {
    const reference = 'attachments/w/pic.png';
    AttachmentPresence.syncOn = () => true;
    addTearDown(() => AttachmentPresence.syncOn = null);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AttachmentPresence(
            reference: reference,
            builder:
                (context, state) =>
                    state == AttachmentState.waiting
                        ? const WaitingForSync()
                        : Text('state $state'),
          ),
        ),
      ),
    );
    expect(find.text('Waiting for sync'), findsOneWidget);

    await tester.runAsync(() async {
      final file = File(filesA.resolve(reference));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([1]);
    });
    AttachmentStore.notifyArrived(reference);
    await tester.pump();
    expect(find.text('state ${AttachmentState.here}'), findsOneWidget);

    AttachmentPresence.syncOn = () => false;
    expect(
      AttachmentPresence.stateOf('attachments/w/gone.png'),
      AttachmentState.missing,
    );
  });
}
