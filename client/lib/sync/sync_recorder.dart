import 'dart:convert';

import 'package:Cephal/sync/fugue_text.dart';
import 'package:Cephal/sync/stamp.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Block types whose content is a plain value ([ContentKind.value]).
const valueTypes = {
  'folder',
  'image',
  'document',
  'file',
  'audio',
  'webbookmark',
  // A list of to-dos has no text (FR-3.32).
  'todoList',
  // A table and its rows have no text, a column's settings are one value;
  // cells are text (FR-3.24).
  'table',
  'tableColumn',
  // The vault: a header and encrypted versions, never merged (FR-11.17).
  'vault',
  'vaultItem',
  'vaultRevision',
  'vaultAccess',
  // The id of an item of the vault, in a note.
  'vaultRef',
  'tableRow',
};

/// How a block's content syncs (sync design §2). Its index travels with
/// each block (§7.7): never reorder it.
enum ContentKind {
  /// A note: its title is copied from its first child, not synced (§5.8).
  none,

  /// Text edited in the editor: a text CRDT (§4.3).
  text,

  /// A value that is replaced, never edited: last writer wins. Folder
  /// names, attachment references, bookmark URLs.
  value;

  static ContentKind of(String? type) =>
      type == 'note'
          ? none
          : valueTypes.contains(type)
          ? value
          : _learned[type] ?? text;

  /// The kinds of the types of a newer version, as their senders told them
  /// (sync design §7.7); kept by `SyncModel.learnKind`.
  static final _learned = <String, ContentKind>{};

  /// The kind learned for [type], if any.
  static ContentKind? learned(String type) => _learned[type];

  static void learn(String type, ContentKind kind) => _learned[type] = kind;

  @visibleForTesting
  static void forgetLearned() => _learned.clear();
}

/// Records local changes for sync (sync design §6, §8.2).
///
/// Triggers (`SyncSchema`) note which blocks and properties were written;
/// [flush] compares each with what was last recorded (`block_clock`,
/// `block_text`, `property_clock`) and gives what changed a new stamp. A
/// write that changes nothing gets no stamp, so saving a note whose blocks
/// did not change sends nothing. A stamp carries the time of the write, not
/// of the flush.
///
/// One recorder per database: [of].
class SyncRecorder {
  SyncRecorder._(this.db);

  static final _recorders = Expando<SyncRecorder>();

  static SyncRecorder of(Database db) => _recorders[db] ??= SyncRecorder._(db);

  final Database db;

  /// Properties that are not synced: a device's note that a file has no
  /// text (§2). The text of a file (`extracted_text`) is synced since #191.
  static const unsyncedKeys = {'text_checked'};

  /// The key of [sync_meta] set once the texts of files extracted before
  /// they were synced (#191) are recorded.
  static const _extractedTextKey = 'extracted_text_recorded';
  bool _extractedTextRecorded = false;

  /// Whether the learned kinds were read (`SyncModel.loadKinds`).
  bool _kindsLoaded = false;

  /// Rows handled per transaction.
  static const batchSize = 500;

  /// Clock for tests; the time of the write comes from SQLite.
  int Function()? clockForTesting;

  Future<void> _lock = Future.value();
  Hlc? _hlc;

  /// Runs [action] after the ones before it: flush, enable and restore
  /// never interleave.
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _lock.then((_) => action());
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<String?> replicaId() async {
    final rows = await db.query(
      'sync_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['replica_id'],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<bool> get enabled async => await replicaId() != null;

  Future<Hlc> _clock(DatabaseExecutor txn) async {
    final known = _hlc;
    if (known != null) return known;
    final rows = await txn.query('sync_meta');
    final meta = {
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    return _hlc = Hlc(
      meta['replica_id']!,
      last: meta['hlc'],
      now: clockForTesting,
    );
  }

  /// Turns sync on (§8.2): a replica id, then every block and property gets
  /// the oldest stamp, and every text block a CRDT state with its text.
  /// Changes made meanwhile are recorded by the next [flush] with real
  /// stamps. Does nothing when sync is already on.
  Future<void> enable() => _serial(() async {
    if (await enabled) return;
    final replica = const Uuid().v4();
    await db.transaction((txn) async {
      await txn.insert('sync_meta', {'key': 'replica_id', 'value': replica});
      await txn.insert('sync_meta', {
        'key': 'hlc',
        'value': Stamp.zero(replica),
      });
      // Its own entry: a peer then knows this replica has its zero stamps.
      await txn.insert('sync_vv', {
        'replica': replica,
        'stamp': Stamp.zero(replica),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _hlc = null;
    final zero = Stamp.zero(replica);
    // Every block in one statement; a block written since sync went on is
    // left to the flush, which records it with a real stamp.
    final values = valueTypes.map((t) => "'$t'").join(', ');
    await db.rawInsert(
      '''
      INSERT OR IGNORE INTO block_clock
        (block_id, parent_id, ord, type, value, position_stamp, type_stamp,
         content_stamp, max_stamp, created_at)
      SELECT b.id, b.parent_id, b."order", COALESCE(b.type, 'paragraph'),
             CASE WHEN b.type IN ($values) THEN COALESCE(c.content, '') END,
             ?1, ?1, ?1, ?1, b.created_at
      FROM block b
      LEFT JOIN block_content c ON c.block_id = b.id
      WHERE NOT EXISTS (SELECT 1 FROM sync_dirty d WHERE d.block_id = b.id)
      GROUP BY b.id
      ''',
      [zero],
    );
    // Then a CRDT state for each text block, built in the background.
    var after = '';
    while (true) {
      final rows = await db.rawQuery(
        '''
        SELECT k.block_id AS id, c.content
        FROM block_clock k
        LEFT JOIN block_content c ON c.block_id = k.block_id
        WHERE k.block_id > ? AND k.content_stamp = ?
          AND k.type NOT IN ('note', $values)
          AND NOT EXISTS (SELECT 1 FROM block_text t
                          WHERE t.block_id = k.block_id)
        GROUP BY k.block_id
        ORDER BY k.block_id
        LIMIT 5000
        ''',
        [after, zero],
      );
      if (rows.isEmpty) break;
      after = rows.last['id'] as String;
      final states = await compute(_initialStates, [
        for (final r in rows) (r['content'] as String?) ?? '',
      ]);
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (var i = 0; i < rows.length; i++) {
          final id = rows[i]['id'] as String;
          batch.rawInsert(
            '''
            INSERT OR IGNORE INTO block_text (block_id, state)
            SELECT ?, ?
            WHERE NOT EXISTS (SELECT 1 FROM sync_dirty WHERE block_id = ?)
            ''',
            [id, states[i], id],
          );
        }
        await batch.commit(noResult: true);
      });
    }
    // Properties: one per (block, key), the most recent row.
    final keys = unsyncedKeys.map((_) => '?').join(', ');
    await db.rawInsert(
      '''
      INSERT OR IGNORE INTO property_clock (block_id, key, value, stamp)
      SELECT p.block_id, p.key, p.value, ?
      FROM block_property p
      WHERE p.key NOT IN ($keys)
        AND NOT EXISTS (SELECT 1 FROM sync_dirty_property d
                        WHERE d.block_id = p.block_id AND d.key = p.key)
        AND p.updated_at = (SELECT MAX(q.updated_at) FROM block_property q
                            WHERE q.block_id = p.block_id AND q.key = p.key)
      ''',
      [zero, ...unsyncedKeys],
    );
    await _flush();
  });

  /// After a backup restore (§8.3): a new replica id, so the counters of the
  /// old one are never reused, and a version vector forgotten, so the next
  /// session exchanges whole states. Does nothing while sync is off.
  Future<void> afterRestore() => _serial(() async {
    if (!await enabled) return;
    _extractedTextRecorded = false;
    final replica = const Uuid().v4();
    final hlc = await _clock(db);
    await db.transaction((txn) async {
      await txn.update(
        'sync_meta',
        {'value': replica},
        where: 'key = ?',
        whereArgs: ['replica_id'],
      );
      await txn.update(
        'sync_meta',
        {'value': hlc.last.replaceRange(19, null, replica)},
        where: 'key = ?',
        whereArgs: ['hlc'],
      );
      await txn.delete('sync_vv');
      await txn.update('sync_peer', {'vv': null});
    });
    _hlc = null;
  });

  /// Whether some writes are not recorded yet.
  Future<bool> get dirty async {
    final rows = await db.rawQuery(
      'SELECT 1 FROM sync_dirty UNION ALL SELECT 1 FROM sync_dirty_property '
      'LIMIT 1',
    );
    return rows.isNotEmpty;
  }

  /// What this replica knew when it last recorded its changes.
  Future<Map<String, String>> vector() async => {
    for (final r in await db.query('sync_vv'))
      r['replica'] as String: r['stamp'] as String,
  };

  /// Records the writes noted by the triggers. Returns the number of blocks
  /// and properties that got a stamp.
  Future<int> flush() => _serial(_flush);

  Future<int> _flush() async {
    if (!await enabled) return 0;
    await db.transaction(_recordExtractedText);
    var stamped = 0;
    while (true) {
      final count = await db.transaction(_flushBlocks);
      if (count < 0) break;
      stamped += count;
    }
    while (true) {
      final count = await db.transaction(_flushProperties);
      if (count < 0) break;
      stamped += count;
    }
    return stamped;
  }

  /// Runs [action] alone: no flush, enable or restore runs meanwhile. For
  /// `SyncApplier`, which flushes inside its own transaction with [flushIn].
  Future<T> exclusive<T>(Future<T> Function() action) => _serial(action);

  /// [flush] inside [txn], all of it. Call it from [exclusive] only.
  Future<int> flushIn(Transaction txn) async {
    await _recordExtractedText(txn);
    var stamped = 0;
    while (true) {
      final count = await _flushBlocks(txn);
      if (count < 0) break;
      stamped += count;
    }
    while (true) {
      final count = await _flushProperties(txn);
      if (count < 0) break;
      stamped += count;
    }
    return stamped;
  }

  /// The clock of this replica, shared with `SyncApplier`. Sync must be on.
  Future<Hlc> clockIn(DatabaseExecutor txn) => _clock(txn);

  /// Saves [hlc] and this replica's entry of the version vector.
  Future<void> saveClockIn(DatabaseExecutor txn, Hlc hlc) =>
      _saveClock(txn, hlc);

  /// Forgets the cached clock, so the next use reads it from the database
  /// (after a transaction that changed it failed).
  void forgetClock() => _hlc = null;

  /// Once: the texts of files a device extracted while they were not synced
  /// (before #191) become changes to send, as if just written.
  Future<void> _recordExtractedText(Transaction txn) async {
    // The kinds of the types of a newer version, before anything is
    // recorded (sync design §7.7).
    if (!_kindsLoaded) {
      await SyncModel.loadKinds(txn);
      _kindsLoaded = true;
    }
    if (_extractedTextRecorded) return;
    final done = await txn.query(
      'sync_meta',
      where: 'key = ?',
      whereArgs: [_extractedTextKey],
    );
    if (done.isEmpty) {
      await txn.rawInsert('''
        INSERT OR IGNORE INTO sync_dirty_property (block_id, key, at)
        SELECT p.block_id, p.key, p.updated_at FROM block_property p
        WHERE p.key = 'extracted_text'
          AND NOT EXISTS (SELECT 1 FROM property_clock c
                          WHERE c.block_id = p.block_id AND c.key = p.key)
      ''');
      await txn.insert('sync_meta', {'key': _extractedTextKey, 'value': '1'});
    }
    _extractedTextRecorded = true;
  }

  /// One batch of dirty blocks; -1 when there were none. Reads the batch
  /// in one query and writes it in one batch.
  Future<int> _flushBlocks(Transaction txn) async {
    final rows = await txn.rawQuery(
      '''
      SELECT d.block_id AS id, d.at,
             b.id IS NOT NULL AS live, b.parent_id, b."order" AS ord, b.type,
             b.created_at, c.content,
             k.block_id IS NOT NULL AND k.dead = 0 AS recorded,
             k.dead AS dead, k.parent_id AS k_parent,
             k.ord AS k_ord, k.type AS k_type, k.value AS k_value,
             t.state
      FROM sync_dirty d
      LEFT JOIN block b ON b.id = d.block_id
      LEFT JOIN block_content c ON c.block_id = d.block_id
      LEFT JOIN block_clock k ON k.block_id = d.block_id
      LEFT JOIN block_text t ON t.block_id = d.block_id
      GROUP BY d.block_id
      ORDER BY d.at, d.block_id
      LIMIT ?
      ''',
      [batchSize],
    );
    if (rows.isEmpty) return -1;
    final hlc = await _clock(txn);
    final vector = await _vector(txn, hlc);
    final batch = txn.batch();
    var stamped = 0;
    for (final row in rows) {
      final id = row['id'] as String;
      if (_recordBlock(batch, hlc, vector, row)) stamped++;
      batch.delete('sync_dirty', where: 'block_id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
    await _saveClock(txn, hlc);
    return stamped;
  }

  /// Compares one block with what was recorded and adds the writes to
  /// [batch]; whether it got a stamp.
  bool _recordBlock(
    Batch batch,
    Hlc hlc,
    Map<String, String> vector,
    Map<String, Object?> row,
  ) {
    final id = row['id'] as String;
    final at = row['at'] as int;
    final recorded = row['recorded'] == 1;
    const where = 'block_id = ?';
    final args = [id];

    if (row['live'] != 1) {
      // Created and deleted unrecorded, or already dead.
      if (!recorded) return false;
      final stamp = hlc.tick(at);
      vector[hlc.replica] = stamp;
      batch.insert('sync_tombstone', {
        'block_id': id,
        'stamp': stamp,
        'seen': jsonEncode(vector),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      // What was known of the block stays, marked dead, with its text state
      // and properties (§4.5): the delete covers these stamps, so whoever
      // gets it must have their values. A block that comes back (trash,
      // undo) goes on from them.
      batch.update('block_clock', {'dead': 1}, where: where, whereArgs: args);
      return true;
    }

    final type = (row['type'] as String?) ?? 'paragraph';
    final content = (row['content'] as String?) ?? '';
    final kind = ContentKind.of(type);

    if (!recorded) {
      // A new block, or one restored from the trash: a newer existence
      // stamp than its tombstone (§4.5).
      final stamp = hlc.tick(at);
      if (row['dead'] == 1) {
        batch.delete('sync_tombstone', where: where, whereArgs: args);
      }
      batch.insert('block_clock', {
        'block_id': id,
        'parent_id': row['parent_id'],
        'ord': row['ord'],
        'type': type,
        'value': kind == ContentKind.value ? content : null,
        'position_stamp': stamp,
        'type_stamp': stamp,
        'content_stamp': stamp,
        'max_stamp': stamp,
        'dead': 0,
        'created_at': row['created_at'] ?? 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final old = row['state'] as Uint8List?;
      if (kind != ContentKind.text) {
        if (old != null) {
          batch.delete('block_text', where: where, whereArgs: args);
        }
      } else if (old != null) {
        // Back from a delete: the text goes on from its state.
        final crdt = FugueText.decode(old, hlc.replica);
        if (crdt.text != content) crdt.edit(content);
        batch.insert('block_text', {
          'block_id': id,
          'state': crdt.encode(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } else {
        // The first text of a block has ids that depend on the text alone,
        // as in §8.2: two devices creating the same block with the same
        // text (daily note, sample content) do not double it.
        batch.insert('block_text', {
          'block_id': id,
          'state': FugueText.initialState(content),
        });
      }
      return true;
    }

    final moved =
        row['k_parent'] != row['parent_id'] ||
        (row['k_ord'] as num).toDouble() != (row['ord'] as num).toDouble();
    final retyped = row['k_type'] != type;
    var contentChanged = false;
    Uint8List? state;
    var dropText = false;
    switch (kind) {
      case ContentKind.text:
        final old = row['state'] as Uint8List?;
        if (old == null) {
          state = FugueText.initialState(content);
          contentChanged = true;
        } else {
          final crdt = FugueText.decode(old, hlc.replica);
          if (crdt.text != content) {
            crdt.edit(content);
            state = crdt.encode();
            contentChanged = true;
          }
        }
      case ContentKind.value:
        contentChanged = row['k_value'] != content;
        dropText = row['state'] != null;
      case ContentKind.none:
        dropText = row['state'] != null;
    }
    if (dropText) batch.delete('block_text', where: where, whereArgs: args);
    if (!moved && !retyped && !contentChanged) return false;

    final stamp = hlc.tick(at);
    batch.update(
      'block_clock',
      {
        if (moved) ...{
          'parent_id': row['parent_id'],
          'ord': row['ord'],
          'position_stamp': stamp,
        },
        if (retyped) ...{'type': type, 'type_stamp': stamp},
        if (contentChanged) ...{
          'value': kind == ContentKind.value ? content : null,
          'content_stamp': stamp,
        },
        'max_stamp': stamp,
      },
      where: where,
      whereArgs: args,
    );
    if (state != null) {
      batch.insert('block_text', {
        'block_id': id,
        'state': state,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    return true;
  }

  /// One batch of dirty properties; -1 when there were none.
  Future<int> _flushProperties(Transaction txn) async {
    final rows = await txn.rawQuery(
      '''
      SELECT d.block_id, d.key, d.at,
             (k.block_id IS NOT NULL AND k.dead = 0
              AND EXISTS (SELECT 1 FROM block b WHERE b.id = d.block_id))
               AS block_live,
             (SELECT p.value FROM block_property p
              WHERE p.block_id = d.block_id AND p.key = d.key
              ORDER BY p.updated_at DESC LIMIT 1) AS value,
             c.block_id IS NOT NULL AS recorded, c.value AS recorded_value
      FROM sync_dirty_property d
      LEFT JOIN block_clock k ON k.block_id = d.block_id
      LEFT JOIN property_clock c ON c.block_id = d.block_id AND c.key = d.key
      ORDER BY d.at, d.block_id, d.key
      LIMIT ?
      ''',
      [batchSize],
    );
    if (rows.isEmpty) return -1;
    final hlc = await _clock(txn);
    final batch = txn.batch();
    var stamped = 0;
    for (final row in rows) {
      final blockId = row['block_id'] as String;
      final key = row['key'] as String;
      const where = 'block_id = ? AND key = ?';
      final args = [blockId, key];
      batch.delete('sync_dirty_property', where: where, whereArgs: args);
      if (unsyncedKeys.contains(key)) continue;
      // A deleted block keeps its properties as they were, with its
      // tombstone (§4.5).
      if (row['block_live'] != 1) continue;
      final value = row['value'] as String?;
      final recorded = row['recorded'] == 1;
      if (!recorded && value == null) continue;
      if (recorded && row['recorded_value'] == value) continue;
      batch.insert('property_clock', {
        'block_id': blockId,
        'key': key,
        'value': value,
        'stamp': hlc.tick(row['at'] as int),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      stamped++;
    }
    await batch.commit(noResult: true);
    await _saveClock(txn, hlc);
    return stamped;
  }

  /// The version vector, this replica's last stamp included.
  Future<Map<String, String>> _vector(DatabaseExecutor txn, Hlc hlc) async {
    final rows = await txn.query('sync_vv');
    return {
      for (final r in rows) r['replica'] as String: r['stamp'] as String,
      hlc.replica: hlc.last,
    };
  }

  Future<void> _saveClock(DatabaseExecutor txn, Hlc hlc) async {
    await txn.update(
      'sync_meta',
      {'value': hlc.last},
      where: 'key = ?',
      whereArgs: ['hlc'],
    );
    await txn.insert('sync_vv', {
      'replica': hlc.replica,
      'stamp': hlc.last,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The differences between the live tables and what was recorded, empty
  /// when every change is recorded. For tests: after any action and a
  /// [flush], it must be empty.
  Future<List<String>> mismatches() async {
    final problems = <String>[];
    final live = await db.rawQuery('''
      SELECT b.id, b.parent_id, b."order" AS ord, b.type, c.content
      FROM block b LEFT JOIN block_content c ON c.block_id = b.id
      GROUP BY b.id
    ''');
    final clocks = {
      for (final r in await db.query('block_clock', where: 'dead = 0'))
        r['block_id'] as String: r,
    };
    final dead = {
      for (final r in await db.query('block_clock', where: 'dead = 1'))
        r['block_id'] as String,
    };
    final texts = {
      for (final r in await db.query('block_text'))
        r['block_id'] as String: r['state'] as Uint8List,
    };
    final replica = await replicaId() ?? '';
    for (final r in live) {
      final id = r['id'] as String;
      final clock = clocks.remove(id);
      if (dead.contains(id)) problems.add('$id: live but recorded dead');
      if (clock == null) {
        problems.add('$id: not recorded');
        continue;
      }
      final type = (r['type'] as String?) ?? 'paragraph';
      final content = (r['content'] as String?) ?? '';
      if (clock['parent_id'] != r['parent_id'] ||
          (clock['ord'] as num).toDouble() != (r['ord'] as num).toDouble()) {
        problems.add('$id: position');
      }
      if (clock['type'] != type) problems.add('$id: type');
      switch (ContentKind.of(type)) {
        case ContentKind.text:
          final state = texts[id];
          if (state == null ||
              FugueText.decode(state, replica).text != content) {
            problems.add('$id: text');
          }
        case ContentKind.value:
          if (clock['value'] != content) problems.add('$id: value');
        case ContentKind.none:
          break;
      }
    }
    for (final id in clocks.keys) {
      problems.add('$id: recorded but deleted');
    }
    final tombstones = {
      for (final r in await db.query('sync_tombstone')) r['block_id'] as String,
    };
    for (final id in dead) {
      if (!tombstones.contains(id)) problems.add('$id: dead, no tombstone');
    }
    for (final r in live) {
      if (tombstones.contains(r['id'])) problems.add('${r['id']}: tombstone');
    }
    final keys = unsyncedKeys.map((_) => '?').join(', ');
    final props = await db.rawQuery(
      '''
      SELECT p.block_id, p.key, p.value FROM block_property p
      WHERE p.key NOT IN ($keys)
        AND p.updated_at = (SELECT MAX(q.updated_at) FROM block_property q
                            WHERE q.block_id = p.block_id AND q.key = p.key)
    ''',
      [...unsyncedKeys],
    );
    final recorded = {
      for (final r in await db.rawQuery(
        'SELECT c.* FROM property_clock c JOIN block b ON b.id = c.block_id',
      ))
        '${r['block_id']}\u0000${r['key']}': r['value'] as String?,
    };
    for (final r in props) {
      final k = '${r['block_id']}\u0000${r['key']}';
      if (!recorded.containsKey(k)) {
        problems.add('${r['block_id']}.${r['key']}: property not recorded');
      } else if (recorded.remove(k) != r['value']) {
        problems.add('${r['block_id']}.${r['key']}: property value');
      }
    }
    recorded.forEach((k, v) {
      if (v != null) problems.add('${k.replaceAll('\u0000', '.')}: removed');
    });
    return problems;
  }
}

/// The CRDT states of texts that existed before sync, in a background
/// isolate.
List<Uint8List> _initialStates(List<String> texts) => [
  for (final t in texts) FugueText.initialState(t),
];
