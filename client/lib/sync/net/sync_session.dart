import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_recorder.dart';

/// What a session did.
class SessionResult {
  SessionResult({required this.peerVector});

  /// What the other device knows now: its vector at `hello`, and all this
  /// device sent.
  VersionVector peerVector;
  int sent = 0;
  int received = 0;
  final changedNotes = <String>{};
}

/// One sync session over an open channel (sync design §7.4), the same on
/// both sides: `hello` with the version vector, then what the other lacks
/// in batches, each applied in one transaction, then `done`. Both
/// directions run at once.
class SyncSession {
  SyncSession(
    this.channel,
    this.applier, {
    required this.recoveredTitle,
    this.batchSize = 500,
  });

  final SecureChannel channel;
  final SyncApplier applier;

  /// The title of the note that gathers orphan blocks (§5.3).
  final String recoveredTitle;
  final int batchSize;

  static const protocol = 1;

  /// Called after each batch received is applied: tests cut a session
  /// there.
  @visibleForTesting
  static void Function(int batch)? onBatchApplied;

  Future<SessionResult> run() async {
    final replica = await SyncRecorder.of(applier.db).replicaId();
    if (replica == null) throw StateError('sync is off');
    final mine = await applier.vector();
    await channel.send(
      Wire.hello(Hello(protocol: protocol, replica: replica, vector: mine)),
    );
    final first = Wire.read(await channel.receive());
    if (first is WireError) throw ChannelException(first.message);
    if (first is! Hello) throw const ChannelException('expected hello');
    if (first.protocol != protocol) {
      await channel.send(Wire.error('protocol ${first.protocol}'));
      throw ChannelException('protocol ${first.protocol}');
    }
    if (first.replica == replica) {
      // A copy of this database (a restored backup on a second device
      // gets a new replica id, §8.3, so this is not that).
      await channel.send(Wire.error('same replica'));
      throw const ChannelException('same replica');
    }

    final result = SessionResult(peerVector: first.vector);
    final sending = _send(first.vector, result);
    var batches = 0;
    try {
      while (true) {
        final message = Wire.read(await channel.receive());
        if (message == null) break;
        if (message is WireError) throw ChannelException(message.message);
        if (message is! SyncChanges) {
          throw const ChannelException('unexpected message');
        }
        final applied = await applier.apply(message);
        result.received += message.length;
        result.changedNotes.addAll(applied.changed);
        onBatchApplied?.call(++batches);
      }
    } catch (e) {
      // Whatever the sender does now, the session failed.
      unawaited(sending.catchError((_) => const <String, String>{}));
      rethrow;
    }
    final sent = await sending;
    result.peerVector = mergeVectors(first.vector, sent);
    await applier.repairOrphans(recoveredTitle: recoveredTitle);
    return result;
  }

  Future<VersionVector> _send(VersionVector peer, SessionResult result) async {
    final changes = await applier.changesFor(peer);
    for (final batch in Wire.batches(changes, size: batchSize)) {
      await channel.send(Wire.changes(batch));
      result.sent += batch.length;
    }
    await channel.send(Wire.done());
    return changes.vector;
  }
}
