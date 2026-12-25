import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/sync/sync_recorder.dart';

/// What this version of the app knows of the data, and what it heard of
/// newer versions (FR-12.9, sync design §7.7).
///
/// Devices of different data levels sync: what a newer version made is kept
/// and passed on unchanged, and the repairs that depend on what a type means
/// are left to the newest version.
class SyncModel {
  SyncModel._();

  /// The data level of this version. Raise it, not the wire protocol, when
  /// a block type, a merge or repair rule or an internal property is added
  /// (sync design §7.7).
  ///
  /// 7: the first level that syncs with other levels.
  /// 8: an image in a note holds its text (derived text design §5).
  /// 9: the vault (vault design §3).
  static const current = 9;

  /// The level a test plays.
  @visibleForTesting
  static int? levelForTesting;

  static int get level => levelForTesting ?? current;

  /// How long a newer version heard of still counts: a device that is never
  /// seen again does not hold the repairs back for ever.
  static const newerFor = Duration(days: 30);

  static const _seenKey = 'model_seen';
  static const _kindPrefix = 'kind:';
  static const _knownTypesKey = 'known_types';

  /// The highest level heard of, and when (milliseconds since the epoch);
  /// this device's own level when it heard of none above.
  static Future<ModelSeen> seen(DatabaseExecutor db) async {
    final rows = await db.query(
      'sync_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_seenKey],
    );
    final stored =
        rows.isEmpty ? null : ModelSeen.parse(rows.first['value'] as String);
    if (stored == null || stored.level <= level) {
      return ModelSeen(level, DateTime.now().millisecondsSinceEpoch);
    }
    return stored;
  }

  /// Keeps [heard] when it is above what was heard of, or the same level
  /// heard of later.
  static Future<void> hear(DatabaseExecutor db, ModelSeen heard) async {
    if (heard.level <= level) return;
    final rows = await db.query(
      'sync_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_seenKey],
    );
    final stored =
        rows.isEmpty ? null : ModelSeen.parse(rows.first['value'] as String);
    if (stored != null &&
        (stored.level > heard.level ||
            (stored.level == heard.level && stored.at >= heard.at))) {
      return;
    }
    await db.insert('sync_meta', {
      'key': _seenKey,
      'value': heard.encode(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static const _peerPrefix = 'peer_level:';

  /// Keeps the data level paired device [id] said it has.
  static Future<void> recordPeer(
    DatabaseExecutor db,
    String id,
    int? level,
  ) async {
    if (level == null) return;
    await db.insert('sync_meta', {
      'key': '$_peerPrefix$id',
      'value': '$level',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The names of the paired devices last seen with a data level under
  /// [level], or not seen since they are asked: something new would show on
  /// them as a thing they do not know.
  static Future<List<String>> peersUnder(DatabaseExecutor db, int level) async {
    final known = {
      for (final r in await db.query(
        'sync_meta',
        where: 'key LIKE ?',
        whereArgs: ['$_peerPrefix%'],
      ))
        (r['key'] as String).substring(_peerPrefix.length): int.tryParse(
          r['value'] as String,
        ),
    };
    return [
      for (final r in await db.query('sync_peer', orderBy: 'name, peer_id'))
        if ((known[r['peer_id']] ?? 0) < level) r['name'] as String,
    ];
  }

  /// Whether a version newer than this one was heard of in the last
  /// [newerFor]: the repairs that depend on what a type means are then left
  /// to it.
  static Future<bool> newerAround(DatabaseExecutor db, {DateTime? now}) async {
    final s = await seen(db);
    return s.level > level &&
        (now ?? DateTime.now()).millisecondsSinceEpoch - s.at <
            newerFor.inMilliseconds;
  }

  /// Keeps the content kind of [type], a type this version does not know,
  /// as a newer device sent it.
  static Future<void> learnKind(
    DatabaseExecutor db,
    String type,
    ContentKind kind,
  ) async {
    if (BlockType.parse(type) != BlockType.unknown) return;
    if (ContentKind.learned(type) == kind) return;
    ContentKind.learn(type, kind);
    await db.insert('sync_meta', {
      'key': '$_kindPrefix$type',
      'value': kind.name,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Reads the kinds learned before (`ContentKind.of`).
  static Future<void> loadKinds(DatabaseExecutor db) async {
    for (final r in await db.query(
      'sync_meta',
      where: 'key LIKE ?',
      whereArgs: ['$_kindPrefix%'],
    )) {
      final type = (r['key'] as String).substring(_kindPrefix.length);
      final kind = ContentKind.values.asNameMap()[r['value']];
      if (kind != null) ContentKind.learn(type, kind);
    }
  }

  /// The block types this version knows that the one before it did not
  /// (the list kept at the last start), and keeps this version's list.
  /// Empty at the first start: nothing was stored under another name then.
  static Future<Set<String>> typesLearnedByUpdate(DatabaseExecutor db) async {
    final now = BlockType.knownNames.toSet();
    final rows = await db.query(
      'sync_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_knownTypesKey],
    );
    final before =
        rows.isEmpty
            ? null
            : (rows.first['value'] as String)
                .split(',')
                .where((t) => t.isNotEmpty)
                .toSet();
    if (before != null && before.containsAll(now)) return const {};
    await db.insert('sync_meta', {
      'key': _knownTypesKey,
      'value': (now.toList()..sort()).join(','),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return before == null ? const {} : now.difference(before);
  }
}

/// A data level and when it was heard of.
@immutable
class ModelSeen {
  const ModelSeen(this.level, this.at);

  final int level;

  /// Milliseconds since the epoch.
  final int at;

  String encode() => '$level:$at';

  static ModelSeen? parse(String? value) {
    final parts = value?.split(':');
    if (parts == null || parts.length != 2) return null;
    final level = int.tryParse(parts[0]);
    final at = int.tryParse(parts[1]);
    if (level == null || at == null) return null;
    return ModelSeen(level, at);
  }

  @override
  bool operator ==(Object other) =>
      other is ModelSeen && other.level == level && other.at == at;

  @override
  int get hashCode => Object.hash(level, at);

  @override
  String toString() => 'ModelSeen($level at $at)';
}
