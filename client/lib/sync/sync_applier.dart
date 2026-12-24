import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/fugue_text.dart';
import 'package:Cephal/sync/stamp.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// [attachmentTypes] by name, as the rows hold them.
final _attachmentTypeNames = {for (final t in attachmentTypes) t.name};

/// Emitted after remote changes were applied: open editors and the home list
/// reload what they show (sync design §7.5).
class RemoteChanges {
  const RemoteChanges({this.changed = const {}, this.deleted = const {}});

  /// Notes and folders whose content or children changed.
  final Set<String> changed;

  /// Blocks that no longer exist.
  final Set<String> deleted;

  bool get isEmpty => changed.isEmpty && deleted.isEmpty;
}

class SyncEvents {
  SyncEvents._();

  static final _controller = StreamController<RemoteChanges>.broadcast();

  static Stream<RemoteChanges> get stream => _controller.stream;

  /// Something of the vault came (FR-11.17): it is in no note.
  static Stream<void> get vault => _vault.stream;
  static final _vault = StreamController<void>.broadcast();

  /// The vault changed under its reader: a sync, a backup restored.
  static void vaultChanged() => _vault.add(null);

  static void emit(RemoteChanges event) {
    if (!event.isEmpty) _controller.add(event);
  }
}

/// What [SyncApplier.apply] did.
class ApplyResult {
  ApplyResult();

  /// Notes and folders that changed, blocks deleted.
  final changed = <String>{};
  final deleted = <String>{};

  /// Deletes refused because of a concurrent edit (§5.2).
  final refused = <String>{};

  /// Records that could not be read (a bad CRDT state): skipped, the rest is
  /// applied.
  final errors = <String>[];
}

/// Applies the changes of another replica (sync design §5, §7.5).
///
/// Everything happens in one transaction: local writes not recorded yet are
/// flushed first, so they are stamped before the remote ones; then blocks,
/// properties and tombstones are merged with the rules of §5; then the
/// merged state is fixed where it must be (note titles, duplicate titles,
/// system folders, cycles), and those fixes are flushed as local changes.
/// The live tables and what the recorder holds stay equal, so the remote
/// writes get no new stamp.
///
/// One applier per database: [of]. Sync must be on.
class SyncApplier {
  SyncApplier._(this.db);

  static final _appliers = Expando<SyncApplier>();

  static SyncApplier of(Database db) => _appliers[db] ??= SyncApplier._(db);

  final Database db;

  SyncRecorder get _recorder => SyncRecorder.of(db);

  static const _chunk = BlockContentDatabase.maxParameters;

  /// The missing parent of a block taken out of a nesting cycle, which
  /// [repairOrphans] then moves into a recovered note (nesting design §8.3).
  static const cycleParent = _Merge.cycleParent;

  /// Time of each phase of [apply], for benchmarks.
  @visibleForTesting
  static void Function(String phase, Duration took)? onPhase;

  static const _homeTypes = {
    'note',
    'folder',
    'webbookmark',
    'image',
    'document',
    'file',
  };

  /// The version vector of this replica, after recording local writes.
  Future<VersionVector> vector() => _recorder.exclusive(
    () => db.transaction((txn) async {
      await _recorder.flushIn(txn);
      return {
        for (final r in await txn.query('sync_vv'))
          r['replica'] as String: r['stamp'] as String,
      };
    }),
  );

  /// What a replica whose version vector is [peer] lacks, after recording
  /// local writes.
  Future<SyncChanges> changesFor(VersionVector peer) => _recorder.exclusive(
    () => db.transaction((txn) async {
      await _recorder.flushIn(txn);
      return SyncChanges.collect(txn, peer);
    }),
  );

  /// Applies [changes]. When they are all the sender had that this replica
  /// lacked ([SyncChanges.collect] with this replica's vector), this replica
  /// then knows everything the sender's vector covers.
  Future<ApplyResult> apply(SyncChanges changes) async {
    final result = ApplyResult();
    try {
      await _recorder.exclusive(
        () => db.transaction(
          (txn) => _Merge(txn, _recorder, result).run(changes),
        ),
      );
    } catch (_) {
      // The transaction rolled back; the clock in memory may be ahead of it.
      _recorder.forgetClock();
      rethrow;
    }
    _announce(result);
    if (changes.blocks.any((b) => BlockType.parse(b.type).isVault) ||
        changes.tombstones.any((t) => BlockType.parse(t.block?.type).isVault)) {
      SyncEvents.vaultChanged();
    }
    return result;
  }

  /// Blocks whose parent does not exist (§5.3): after a session, any left go
  /// to the Inbox (notes, folders, files at home) or to a note of their own
  /// in the Inbox titled [recoveredTitle] (blocks of a note). Returns how
  /// many blocks were moved.
  Future<int> repairOrphans({required String recoveredTitle}) async {
    final result = ApplyResult();
    final moved = await _recorder.exclusive(
      () => db.transaction((txn) async {
        await _recorder.flushIn(txn);
        final orphans = await txn.rawQuery('''
          SELECT b.id, b.type, b.parent_id FROM block b
          LEFT JOIN block p ON p.id = b.parent_id
          WHERE b.parent_id IS NOT NULL AND p.id IS NULL
            -- A version of an item erased meanwhile: never shown in a note.
            AND b.type NOT IN ('vaultItem', 'vaultRevision', 'vaultAccess')
          ORDER BY b.parent_id, b."order", b.id
        ''');
        if (orphans.isEmpty) return 0;
        final byParent = <String, List<Map<String, Object?>>>{};
        for (final r in orphans) {
          (byParent[r['parent_id'] as String] ??= []).add(r);
        }
        final inbox = await _inbox(txn);
        result.changed.add(inbox);
        for (final MapEntry(key: parent, value: rows) in byParent.entries) {
          final inFolder = rows.any(
            (r) => r['type'] == 'note' || r['type'] == 'folder',
          );
          var target = inbox;
          if (!inFolder) {
            target = IdFactory.named('recovered:$parent');
            if (await _exists(txn, target)) {
              target = IdFactory.generate();
            }
            final title = await NoteTitles.uniqueTitle(txn, recoveredTitle);
            final now = DateTime.now().millisecondsSinceEpoch;
            await _insertRow(
              txn,
              target,
              inbox,
              'note',
              await _lastOrder(txn, inbox) + 1,
              now,
              title,
            );
            await _insertRow(
              txn,
              IdFactory.named('recovered:$target:title'),
              target,
              'heading1',
              -1,
              now,
              title,
            );
            result.changed.add(target);
          }
          var order = await _lastOrder(txn, target) + 1;
          for (final r in rows) {
            await txn.update(
              'block',
              {'parent_id': target, 'order': order++},
              where: 'id = ?',
              whereArgs: [r['id']],
            );
          }
        }
        await _recorder.flushIn(txn);
        return orphans.length;
      }),
    );
    _announce(result);
    return moved;
  }

  /// After an update that knows block types the version before did not
  /// (sync design §7.7): the blocks of those types, received while they
  /// were unknown, get their search entries, tags, references and links.
  /// Returns how many blocks were indexed.
  Future<int> catchUpAfterUpdate() async {
    final types = await SyncModel.typesLearnedByUpdate(db);
    if (types.isEmpty) return 0;
    final result = ApplyResult();
    final ids = await _recorder.exclusive(
      () => db.transaction((txn) async {
        final list = types.toList();
        final ids = [
          for (final r in await txn.query(
            'block',
            columns: ['id'],
            where: 'type IN (${List.filled(list.length, '?').join(',')})',
            whereArgs: list,
          ))
            r['id'] as String,
        ];
        if (ids.isEmpty) return ids;
        final merge = _Merge(txn, _recorder, result);
        merge._reindex.addAll(ids);
        await merge._rebuildDerived(const {});
        result.changed.addAll(await merge._owningNotes(ids.toSet()));
        return ids;
      }),
    );
    _announce(result);
    return ids.length;
  }

  void _announce(ApplyResult result) {
    if (result.changed.isEmpty && result.deleted.isEmpty) return;
    SyncEvents.emit(
      RemoteChanges(changed: result.changed, deleted: result.deleted),
    );
    TaskReminders.requestResync();
    for (final id in result.changed) {
      SemanticIndex.instance.requestUpdate(noteId: id);
    }
  }

  /// The Inbox, made with its fixed id if there is none.
  static Future<String> _inbox(Transaction txn) async {
    final existing = await BlockPropertyDatabase.findBlockWith(
      txn,
      BlockPropertyDatabase.keySystem,
      'inbox',
    );
    if (existing != null) return existing;
    final id = await BlockDatabase.freeId(txn, IdFactory.system('inbox'));
    final now = DateTime.now().millisecondsSinceEpoch;
    await _insertRow(
      txn,
      id,
      null,
      'folder',
      await _lastOrder(txn, null) + 1,
      now,
      'Inbox',
    );
    await BlockPropertyDatabase.setValue(
      txn,
      id,
      BlockPropertyDatabase.keySystem,
      'inbox',
    );
    return id;
  }

  static Future<bool> _exists(DatabaseExecutor txn, String id) async =>
      (await txn.query(
        'block',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      )).isNotEmpty;

  static Future<double> _lastOrder(DatabaseExecutor txn, String? parent) async {
    final rows = await txn.rawQuery(
      parent == null
          ? 'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL'
          : 'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
      [if (parent != null) parent],
    );
    return (rows.first['m'] as num?)?.toDouble() ?? 0;
  }

  static Future<void> _insertRow(
    DatabaseExecutor txn,
    String id,
    String? parent,
    String type,
    double order,
    int now,
    String content,
  ) async {
    await txn.insert('block', {
      'id': id,
      'parent_id': parent,
      'type': type,
      'order': order,
      'created_at': now,
      'updated_at': now,
    });
    await txn.insert('block_content', {
      'id': IdFactory.generate(),
      'block_id': id,
      'content': content,
      'created_at': now,
      'updated_at': now,
    });
    await SearchIndex.set(txn, id, content);
  }
}

/// One application of remote changes, inside its transaction.
class _Merge {
  _Merge(this.txn, this.recorder, this.result);

  final Transaction txn;
  final SyncRecorder recorder;
  final ApplyResult result;

  late Hlc hlc;
  late String me;
  final now = DateTime.now().millisecondsSinceEpoch;

  /// Blocks whose text changed: their derived rows are rebuilt.
  final _reindex = <String>{};

  /// Whether a newer version of the app was heard of: the repairs that
  /// depend on what a type means are then left to it (sync design §7.7).
  var _newerAround = false;

  /// Blocks this merge put in the live tables: they have no derived rows
  /// to remove.
  final _inserted = <String>{};

  /// Notes whose title this merge wrote, search entry included.
  final _titleWritten = <String>{};

  /// Blocks that moved: where cycles are looked for.
  final _moved = <String>{};

  /// Content blocks that moved or came in: where nesting is repaired
  /// (FR-3.28, nesting design §8.3).
  final _movedContent = <String>{};

  /// Notes whose children changed: their title is worked out again.
  final _notes = <String>{};

  /// Blocks kept against a tombstone: they get a new "still exists" stamp.
  final _kept = <String>{};

  /// Writes that no read of the same phase depends on, sent in one go.
  Batch? _batch;
  Batch get _w => _batch ??= txn.batch();

  /// Inserts of the phase, by table, conflict and columns: sent as
  /// statements of many rows after the batch (one statement per row costs
  /// about 0.1 ms in sqflite, the most of a first sync).
  final _inserts =
      <(String, ConflictAlgorithm?, String), List<Map<String, Object?>>>{};

  /// Search entries of the phase, written after the inserts.
  final _searchable = <String, String>{};

  void _insert(
    String table,
    Map<String, Object?> row, {
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    final columns = row.keys.join(',');
    (_inserts[(table, conflictAlgorithm, columns)] ??= []).add(row);
  }

  /// Sends the batch, then the inserts. A phase never inserts a row that a
  /// later write of the same phase updates or deletes.
  Future<void> _commit() async {
    final batch = _batch;
    _batch = null;
    if (batch != null) await batch.commit(noResult: true);
    final inserts = {..._inserts};
    _inserts.clear();
    for (final MapEntry(key: (table, conflict, _), value: rows)
        in inserts.entries) {
      final columns = rows.first.keys.toList();
      final verb = switch (conflict) {
        ConflictAlgorithm.replace => 'INSERT OR REPLACE',
        ConflictAlgorithm.ignore => 'INSERT OR IGNORE',
        _ => 'INSERT',
      };
      final perStatement = max(1, SyncApplier._chunk ~/ columns.length);
      final names = columns.map((c) => '"$c"').join(', ');
      final marks = '(${List.filled(columns.length, '?').join(', ')})';
      for (var i = 0; i < rows.length; i += perStatement) {
        final part = rows.sublist(i, min(rows.length, i + perStatement));
        await txn.rawInsert(
          '$verb INTO $table ($names) VALUES '
          '${List.filled(part.length, marks).join(', ')}',
          [
            for (final r in part)
              for (final c in columns) r[c],
          ],
        );
      }
    }
    final searchable = {..._searchable};
    _searchable.clear();
    await SearchIndex.setAll(txn, searchable);
  }

  final _watch = Stopwatch();

  Future<void> _phase(String name, Future<void> Function() work) async {
    _watch
      ..reset()
      ..start();
    await work();
    SyncApplier.onPhase?.call(name, _watch.elapsed);
  }

  Future<void> run(SyncChanges changes) async {
    await recorder.flushIn(txn);
    hlc = await recorder.clockIn(txn);
    me = hlc.replica;
    for (final s in changes.vector.values) {
      hlc.observe(s);
    }

    await _phase('snapshots', () => _snapshotNotes(changes));
    // The kinds of the types of a newer version, before their blocks are
    // merged (sync design §7.7).
    for (final b in [
      ...changes.blocks,
      for (final t in changes.tombstones)
        if (t.block case final b?) b,
    ]) {
      if (BlockType.parse(b.type) == BlockType.unknown) {
        await SyncModel.learnKind(txn, b.type, b.kind);
      }
    }
    _newerAround = await SyncModel.newerAround(txn);
    await _phase('blocks', () => _mergeBlocks(changes.blocks));
    await _phase('blocks commit', _commit);
    await _phase('properties', () async {
      await _mergeProperties(changes.properties);
      await _commit();
    });
    await _phase('tombstones', () async {
      await _mergeTombstones(changes.tombstones);
      await _commit();
    });
    for (final id in _kept) {
      _w.update(
        'block_clock',
        {'max_stamp': hlc.tick()},
        where: 'block_id = ?',
        whereArgs: [id],
      );
    }
    await _commit();
    // A nested block's parent is a block (FR-3.28): the note above it is
    // what changed for open editors and the steps below.
    _notes.addAll(await _owningNotes(_notes));
    result.changed.addAll(_notes);
    // A note's title is derived from its first block (§5.8), not synced.
    var titles = <String, (String, String)>{};
    await _phase('titles', () async => titles = await _updateTitles());
    // Every write so far is the merge's, and left what the recorder holds
    // equal to the live tables (local writes were flushed first): nothing
    // to record. The fixes below are local changes, and are flushed.
    await txn.delete('sync_dirty');
    await txn.delete('sync_dirty_property');

    await _phase('systemFolders', () => _foldSystemFolders());
    await _phase('cycles', () => _breakCycles());
    await _phase('nesting', () => _repairNesting());
    // What a type may hold is the newest version's to repair (§7.7).
    if (!_newerAround) await _phase('tables', () => _repairTables());
    if (titles.isNotEmpty) {
      await _phase('dedupe', () => _dedupeTitles(titles));
    }
    await _phase('derived', () => _rebuildDerived(titles));

    await _phase('flush', () => recorder.flushIn(txn));
    final known = {
      for (final r in await txn.query('sync_vv'))
        r['replica'] as String: r['stamp'] as String,
    };
    for (final MapEntry(key: replica, value: stamp)
        in mergeVectors(known, changes.vector).entries) {
      if (known[replica] == stamp) continue;
      await txn.insert('sync_vv', {
        'replica': replica,
        'stamp': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await recorder.saveClockIn(txn, hlc);
  }

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  Future<Map<String, Map<String, Object?>>> _byId(
    String sql,
    Iterable<String> ids, {
    String key = 'block_id',
  }) async {
    final list = ids.toList();
    final out = <String, Map<String, Object?>>{};
    for (var i = 0; i < list.length; i += SyncApplier._chunk) {
      final chunk = list.sublist(
        i,
        (i + SyncApplier._chunk).clamp(0, list.length),
      );
      final marks = List.filled(chunk.length, '?').join(',');
      for (final r in await txn.rawQuery(
        sql.replaceAll('(?)', '($marks)'),
        chunk,
      )) {
        out[r[key] as String] = r;
      }
    }
    return out;
  }

  /// What this replica knows of blocks, live or dead (`live` tells).
  Future<Map<String, Map<String, Object?>>> _clocks(Iterable<String> ids) =>
      _byId('''
        SELECT k.*, t.state, b.id IS NOT NULL AS live FROM block_clock k
        LEFT JOIN block b ON b.id = k.block_id
        LEFT JOIN block_text t ON t.block_id = k.block_id
        WHERE k.block_id IN (?)
      ''', ids);

  Future<Map<String, Map<String, Object?>>> _tombstones(Iterable<String> ids) =>
      _byId('SELECT * FROM sync_tombstone WHERE block_id IN (?)', ids);

  static VersionVector _seen(Map<String, Object?> tombstone) =>
      (jsonDecode(tombstone['seen'] as String) as Map).cast();

  // ---------------------------------------------------------------------------
  // Version history
  // ---------------------------------------------------------------------------

  /// The notes the changes will touch keep a version first (§9).
  Future<void> _snapshotNotes(SyncChanges changes) async {
    final ids = {
      for (final b in changes.blocks) ...[
        b.id,
        if (b.parentId != null) b.parentId!,
      ],
      for (final t in changes.tombstones) t.blockId,
    };
    if (ids.isEmpty) return;
    final rows = await _byId(
      'SELECT id, parent_id, type FROM block WHERE id IN (?)',
      ids,
      key: 'id',
    );
    final parents = {
      for (final r in rows.values)
        if (r['type'] != 'note' && r['parent_id'] != null)
          r['parent_id'] as String,
    };
    final parentRows = await _byId(
      'SELECT id, type FROM block WHERE id IN (?)',
      parents,
      key: 'id',
    );
    final notes = {
      for (final r in [...rows.values, ...parentRows.values])
        if (r['type'] == 'note') r['id'] as String,
    };
    for (final note in notes) {
      await NoteVersions.instance.snapshotIfDue(
        txn,
        note,
        reason: NoteVersions.reasonBeforeSync,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Blocks (§5.1)
  // ---------------------------------------------------------------------------

  Future<void> _mergeBlocks(List<BlockChange> blocks) async {
    if (blocks.isEmpty) return;
    final ids = [for (final b in blocks) b.id];
    final clocks = await _clocks(ids);
    final tombstones = await _tombstones(ids);
    for (final remote in blocks) {
      for (final s in remote.stamps) {
        hlc.observe(s);
      }
      try {
        final local = clocks[remote.id];
        if (local == null) {
          final merged = _fromRemote(remote);
          await _insertLive(remote.id, merged);
          await _writeClock(remote.id, merged, dead: false);
          continue;
        }
        final merged = _merge(local, remote);
        if (local['live'] == 1) {
          await _updateLive(remote.id, local, merged);
          await _writeClock(remote.id, merged, dead: false);
          continue;
        }
        // Dead here. It stays dead if the device that deleted it here knew
        // every change of this copy; else it comes back, with all that is
        // known of it.
        final tombstone = tombstones[remote.id];
        final seen = tombstone == null ? null : _seen(tombstone);
        if (seen != null &&
            remote.stamps.every((s) => knownToDelete(s, seen))) {
          await _writeClock(remote.id, merged, dead: true);
          continue;
        }
        await _revive(remote.id, merged);
      } on FormatException catch (e) {
        result.errors.add('${remote.id}: $e');
      }
    }
  }

  String _textOf(Uint8List? state, String? value) =>
      state == null ? (value ?? '') : FugueText.decode(state, me).text;

  /// A block as the sender has it, for a replica that has nothing of it.
  _Block _fromRemote(BlockChange remote) {
    final kind = ContentKind.of(remote.type);
    var state = kind == ContentKind.text ? remote.text : null;
    if (kind == ContentKind.text && state == null) {
      state = FugueText.initialState(remote.value ?? '');
    }
    return _Block(
      parentId: remote.parentId,
      order: remote.order,
      type: remote.type,
      createdAt: remote.createdAt,
      positionStamp: remote.positionStamp,
      typeStamp: remote.typeStamp,
      contentStamp: remote.contentStamp,
      maxStamp: remote.maxStamp,
      state: state,
      content: switch (kind) {
        // The sender's text is its state's text (the recorder keeps them
        // equal): no need to decode the state.
        ContentKind.text =>
          remote.text != null && remote.value != null
              ? remote.value!
              : _textOf(state, null),
        ContentKind.value => remote.value ?? _textOf(remote.text, null),
        // A note's title as the sender has it; worked out again after.
        ContentKind.none => remote.value ?? '',
      },
    );
  }

  /// [local] (a `block_clock` row with its text state) merged with
  /// [remote]: each register goes to the larger stamp, texts merge.
  _Block _merge(Map<String, Object?> local, BlockChange remote) {
    final localKind = ContentKind.of(local['type'] as String);
    final localState = local['state'] as Uint8List?;
    final localContent = switch (localKind) {
      ContentKind.text => _textOf(localState, null),
      ContentKind.value => (local['value'] as String?) ?? '',
      ContentKind.none => '',
    };

    var parentId = local['parent_id'] as String?;
    var order = (local['ord'] as num).toDouble();
    var positionStamp = local['position_stamp'] as String;
    if (remote.positionStamp.compareTo(positionStamp) > 0) {
      parentId = remote.parentId;
      order = remote.order;
      positionStamp = remote.positionStamp;
    }
    var type = local['type'] as String;
    var typeStamp = local['type_stamp'] as String;
    if (remote.typeStamp.compareTo(typeStamp) > 0) {
      type = remote.type;
      typeStamp = remote.typeStamp;
    }
    final localContentStamp = local['content_stamp'] as String;
    final remoteNewer = remote.contentStamp.compareTo(localContentStamp) > 0;
    var contentStamp = remoteNewer ? remote.contentStamp : localContentStamp;
    final kind = ContentKind.of(type);

    Uint8List? state;
    String content;
    switch (kind) {
      case ContentKind.text:
        final remoteState = remote.text;
        if (localState == null && remoteState == null) {
          content = remoteNewer ? (remote.value ?? '') : localContent;
          state = FugueText.initialState(content);
        } else if (localState == null || remoteState == null) {
          state = localState ?? remoteState;
          content = _textOf(state, null);
        } else {
          final crdt = FugueText.decode(localState, me)..merge(remoteState);
          state = crdt.encode();
          content = crdt.text;
          // A content stamp names one state of the text: a peer that has
          // the stamp has that state. The union of two states is a third
          // one, and gets a stamp of its own, or a peer that has either
          // stamp would never get the other half.
          if (_sameBytes(state, localState)) {
            if (!_sameBytes(state, remoteState)) {
              contentStamp = localContentStamp;
            }
          } else if (_sameBytes(state, remoteState)) {
            contentStamp = remote.contentStamp;
          } else {
            contentStamp = hlc.tick();
          }
        }
      case ContentKind.value:
        content =
            remoteNewer
                ? (remote.value ?? _textOf(remote.text, null))
                : localContent;
      case ContentKind.none:
        content = '';
    }

    final maxStamp = [
      local['max_stamp'] as String,
      remote.maxStamp,
      positionStamp,
      typeStamp,
      contentStamp,
    ].reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    final localCreated = (local['created_at'] as int?) ?? 0;
    return _Block(
      parentId: parentId,
      order: order,
      type: type,
      createdAt:
          localCreated == 0
              ? remote.createdAt
              : remote.createdAt == 0
              ? localCreated
              : min(localCreated, remote.createdAt),
      positionStamp: positionStamp,
      typeStamp: typeStamp,
      contentStamp: contentStamp,
      maxStamp: maxStamp,
      state: kind == ContentKind.text ? state : null,
      content: content,
    );
  }

  /// What this replica knows of a block: `block_clock` and `block_text`.
  Future<void> _writeClock(String id, _Block b, {required bool dead}) async {
    final kind = ContentKind.of(b.type);
    _insert('block_clock', {
      'block_id': id,
      'parent_id': b.parentId,
      'ord': b.order,
      'type': b.type,
      'value': kind == ContentKind.value ? b.content : null,
      'position_stamp': b.positionStamp,
      'type_stamp': b.typeStamp,
      'content_stamp': b.contentStamp,
      'max_stamp': b.maxStamp,
      'dead': dead ? 1 : 0,
      'created_at': b.createdAt,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (b.state != null) {
      _insert('block_text', {
        'block_id': id,
        'state': b.state,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      _w.delete('block_text', where: 'block_id = ?', whereArgs: [id]);
    }
  }

  /// A block that was not live here: its rows in the live tables.
  Future<void> _insertLive(String id, _Block b) async {
    _insert('block', {
      'id': id,
      'parent_id': b.parentId,
      'type': b.type,
      'order': b.order,
      'created_at': b.createdAt,
      'updated_at': now,
    });
    _insert('block_content', {
      'id': IdFactory.generate(),
      'block_id': id,
      'content': b.content,
      'created_at': b.createdAt,
      'updated_at': now,
    });
    _reindex.add(id);
    _inserted.add(id);
    if (b.type != 'note' && b.type != 'folder') _movedContent.add(id);
    if (b.type == 'note' || b.type == 'folder') {
      // Notes and folders make the cycles of folders; content blocks, those
      // of nesting (_repairNesting).
      _moved.add(id);
      _notes.add(id);
      result.changed.add(id);
    }
    if (b.parentId != null) _notes.add(b.parentId!);
  }

  /// A live block whose registers changed from [local] to [b].
  Future<void> _updateLive(
    String id,
    Map<String, Object?> local,
    _Block b,
  ) async {
    final localKind = ContentKind.of(local['type'] as String);
    final localContent = switch (localKind) {
      ContentKind.text => _textOf(local['state'] as Uint8List?, null),
      ContentKind.value => (local['value'] as String?) ?? '',
      ContentKind.none => '',
    };
    final moved =
        b.parentId != local['parent_id'] ||
        b.order != (local['ord'] as num).toDouble();
    final retyped = b.type != local['type'];
    final kind = ContentKind.of(b.type);
    final textChanged = kind != ContentKind.none && b.content != localContent;
    if (moved || retyped || b.createdAt != local['created_at']) {
      _w.update(
        'block',
        {
          'parent_id': b.parentId,
          'order': b.order,
          'type': b.type,
          if (b.createdAt != 0) 'created_at': b.createdAt,
          if (moved || retyped) 'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    if (textChanged) {
      _w.update(
        'block_content',
        {'content': b.content, 'updated_at': now},
        where: 'block_id = ?',
        whereArgs: [id],
      );
      _reindex.add(id);
    }
    if (moved) {
      if (b.type == 'note' || b.type == 'folder') {
        _moved.add(id);
      } else {
        _movedContent.add(id);
      }
      if (local['parent_id'] != null) _notes.add(local['parent_id'] as String);
    }
    if (moved || retyped || textChanged) {
      if (b.parentId != null) _notes.add(b.parentId!);
      if (b.type == 'note' || b.type == 'folder') result.changed.add(id);
    }
  }

  /// A block deleted here comes back (§5.2): live again with all that is
  /// known of it, its properties included, out of the local trash, and with
  /// a new "still exists" stamp.
  Future<void> _revive(String id, _Block b) async {
    _w.delete('sync_tombstone', where: 'block_id = ?', whereArgs: [id]);
    await TrashService.instance.forgetBlockIn(txn, id);
    await _insertLive(id, b);
    await _writeClock(id, b, dead: false);
    for (final p in await txn.query(
      'property_clock',
      where: 'block_id = ? AND value IS NOT NULL',
      whereArgs: [id],
    )) {
      _insert('block_property', {
        'id': IdFactory.generate(),
        'block_id': id,
        'key': p['key'],
        'value': p['value'],
        'created_at': now,
        'updated_at': now,
      });
    }
    _kept.add(id);
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Properties (§4.4)
  // ---------------------------------------------------------------------------

  Future<void> _mergeProperties(List<PropertyChange> properties) async {
    if (properties.isEmpty) return;
    final live = await _byId(
      'SELECT id, parent_id, type FROM block WHERE id IN (?)',
      {for (final p in properties) p.blockId},
      key: 'id',
    );
    for (final p in properties) {
      hlc.observe(p.stamp);
      final rows = await txn.query(
        'property_clock',
        columns: ['stamp'],
        where: 'block_id = ? AND key = ?',
        whereArgs: [p.blockId, p.key],
      );
      if (rows.isNotEmpty &&
          (rows.first['stamp'] as String).compareTo(p.stamp) >= 0) {
        continue;
      }
      // Kept even for a block deleted here (or not arrived yet): it is
      // what the block has if it comes back.
      _insert('property_clock', {
        'block_id': p.blockId,
        'key': p.key,
        'value': p.value,
        'stamp': p.stamp,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final block = live[p.blockId];
      if (block == null) continue;
      _w.delete(
        'block_property',
        where: 'block_id = ? AND key = ?',
        whereArgs: [p.blockId, p.key],
      );
      if (p.value != null) {
        _insert('block_property', {
          'id': IdFactory.generate(),
          'block_id': p.blockId,
          'key': p.key,
          'value': p.value,
          'created_at': now,
          'updated_at': now,
        });
      }
      // The text of a file read on another device (#191) and the name given
      // to it there (#251): searchable here.
      if ((p.key == BlockPropertyDatabase.keyExtractedText ||
              p.key == BlockPropertyDatabase.keyFileName) &&
          _attachmentTypeNames.contains(block['type'])) {
        _reindex.add(p.blockId);
      }
      if (block['type'] == 'note' || block['type'] == 'folder') {
        result.changed.add(p.blockId);
        // An alias names the note too.
        if (p.key == BlockPropertyDatabase.keyAliases) _notes.add(p.blockId);
      } else if (block['parent_id'] != null) {
        result.changed.add(block['parent_id'] as String);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Deletes (§4.5, §5.2)
  // ---------------------------------------------------------------------------

  Future<void> _mergeTombstones(List<TombstoneChange> tombstones) async {
    if (tombstones.isEmpty) return;
    final ids = [for (final t in tombstones) t.blockId];
    var clocks = await _clocks(ids);
    final candidates = <String, TombstoneChange>{};
    for (final t in tombstones) {
      hlc.observe(t.stamp);
      final local = clocks[t.blockId];
      final remote = t.block;
      if (remote != null) {
        for (final s in remote.stamps) {
          hlc.observe(s);
        }
        // What the deleting device knew of the block is merged in first.
        try {
          if (local == null) {
            await _writeClock(t.blockId, _fromRemote(remote), dead: true);
          } else {
            final merged = _merge(local, remote);
            if (local['live'] == 1) {
              await _updateLive(t.blockId, local, merged);
            }
            await _writeClock(t.blockId, merged, dead: local['live'] != 1);
          }
        } on FormatException catch (e) {
          result.errors.add('${t.blockId}: $e');
        }
      }
      if (local != null && local['live'] == 1) {
        candidates[t.blockId] = t;
      } else {
        await _storeTombstone(t.blockId, t.stamp, t.seen);
      }
    }
    await _commit();
    if (candidates.isEmpty) return;
    clocks = await _clocks(candidates.keys);

    // A delete applies only to a block the deleting device knew in full:
    // every stamp of the block and of its properties.
    final propertyStamps = <String, List<String>>{};
    for (final r in (await _byIdMany(
      'SELECT block_id, stamp FROM property_clock WHERE block_id IN (?)',
      candidates.keys,
    ))) {
      (propertyStamps[r['block_id'] as String] ??= []).add(
        r['stamp'] as String,
      );
    }
    final refused = <String>{};
    for (final MapEntry(key: id, value: t) in candidates.entries) {
      final clock = clocks[id]!;
      final stamps = [
        clock['position_stamp'] as String,
        clock['type_stamp'] as String,
        clock['content_stamp'] as String,
        clock['max_stamp'] as String,
        ...?propertyStamps[id],
      ];
      if (!stamps.every((s) => knownToDelete(s, t.seen))) refused.add(id);
    }

    // The tree around the candidates: their children, their types.
    final children = <String, List<String>>{};
    for (final r in await _byIdMany(
      'SELECT id, parent_id FROM block WHERE parent_id IN (?)',
      candidates.keys,
    )) {
      (children[r['parent_id'] as String] ??= []).add(r['id'] as String);
    }
    String typeOf(String id) => clocks[id]!['type'] as String;

    // A table's cells and columns (FR-3.24, table design §8.4): a cell's
    // row, the row's table, the columns of each table.
    final rowOfCell = <String, String>{
      for (final id in candidates.keys)
        if (typeOf(id) == 'tableCell' && clocks[id]!['parent_id'] != null)
          id: clocks[id]!['parent_id'] as String,
    };
    final tableOfRow = <String, String?>{};
    for (final row in rowOfCell.values.toSet()) {
      tableOfRow[row] =
          clocks[row]?['parent_id'] as String? ??
          (await txn.query(
                'block',
                columns: ['parent_id'],
                where: 'id = ?',
                whereArgs: [row],
              )).firstOrNull?['parent_id']
              as String?;
    }
    final columnsOf = <String, List<String>>{};
    for (final id in candidates.keys) {
      final table = clocks[id]!['parent_id'] as String?;
      if (typeOf(id) == 'tableColumn' && table != null) {
        (columnsOf[table] ??= []).add(id);
      }
    }
    // A column's cells are not its children, but count as such: one that
    // stays keeps it.
    for (final MapEntry(key: table, value: columns) in columnsOf.entries) {
      final rows = await txn.query(
        'block',
        columns: ['id'],
        where: "parent_id = ? AND type = 'tableRow'",
        whereArgs: [table],
      );
      final cellColumn = {
        for (final column in columns)
          for (final r in rows)
            TableTree.cellId(r['id'] as String, column): column,
      };
      for (final r in await _byIdMany(
        'SELECT id FROM block WHERE id IN (?)',
        cellColumn.keys,
      )) {
        final cell = r['id'] as String;
        (children[cellColumn[cell]!] ??= []).add(cell);
      }
    }

    // A block kept keeps its parent; a note kept is kept whole (§5.2), and
    // so are a table and a row; a cell kept keeps its column, a column kept
    // its cells (table design §8.4).
    var changed = true;
    while (changed) {
      changed = false;
      for (final id in candidates.keys) {
        if (refused.contains(id)) continue;
        final kids = children[id] ?? const [];
        if (kids.any(
          (k) => !candidates.containsKey(k) || refused.contains(k),
        )) {
          refused.add(id);
          changed = true;
        }
      }
      for (final id in [...refused]) {
        final type = typeOf(id);
        if (type == 'tableCell') {
          final row = rowOfCell[id];
          for (final column in columnsOf[tableOfRow[row]] ?? const []) {
            if (row != null &&
                TableTree.cellId(row, column) == id &&
                refused.add(column)) {
              changed = true;
            }
          }
        }
        if (type == 'tableColumn') {
          final table = clocks[id]!['parent_id'] as String?;
          for (final MapEntry(key: cell, value: row) in rowOfCell.entries) {
            if (tableOfRow[row] == table &&
                TableTree.cellId(row, id) == cell &&
                refused.add(cell)) {
              changed = true;
            }
          }
        }
        if (type != 'note' && type != 'table' && type != 'tableRow') continue;
        final stack = [...?children[id]];
        while (stack.isNotEmpty) {
          final k = stack.removeLast();
          if (!candidates.containsKey(k)) continue;
          if (refused.add(k)) changed = true;
          stack.addAll(children[k] ?? const []);
        }
      }
    }

    _kept.addAll(refused);
    result.refused.addAll(refused);
    final deleted = {
      for (final id in candidates.keys)
        if (!refused.contains(id)) id,
    };
    if (deleted.isEmpty) return;

    for (final id in deleted) {
      final parent = clocks[id]!['parent_id'] as String?;
      if (parent != null && deleted.contains(parent)) continue;
      final type = typeOf(id);
      final parentType =
          parent == null
              ? null
              : (await txn.query(
                    'block',
                    columns: ['type'],
                    where: 'id = ?',
                    whereArgs: [parent],
                  )).firstOrNull?['type']
                  as String?;
      final atHome = parentType != 'note';
      if (_attachmentTypeNames.contains(type) ||
          (atHome && _homeTypes.contains(type))) {
        // What the user would see go: into the local trash, as a local
        // delete would put it (§9).
        await TrashService.instance.moveToTrashIn(txn, id);
      } else {
        await _deleteRows(id);
      }
      if (parent != null) {
        _notes.add(parent);
        result.changed.add(parent);
      }
    }
    for (final id in deleted) {
      final t = candidates[id]!;
      // What is known of it stays, dead (§4.5).
      _w.update(
        'block_clock',
        {'dead': 1},
        where: 'block_id = ?',
        whereArgs: [id],
      );
      await _storeTombstone(id, t.stamp, t.seen);
      result.deleted.add(id);
    }
  }

  static const _homeTypes = SyncApplier._homeTypes;

  Future<List<Map<String, Object?>>> _byIdMany(
    String sql,
    Iterable<String> ids,
  ) async {
    final list = ids.toList();
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < list.length; i += SyncApplier._chunk) {
      final chunk = list.sublist(
        i,
        (i + SyncApplier._chunk).clamp(0, list.length),
      );
      final marks = List.filled(chunk.length, '?').join(',');
      out.addAll(await txn.rawQuery(sql.replaceAll('(?)', '($marks)'), chunk));
    }
    return out;
  }

  /// One block of a note out of the live tables, with what is derived from it.
  Future<void> _deleteRows(String id) async {
    await SearchIndex.remove(txn, [id]);
    await txn.delete('links', where: 'source_block_id = ?', whereArgs: [id]);
    await txn.delete(
      'block_references',
      where: 'source_block_id = ?',
      whereArgs: [id],
    );
    for (final table in const [
      'block_tags',
      'block_property',
      'block_content',
    ]) {
      await txn.delete(table, where: 'block_id = ?', whereArgs: [id]);
    }
    await txn.delete('block', where: 'id = ?', whereArgs: [id]);
  }

  /// Keeps the tombstone of [id], merged with one already there: the later
  /// stamp, and what either deleting device knew.
  Future<void> _storeTombstone(
    String id,
    String stamp,
    VersionVector seen,
  ) async {
    final old = await txn.query(
      'sync_tombstone',
      where: 'block_id = ?',
      whereArgs: [id],
    );
    var keep = stamp;
    var knew = seen;
    if (old.isNotEmpty) {
      final oldStamp = old.first['stamp'] as String;
      if (oldStamp.compareTo(keep) > 0) keep = oldStamp;
      knew = mergeVectors(_seen(old.first), seen);
    }
    _insert('sync_tombstone', {
      'block_id': id,
      'stamp': keep,
      'seen': jsonEncode(knew),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------------------------------------------------------------------------
  // Fixes of the merged state (§5.4 to §5.8)
  // ---------------------------------------------------------------------------

  /// Two Inbox (or Journal, Templates) folders after a merge (§5.6): the one
  /// with the fixed id is kept, else the smaller id; the children of the
  /// others move into it and the others are deleted.
  Future<void> _foldSystemFolders() async {
    final rows = await txn.rawQuery(
      '''
      SELECT p.block_id, p.value FROM block_property p
      JOIN block b ON b.id = p.block_id
      WHERE p.key = ? AND b.type = 'folder'
      ORDER BY p.value, p.block_id
    ''',
      [BlockPropertyDatabase.keySystem],
    );
    final byValue = <String, List<String>>{};
    for (final r in rows) {
      final list = byValue[r['value'] as String] ??= [];
      if (!list.contains(r['block_id'])) list.add(r['block_id'] as String);
    }
    for (final MapEntry(key: value, value: ids) in byValue.entries) {
      if (ids.length < 2) continue;
      final fixed = IdFactory.system(value);
      final keep = ids.contains(fixed) ? fixed : ids.first;
      var order = await SyncApplier._lastOrder(txn, keep) + 1;
      for (final other in ids) {
        if (other == keep) continue;
        for (final child in await txn.query(
          'block',
          columns: ['id'],
          where: 'parent_id = ?',
          whereArgs: [other],
          orderBy: '"order", id',
        )) {
          await txn.update(
            'block',
            {'parent_id': keep, 'order': order++},
            where: 'id = ?',
            whereArgs: [child['id']],
          );
          _moved.add(child['id'] as String);
        }
        await _deleteRows(other);
        result.deleted.add(other);
      }
      result.changed.add(keep);
    }
  }

  /// A moved into B here, B into A elsewhere (§5.4): in each cycle, the block
  /// with the latest move goes to the root. The fix depends on the merged
  /// state only, so every device makes the same.
  Future<void> _breakCycles() async {
    // Only notes and folders have children, so only they can be in a cycle.
    final moved = await _byIdMany(
      "SELECT id FROM block WHERE type IN ('note', 'folder') AND id IN (?)",
      _moved,
    );
    if (moved.isEmpty) return;
    final parents = {
      for (final r in await txn.rawQuery(
        "SELECT id, parent_id FROM block WHERE type IN ('note', 'folder')",
      ))
        r['id'] as String: r['parent_id'] as String?,
    };
    for (final row in moved) {
      final path = <String>[];
      final seen = <String>{};
      String? at = row['id'] as String;
      while (at != null && seen.add(at)) {
        path.add(at);
        at = parents[at];
      }
      if (at == null) continue;
      final cycle = path.sublist(path.indexOf(at));
      final stamps = await _byId(
        'SELECT block_id, position_stamp FROM block_clock WHERE block_id IN (?)',
        cycle,
      );
      final last = cycle.reduce(
        (a, b) =>
            (stamps[a]?['position_stamp'] as String? ?? '').compareTo(
                      stamps[b]?['position_stamp'] as String? ?? '',
                    ) >=
                    0
                ? a
                : b,
      );
      await txn.update(
        'block',
        {'parent_id': null},
        where: 'id = ?',
        whereArgs: [last],
      );
      parents[last] = null;
      result.changed.add(last);
    }
  }

  /// The notes [ids] are in, at any depth (FR-3.28); notes and folders have
  /// none.
  Future<Set<String>> _owningNotes(Set<String> ids) async {
    final out = <String>{};
    final list = ids.toList();
    for (var i = 0; i < list.length; i += SyncApplier._chunk) {
      final part = list.sublist(
        i,
        (i + SyncApplier._chunk).clamp(0, list.length),
      );
      final marks = List.filled(part.length, '?').join(',');
      for (final r in await txn.rawQuery(
        'WITH RECURSIVE ${NoteTreeSql.blockNote(marks)} '
        'SELECT DISTINCT note_id FROM block_note',
        part,
      )) {
        out.add(r['note_id'] as String);
      }
    }
    return out;
  }

  /// The parent that marks a block taken out of a nesting cycle: missing, so
  /// [SyncApplier.repairOrphans] moves it into a recovered note, with a
  /// fixed id, after the session (nesting design §8.3).
  static const cycleParent = 'cephal-nesting-cycle';

  /// What a merge of nested blocks can leave and a device never makes
  /// (nesting design §8.3), fixed from the merged state only, so every
  /// device makes the same fix:
  /// - a cycle (X under Y here, Y under X elsewhere): the block moved last
  ///   leaves it;
  /// - children under a note's title, or under an image, PDF, file or
  ///   bookmark: they move right after it, at its level.
  /// A child added under a block deleted elsewhere keeps that block alive
  /// (§5.2), so no block is left under a dead one.
  Future<void> _repairNesting() async {
    if (_movedContent.isEmpty && _notes.isEmpty) return;

    // Cycles among content blocks.
    final parentOf = <String, String?>{};
    final typeOf = <String, String>{};
    Future<void> read(String id) async {
      if (parentOf.containsKey(id)) return;
      final rows = await txn.query(
        'block',
        columns: ['parent_id', 'type'],
        where: 'id = ?',
        whereArgs: [id],
      );
      parentOf[id] = rows.isEmpty ? null : rows.first['parent_id'] as String?;
      typeOf[id] = rows.isEmpty ? '' : (rows.first['type'] as String? ?? '');
    }

    final cut = <String>{};
    for (final start in _movedContent) {
      final path = <String>[];
      String? at = start;
      while (at != null && path.length <= NoteTreeSql.maxDepth) {
        await read(at);
        final type = typeOf[at]!;
        if (type.isEmpty || type == 'note' || type == 'folder') break;
        if (path.contains(at)) {
          final cycle = path.sublist(path.indexOf(at));
          if (cycle.any(cut.contains)) break;
          final stamps = await _byId(
            'SELECT block_id, position_stamp FROM block_clock '
            'WHERE block_id IN (?)',
            cycle,
          );
          final last = cycle.reduce(
            (a, b) =>
                (stamps[a]?['position_stamp'] as String? ?? '').compareTo(
                          stamps[b]?['position_stamp'] as String? ?? '',
                        ) >=
                        0
                    ? a
                    : b,
          );
          await txn.update(
            'block',
            {'parent_id': cycleParent},
            where: 'id = ?',
            whereArgs: [last],
          );
          parentOf[last] = cycleParent;
          cut.add(last);
          break;
        }
        path.add(at);
        at = parentOf[at];
      }
    }

    // Children under a title (I3) or a media block (I4).
    final notes =
        (await _byId(
          "SELECT id FROM block WHERE type = 'note' AND id IN (?)",
          _notes,
          key: 'id',
        )).keys;
    final wrongParents = <String>{};
    for (final note in notes) {
      final first = await txn.rawQuery(
        'SELECT id FROM block WHERE parent_id = ? '
        'ORDER BY "order" ASC, id ASC LIMIT 1',
        [note],
      );
      if (first.isNotEmpty) wrongParents.add(first.first['id'] as String);
    }
    // A recording or a link holds its derived text, but only inside a note
    // (derived text design §2, §5): on the home screen it holds nothing.
    // What a type may hold is the newest version's to say (§7.7).
    final holders = [
      for (final t in BlockType.values)
        if (t.holdsDerivedText) t.name,
    ];
    final mediaTypes = [
      for (final t in [..._attachmentTypeNames, 'webbookmark', 'vaultRef'])
        if (!holders.contains(t)) t,
    ];
    if (!_newerAround) {
      for (final r in await txn.rawQuery(
        'SELECT DISTINCT p.id AS id FROM block p '
        'CROSS JOIN block c ON c.parent_id = p.id '
        'LEFT JOIN block g ON g.id = p.parent_id '
        'WHERE p.type IN (${List.filled(mediaTypes.length, '?').join(',')}) '
        'OR (p.type IN (${List.filled(holders.length, '?').join(',')}) '
        "AND (p.parent_id IS NULL OR g.type = 'folder'))",
        [...mediaTypes, ...holders],
      )) {
        wrongParents.add(r['id'] as String);
      }
    }
    for (final parent in wrongParents) {
      final kids = await txn.query(
        'block',
        columns: ['id'],
        where: 'parent_id = ?',
        whereArgs: [parent],
        orderBy: '"order" ASC, id ASC',
      );
      if (kids.isEmpty) continue;
      final anchor =
          (await txn.query(
            'block',
            columns: ['parent_id', 'order'],
            where: 'id = ?',
            whereArgs: [parent],
          )).first;
      final level = anchor['parent_id'] as String?;
      final from = (anchor['order'] as num).toDouble();
      final next = await txn.rawQuery(
        'SELECT MIN("order") AS m FROM block '
        'WHERE parent_id IS ? AND "order" > ?',
        [level, from],
      );
      final to =
          (next.first['m'] as num?)?.toDouble() ?? from + kids.length + 1;
      final step = (to - from) / (kids.length + 1);
      for (var k = 0; k < kids.length; k++) {
        await txn.update(
          'block',
          {'parent_id': level, 'order': from + step * (k + 1)},
          where: 'id = ?',
          whereArgs: [kids[k]['id']],
        );
      }
      if (level != null) result.changed.add(level);
    }
  }

  /// Tables after a merge (FR-3.24, table design §8.3): parts under the wrong
  /// parent, blocks nested in a table, and cells whose column is gone.
  Future<void> _repairTables() async {
    for (final note in _notes) {
      final rows = await txn.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT b.id AS id, b.parent_id AS parent_id, b.type AS type,
               b."order" AS ord, p.type AS parent_type,
               p.parent_id AS grandparent_id
        FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id
        LEFT JOIN block p ON p.id = b.parent_id
        ''',
        [note],
      );
      if (!rows.any((r) => r['type'] == 'table')) continue;
      final byId = {for (final r in rows) r['id'] as String: r};
      var touched = false;

      // 1. A part under the wrong parent is a paragraph; a block that is
      // not a part goes out of the table, right after it.
      const parts = {'tableColumn', 'tableRow', 'tableCell'};
      for (final r in rows) {
        final type = r['type'] as String;
        final parentType = r['parent_type'] as String?;
        final wrongPart =
            (type == 'tableColumn' || type == 'tableRow')
                ? parentType != 'table'
                : type == 'tableCell' && parentType != 'tableRow';
        if (wrongPart) {
          await txn.update(
            'block',
            {'type': 'paragraph'},
            where: 'id = ?',
            whereArgs: [r['id']],
          );
          touched = true;
          continue;
        }
        if (parts.contains(type)) continue;
        if (parentType != 'table' && !parts.contains(parentType)) continue;
        // Up to the table.
        var table = byId[r['parent_id']];
        while (table != null && table['type'] != 'table') {
          table = byId[table['parent_id']];
        }
        if (table == null) continue;
        final from = (table['ord'] as num).toDouble();
        final next = await txn.rawQuery(
          'SELECT MIN("order") AS m FROM block '
          'WHERE parent_id IS ? AND "order" > ?',
          [table['parent_id'], from],
        );
        final to = (next.first['m'] as num?)?.toDouble() ?? from + 1;
        await txn.update(
          'block',
          {'parent_id': table['parent_id'], 'order': (from + to) / 2},
          where: 'id = ?',
          whereArgs: [r['id']],
        );
        touched = true;
      }

      // 2. A cell whose id is not that of its row and a live column of the
      // row's table.
      final columnsOf = <String, List<String>>{};
      for (final r in rows) {
        if (r['type'] == 'tableColumn' && r['parent_type'] == 'table') {
          (columnsOf[r['parent_id'] as String] ??= []).add(r['id'] as String);
        }
      }
      final deadColumnsOf = <String?, List<String>>{};
      for (final r in rows) {
        if (r['type'] != 'tableCell' || r['parent_type'] != 'tableRow') {
          continue;
        }
        final row = r['parent_id'] as String;
        final columns = columnsOf[r['grandparent_id']] ?? const <String>[];
        if (columns.any((c) => TableTree.cellId(row, c) == r['id'])) continue;
        // Its column deleted here: the delete and this cell meet on the
        // device that made or edited the cell, which keeps the column
        // (§8.4); it comes back with that device's next batch.
        final table = r['grandparent_id'] as String?;
        final dead =
            deadColumnsOf[table] ??= [
              for (final c in await txn.query(
                'block_clock',
                columns: ['block_id'],
                where: "parent_id = ? AND type = 'tableColumn' AND dead = 1",
                whereArgs: [table],
              ))
                c['block_id'] as String,
            ];
        if (dead.any((c) => TableTree.cellId(row, c) == r['id'])) continue;
        await _deleteRows(r['id'] as String);
        touched = true;
      }
      if (touched) result.changed.add(note);
    }
  }

  /// A note's title is its first child's text (§5.8). Returns the titles
  /// that changed, old and new, by note.
  Future<Map<String, (String, String)>> _updateTitles() async {
    final changed = <String, (String, String)>{};
    final notes = await _byId(
      '''
      SELECT b.id, c.content FROM block b
      LEFT JOIN block_content c ON c.block_id = b.id
      WHERE b.type = 'note' AND b.id IN (?)
      ''',
      _notes,
      key: 'id',
    );
    if (notes.isEmpty) return changed;
    // The first child of each: the smallest (order, id).
    final first = <String, (double, String, String)>{};
    for (final r in await _byIdMany('''
      SELECT b.parent_id, b.id, b."order" AS ord, c.content FROM block b
      JOIN block_content c ON c.block_id = b.id
      WHERE b.parent_id IN (?)
      ''', notes.keys)) {
      final parent = r['parent_id'] as String;
      final order = (r['ord'] as num).toDouble();
      final id = r['id'] as String;
      final best = first[parent];
      if (best == null ||
          order < best.$1 ||
          (order == best.$1 && id.compareTo(best.$2) < 0)) {
        first[parent] = (order, id, (r['content'] as String?) ?? '');
      }
    }
    for (final MapEntry(key: id, value: row) in notes.entries) {
      final title = first[id]?.$3 ?? '';
      final old = (row['content'] as String?) ?? '';
      result.changed.add(id);
      if (title == old) {
        // A note new here has a new name here, even with the sender's title.
        if (_inserted.contains(id)) changed[id] = ('', title);
        continue;
      }
      _setContent(id, title);
      changed[id] = (old, title);
    }
    await _commit();
    return changed;
  }

  /// Two notes with one title after a merge (§5.5): the one made later is
  /// renamed `Title (2)`. Only the device that made it renames it, so the
  /// rename is one edit, not one per device.
  Future<void> _dedupeTitles(Map<String, (String, String)> titles) async {
    final rows = await txn.rawQuery('''
      SELECT b.id, c.content AS title, k.type_stamp FROM block b
      JOIN block_content c ON c.block_id = b.id
      JOIN block_clock k ON k.block_id = b.id
      WHERE b.type = 'note' AND c.content IS NOT NULL AND c.content != ''
    ''');
    final wanted = {
      for (final (_, title) in titles.values) NoteTitles.normalize(title),
    };
    final groups = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      final key = NoteTitles.normalize(r['title'] as String);
      if (wanted.contains(key)) (groups[key] ??= []).add(r);
    }
    for (final group in groups.values) {
      if (group.length < 2) continue;
      group.sort((a, b) {
        final s = (a['type_stamp'] as String).compareTo(
          b['type_stamp'] as String,
        );
        return s != 0 ? s : (a['id'] as String).compareTo(b['id'] as String);
      });
      for (final r in group.skip(1)) {
        final stamp = r['type_stamp'] as String;
        if (Stamp.replicaOf(stamp) != me) continue;
        final id = r['id'] as String;
        final old = r['title'] as String;
        final fresh = await NoteTitles.uniqueTitle(txn, old, excludeId: id);
        _setContent(id, fresh);
        await _commit();
        final first = await txn.rawQuery(
          '''
          SELECT b.id, c.content FROM block b
          JOIN block_content c ON c.block_id = b.id
          WHERE b.parent_id = ? ORDER BY b."order", b.id LIMIT 1
          ''',
          [id],
        );
        if (first.isNotEmpty && first.first['content'] == old) {
          final heading = first.first['id'] as String;
          await txn.update(
            'block_content',
            {'content': fresh, 'updated_at': now},
            where: 'block_id = ?',
            whereArgs: [heading],
          );
          _reindex.add(heading);
        }
        titles[id] = (titles[id]?.$1 ?? old, fresh);
        result.changed.add(id);
      }
    }
  }

  /// A note's title, and its search entry; in the batch.
  void _setContent(String id, String content) {
    _w.update(
      'block_content',
      {'content': content, 'updated_at': now},
      where: 'block_id = ?',
      whereArgs: [id],
    );
    _searchable[id] = content;
    _titleWritten.add(id);
  }

  /// Search, tags, references and links of the blocks whose text changed,
  /// and links to the notes whose title changed (§5.10). Titles and aliases
  /// are read once.
  Future<void> _rebuildDerived(Map<String, (String, String)> titles) async {
    final names = _NoteNames(txn);

    final rows = {
      for (final r in await _byIdMany('''
        SELECT b.id, b.type, c.content FROM block b
        LEFT JOIN block_content c ON c.block_id = b.id
        WHERE b.id IN (?)
        ''', _reindex))
        r['id'] as String: r,
    };

    // A note that got a title (or lost one): the blocks whose links name it.
    // Titles match trimmed (`NoteTitles.normalize`), so `[[N]]` names `N `.
    final renamed = {
      for (final (old, fresh) in titles.values) ...[
        NoteTitles.normalize(old),
        NoteTitles.normalize(fresh),
      ],
    }..removeWhere((t) => t.isEmpty);
    if (renamed.isNotEmpty) {
      final linking =
          renamed.length <= 5
              ? [
                for (final name in renamed)
                  ...await txn.rawQuery(
                    "SELECT b.id, b.type, c.content FROM block_content c "
                    "JOIN block b ON b.id = c.block_id "
                    "WHERE c.content LIKE ? ESCAPE '\\'",
                    ['%[[${_likeEscape(name)}%'],
                  ),
              ]
              : await txn.rawQuery(
                "SELECT b.id, b.type, c.content FROM block_content c "
                "JOIN block b ON b.id = c.block_id "
                "WHERE c.content LIKE '%[[%'",
              );
      for (final r in linking) {
        if (r['type'] == 'note' ||
            !_indexed(r['type'] as String?) ||
            verbatimTypes.any((t) => t.name == r['type'])) {
          continue;
        }
        final text = (r['content'] as String?) ?? '';
        final named = BlockParser.extractLinkTitles(
          text,
        ).map(NoteTitles.normalize);
        if (named.any(renamed.contains)) {
          _links(r['id'] as String, text, names);
        }
      }
    }

    final media = {
      for (final r in await _byIdMany(
        'SELECT block_id, key, value FROM block_property '
        "WHERE key IN ('${BlockPropertyDatabase.keyFileName}', "
        "'${BlockPropertyDatabase.keyExtractedText}') "
        'AND block_id IN (?)',
        [
          for (final r in rows.values)
            if (_attachmentTypeNames.contains(r['type'])) r['id'] as String,
        ],
      ))
        (r['block_id'] as String, r['key'] as String): r['value'] as String?,
    };
    for (final r in rows.values) {
      final id = r['id'] as String;
      final type = r['type'] as String;
      if (type == 'note') {
        // Its title is _updateTitles's; a new note whose title it did not
        // change still needs its search entry.
        if (_inserted.contains(id) && !_titleWritten.contains(id)) {
          _searchable[id] = (r['content'] as String?) ?? '';
        }
        continue;
      }
      // A block of a newer version is not indexed: its text may not mean
      // what it seems (§7.7).
      final text = _indexed(type) ? (r['content'] as String?) ?? '' : '';
      _searchable[id] =
          _attachmentTypeNames.contains(type)
              ? SearchIndex.attachmentText(
                name: media[(id, BlockPropertyDatabase.keyFileName)],
                extracted: media[(id, BlockPropertyDatabase.keyExtractedText)],
              )
              : text;
      if (!_inserted.contains(id)) {
        _w
          ..delete('block_tags', where: 'block_id = ?', whereArgs: [id])
          ..delete(
            'block_references',
            where: 'source_block_id = ?',
            whereArgs: [id],
          );
      }
      final indexed =
          verbatimTypes.any((t) => t.name == type) ||
                  ContentKind.of(type) != ContentKind.text
              ? ''
              : text;
      for (final tag in BlockParser.extractTags(indexed).toSet()) {
        _insert('block_tags', {
          'block_id': id,
          'tag': tag,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final target in BlockParser.extractBlockRefIds(indexed).toSet()) {
        _insert('block_references', {
          'source_block_id': id,
          'target_block_id': target,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      _links(id, indexed, names);
    }
    await _resolveLinks(names);
    _writeLinks();
    await _commit();
  }

  /// Whether a block of [type] gets search entries, tags, links and
  /// references: not one of a newer version (§7.7), nor of the vault.
  static bool _indexed(String? type) {
    final known = BlockType.parse(type);
    return known != BlockType.unknown && !known.isVault;
  }

  /// The `links` rows of one block from its [text], in the batch, as
  /// `LinkDatabase.resyncLinks` writes them.
  void _links(String id, String text, _NoteNames names) {
    final titles = BlockParser.extractLinkTitles(text).toSet();
    if (titles.isEmpty) {
      _linkTargets[id] = const {};
      return;
    }
    names.want(titles);
    _linkTexts[id] = titles;
  }

  /// Blocks whose links are resolved once every name wanted is known.
  final _linkTexts = <String, Set<String>>{};

  final _linkTargets = <String, Set<String>>{};

  Future<void> _resolveLinks(_NoteNames names) async {
    await names.resolve();
    for (final MapEntry(key: id, value: titles) in _linkTexts.entries) {
      _linkTargets[id] = {
        for (final title in titles)
          if (names[title] case final target?) target,
      };
    }
    _linkTexts.clear();
  }

  void _writeLinks() {
    for (final MapEntry(key: id, value: targets) in _linkTargets.entries) {
      if (!_inserted.contains(id)) {
        _w.delete('links', where: 'source_block_id = ?', whereArgs: [id]);
      }
      for (final target in targets) {
        _insert('links', {
          'id': IdFactory.generate(),
          'source_block_id': id,
          'target_note_id': target,
          'created_at': now,
        });
      }
    }
    _linkTargets.clear();
  }

  static String _likeEscape(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}

/// One block after a merge.
class _Block {
  _Block({
    required this.parentId,
    required this.order,
    required this.type,
    required this.createdAt,
    required this.positionStamp,
    required this.typeStamp,
    required this.contentStamp,
    required this.maxStamp,
    required this.state,
    required this.content,
  });

  final String? parentId;
  final double order;
  final String type;
  final int createdAt;
  final String positionStamp;
  final String typeStamp;
  final String contentStamp;
  final String maxStamp;

  /// The text CRDT state of a text block, null otherwise.
  final Uint8List? state;

  /// The content as the live tables hold it ('' for a note).
  final String content;
}

/// Note titles and aliases, as `NoteTitles.findNoteByTitle` resolves them
/// (titles first, then aliases, compared trimmed and case-folded). Only the
/// names a merge needs are looked up; past a few, every note is read once.
class _NoteNames {
  _NoteNames(this.db);

  final DatabaseExecutor db;
  final _wanted = <String>{};
  final _found = <String, String?>{};

  void want(Iterable<String> titles) {
    for (final t in titles) {
      final key = NoteTitles.normalize(t);
      if (key.isNotEmpty && !_found.containsKey(key)) _wanted.add(key);
    }
  }

  String? operator [](String title) => _found[NoteTitles.normalize(title)];

  Future<void> resolve() async {
    if (_wanted.isEmpty) return;
    final wanted = {..._wanted};
    _wanted.clear();
    final ascii = wanted.every((t) => t.codeUnits.every((c) => c < 128));
    if (ascii && wanted.length <= 20) {
      // LIKE folds ASCII case only, hence the ASCII test; the match is
      // checked again in Dart.
      for (final key in wanted) {
        final rows = await db.rawQuery(
          """
          SELECT b.id, c.content FROM block b
          JOIN block_content c ON c.block_id = b.id
          WHERE b.type = 'note' AND TRIM(c.content) LIKE ? ESCAPE '\\'
          """,
          [_likeEscape(key)],
        );
        _found[key] =
            rows
                .where(
                  (r) => NoteTitles.normalize(r['content'] as String) == key,
                )
                .map((r) => r['id'] as String)
                .firstOrNull;
      }
    } else {
      final titles = <String, String>{};
      for (final r in await db.rawQuery("""
        SELECT b.id, c.content FROM block b
        JOIN block_content c ON c.block_id = b.id
        WHERE b.type = 'note' AND c.content IS NOT NULL AND c.content != ''
      """)) {
        titles.putIfAbsent(
          NoteTitles.normalize(r['content'] as String),
          () => r['id'] as String,
        );
      }
      for (final key in wanted) {
        _found[key] = titles[key];
      }
    }
    // Aliases: few, read whole.
    final missing = [
      for (final key in wanted)
        if (_found[key] == null) key,
    ];
    if (missing.isEmpty) return;
    final aliases = <String, String>{};
    for (final (id, alias) in await NoteAliases.all(db)) {
      final key = NoteTitles.normalize(alias);
      if (key.isNotEmpty) aliases.putIfAbsent(key, () => id);
    }
    for (final key in missing) {
      _found[key] = aliases[key];
    }
  }

  static String _likeEscape(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}
