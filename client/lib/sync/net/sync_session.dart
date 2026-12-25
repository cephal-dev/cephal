import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/attachment_files.dart';

import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/sync/sync_recorder.dart';

/// What a session did.
class SessionResult {
  SessionResult({required this.peerVector});

  /// What the other device knows now: its vector at `hello`, and all this
  /// device sent.
  /// The data level of the other device (sync design §7.7); null when it
  /// did not say.
  int? peerLevel;

  VersionVector peerVector;
  int sent = 0;
  int received = 0;
  final changedNotes = <String>{};

  /// Attachment files received whole, files the other device did not have
  /// either, and files whose hash did not match (asked for again next
  /// time).
  int filesReceived = 0;
  int filesUnavailable = 0;
  int filesFailed = 0;
  int filesSent = 0;
}

/// One sync session over an open channel (sync design §7.4), the same on
/// both sides: `hello` with the version vector, then what the other lacks
/// in batches, each applied in one transaction, then `done`. Both
/// directions run at once.
///
/// Then the attachment files (§7.6): each device asks for the files of its
/// image and PDF blocks it lacks, one at a time, in chunks, resumed from
/// what an earlier session left. One device asks while the other answers,
/// then the other way round: the one with the smaller replica id asks
/// first.
class SyncSession {
  SyncSession(
    this.channel,
    this.applier, {
    required this.recoveredTitle,
    AttachmentStore? attachments,
    this.batchSize = 500,
  }) : attachments = attachments ?? AttachmentStore.instance;

  final SecureChannel channel;
  final SyncApplier applier;

  /// Where the files are.
  final AttachmentStore attachments;

  /// The title of the note that gathers orphan blocks (§5.3).
  final String recoveredTitle;
  final int batchSize;

  /// 2: with the attachment files.
  // 3: a block's parent can be a block (nested blocks, FR-3.28): an older
  // device would not show them, so it is refused (nesting design §8.2).
  // 4: lists of to-dos (`todoList` blocks, FR-3.32), a type an older device
  // cannot read.
  // 5: tables (`table` blocks, FR-3.24), another type an older device
  // cannot read.
  // 6: a recording or a link in a note holds its derived text.
  // 7: devices of different versions sync (sync design §7.7): the data
  // level (`SyncModel.level`) goes up instead of the protocol, the content
  // kind travels with each block, `hello` says the oldest format spoken,
  // the data level and the highest level heard of.
  static const protocol = 7;

  /// The oldest message format this version still speaks. A version that
  /// brings a new format keeps speaking the ones before (§7.7).
  static const oldestProtocol = 7;

  /// The newest message format both this device and the one that sent
  /// [hello] speak, or null when they share none: one must be updated
  /// (sync design §7.7).
  static int? agreedProtocol(Hello hello) {
    final agreed = min(protocol, hello.protocol);
    return agreed < max(oldestProtocol, hello.oldest) ? null : agreed;
  }

  /// Called after each batch received is applied: tests cut a session
  /// there.
  @visibleForTesting
  static void Function(int batch)? onBatchApplied;

  /// Runs the session. One that fails tells the other device, so that it
  /// does not wait for what will not come.
  Future<SessionResult> run() async {
    try {
      return await _run();
    } catch (e) {
      if (e is! _PeerStopped && !_told) {
        try {
          await channel
              .send(Wire.error('$e'))
              .timeout(const Duration(seconds: 5));
        } catch (_) {
          // The connection is gone: the other device sees that.
        }
      }
      rethrow;
    }
  }

  /// Whether this side already sent `error`.
  bool _told = false;

  Future<void> _refuse(String message) async {
    _told = true;
    await channel.send(Wire.error(message));
    throw ChannelException(message);
  }

  Future<SessionResult> _run() async {
    final replica = await SyncRecorder.of(applier.db).replicaId();
    if (replica == null) throw StateError('sync is off');
    final mine = await applier.vector();
    await channel.send(
      Wire.hello(
        Hello(
          protocol: protocol,
          oldest: oldestProtocol,
          replica: replica,
          vector: mine,
          level: SyncModel.level,
          seen: await SyncModel.seen(applier.db),
        ),
      ),
    );
    final first = Wire.read(await channel.receive());
    if (first is WireError) throw _PeerStopped(first.message);
    if (first is! Hello) throw const ChannelException('expected hello');
    if (agreedProtocol(first) == null) {
      await _refuse('protocol ${first.protocol}');
    }
    // A newer version heard of, from this device or through it (§7.7).
    if (first.level case final level?) {
      await SyncModel.hear(
        applier.db,
        ModelSeen(level, DateTime.now().millisecondsSinceEpoch),
      );
    }
    if (first.seen case final seen?) await SyncModel.hear(applier.db, seen);
    if (first.replica == replica) {
      // A copy of this database (a restored backup on a second device
      // gets a new replica id, §8.3, so this is not that).
      await _refuse('same replica');
    }

    final result = SessionResult(peerVector: first.vector)
      ..peerLevel = first.level;
    final sending = _send(first.vector, result);
    var batches = 0;
    try {
      while (true) {
        final message = Wire.read(await channel.receive());
        if (message == null) break;
        if (message is WireError) throw _PeerStopped(message.message);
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

    final files = AttachmentFiles(applier.db, attachments);
    if (replica.compareTo(first.replica) < 0) {
      await _fetch(files, result);
      await _serve(files, result);
    } else {
      await _serve(files, result);
      await _fetch(files, result);
    }
    return result;
  }

  Future<Object?> _next() async {
    final message = Wire.read(await channel.receive());
    if (message is WireError) throw _PeerStopped(message.message);
    return message;
  }

  /// Asks for each file this device lacks, then says it is done.
  Future<void> _fetch(AttachmentFiles files, SessionResult result) async {
    for (final reference in await files.missing()) {
      final offset = await files.received(reference);
      await channel.send(Wire.fileGet(reference, offset));
      final header = await _next();
      if (header is! FileHeader || header.reference != reference) {
        throw const ChannelException('expected a file header');
      }
      final meta = header.meta;
      if (meta == null) {
        result.filesUnavailable++;
        continue;
      }
      final out = await files.openPartial(reference, offset);
      try {
        var at = offset;
        while (at < meta.size) {
          final chunk = await _next();
          if (chunk is! FileChunk ||
              chunk.data.isEmpty ||
              at + chunk.data.length > meta.size) {
            throw const ChannelException('bad file chunk');
          }
          await out.writeFrom(chunk.data);
          at += chunk.data.length;
        }
      } finally {
        await out.close();
      }
      if (await files.complete(reference, meta)) {
        result.filesReceived++;
      } else {
        result.filesFailed++;
      }
    }
    await channel.send(Wire.filesDone());
  }

  /// Sends the files the other device asks for, until it is done.
  Future<void> _serve(AttachmentFiles files, SessionResult result) async {
    while (true) {
      final message = await _next();
      if (message is FilesDone) return;
      if (message is! FileGet) {
        throw const ChannelException('expected a file request');
      }
      final meta = await files.meta(message.reference);
      await channel.send(Wire.fileHeader(message.reference, meta));
      if (meta == null || message.offset >= meta.size) continue;
      var at = message.offset;
      await for (final chunk in files.read(message.reference, at)) {
        final room = meta.size - at;
        if (room <= 0) break;
        final data =
            chunk.length > room ? Uint8List.sublistView(chunk, 0, room) : chunk;
        await channel.send(Wire.fileChunk(data));
        at += data.length;
      }
      if (at != meta.size) {
        // The file got shorter while it was read.
        await _refuse('file changed');
      }
      result.filesSent++;
    }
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

/// The other device sent `error`: nothing to tell it back.
class _PeerStopped extends ChannelException {
  const _PeerStopped(super.message);
}
