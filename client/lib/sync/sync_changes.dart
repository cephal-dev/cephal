import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/sync/stamp.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:sqflite/sqflite.dart';

/// A version vector: for each replica, the highest stamp of it known (sync
/// design §3).
typedef VersionVector = Map<String, String>;

/// Whether [stamp] is covered by [vector]: the holder of the vector has it.
bool coveredBy(String stamp, VersionVector vector) {
  final known = vector[Stamp.replicaOf(stamp)];
  return known != null && known.compareTo(stamp) >= 0;
}

/// Whether the deleting device knew the change [stamp] (§5.2). A zero stamp
/// (§8.2) is not a change: a block that existed before sync and was never
/// edited since is known to any delete.
bool knownToDelete(String stamp, VersionVector seen) =>
    Stamp.parse(stamp).$1 == 0 || coveredBy(stamp, seen);

/// The pointwise maximum of [a] and [b].
VersionVector mergeVectors(VersionVector a, VersionVector b) {
  final out = {...a};
  b.forEach((replica, stamp) {
    final mine = out[replica];
    if (mine == null || stamp.compareTo(mine) > 0) out[replica] = stamp;
  });
  return out;
}

/// One block as a replica holds it: its registers and their stamps (§4.2).
class BlockChange {
  const BlockChange({
    required this.id,
    required this.parentId,
    required this.order,
    required this.type,
    required this.createdAt,
    required this.positionStamp,
    required this.typeStamp,
    required this.contentStamp,
    required this.maxStamp,
    this.value,
    this.text,
    ContentKind? kind,
  }) : _kind = kind;

  final String id;
  final String? parentId;
  final double order;
  final String type;

  /// Never changes; two devices that made the same block (fixed ids, §5.6)
  /// keep the earlier.
  final int createdAt;

  final String positionStamp;
  final String typeStamp;
  final String contentStamp;

  /// The largest stamp of the block: its registers, or a later "still
  /// exists" stamp written when a delete was refused (§5.2).
  final String maxStamp;

  /// The content of a block whose content is a plain value
  /// ([ContentKind.value]); for a text block, its text, so a receiver that
  /// has no state to merge it with need not decode [text]; for a note, its
  /// title as the sender has it (derived, §5.8: the receiver works it out
  /// again, and is spared a write when it is the same).
  final String? value;

  /// The text CRDT state of a text block ([ContentKind.text]).
  final Uint8List? text;

  /// How the block's content syncs, as the sender knows its type: sent with
  /// it, so that a device that does not know the type keeps it right (sync
  /// design §7.7).
  ContentKind get kind => _kind ?? ContentKind.of(type);
  final ContentKind? _kind;

  Iterable<String> get stamps => [
    positionStamp,
    typeStamp,
    contentStamp,
    maxStamp,
  ];
}

/// A property (§4.4); a null [value] is a removal.
class PropertyChange {
  const PropertyChange({
    required this.blockId,
    required this.key,
    required this.value,
    required this.stamp,
  });

  final String blockId;
  final String key;
  final String? value;
  final String stamp;
}

/// A deleted block (§4.5): [seen] is what the deleting device knew, and
/// [block] what it last knew of the block. The receiver keeps both: it then
/// has the values of every stamp the delete covers.
class TombstoneChange {
  const TombstoneChange({
    required this.blockId,
    required this.stamp,
    required this.seen,
    this.block,
  });

  final String blockId;
  final String stamp;
  final VersionVector seen;

  /// Null when the sender never had the block, only its tombstone.
  final BlockChange? block;
}

/// What one replica sends another: every row the other lacks (§7.4).
class SyncChanges {
  const SyncChanges({
    required this.replica,
    required this.vector,
    this.blocks = const [],
    this.properties = const [],
    this.tombstones = const [],
  });

  /// The sender, and its version vector when the changes were collected:
  /// once all of them are applied, the receiver knows everything it covers.
  final String replica;
  final VersionVector vector;

  final List<BlockChange> blocks;
  final List<PropertyChange> properties;
  final List<TombstoneChange> tombstones;

  bool get isEmpty =>
      blocks.isEmpty && properties.isEmpty && tombstones.isEmpty;

  int get length => blocks.length + properties.length + tombstones.length;

  /// A row of `block_clock` (with `state` from `block_text`).
  static BlockChange blockOf(Map<String, Object?> r) => BlockChange(
    id: r['block_id'] as String,
    parentId: r['parent_id'] as String?,
    order: (r['ord'] as num).toDouble(),
    type: r['type'] as String,
    createdAt: (r['created_at'] as int?) ?? 0,
    positionStamp: r['position_stamp'] as String,
    typeStamp: r['type_stamp'] as String,
    contentStamp: r['content_stamp'] as String,
    maxStamp: r['max_stamp'] as String,
    value:
        (r['state'] != null || r['type'] == 'note') && r['content'] != null
            ? r['content'] as String
            : r['value'] as String?,
    text: r['state'] as Uint8List?,
  );

  /// Everything in [db] that a replica with [peer] as version vector lacks.
  /// Call it after a flush, or local writes not flushed are left out.
  static Future<SyncChanges> collect(
    DatabaseExecutor db,
    VersionVector peer,
  ) async {
    final meta = {
      for (final r in await db.query('sync_meta'))
        r['key'] as String: r['value'] as String,
    };
    final replica = meta['replica_id'];
    if (replica == null) throw StateError('sync is off');
    final vector = {
      for (final r in await db.query('sync_vv'))
        r['replica'] as String: r['stamp'] as String,
    };

    // Every stamp of a block is at most its max stamp, and an uncovered
    // stamp is above the smallest entry of the peer's vector (or the peer
    // lacks its replica entirely): the index on max_stamp narrows the scan.
    final unknownReplica = vector.keys.any((r) => !peer.containsKey(r));
    final floor =
        unknownReplica || peer.isEmpty
            ? ''
            : peer.values.reduce((a, b) => a.compareTo(b) < 0 ? a : b);

    final blocks = <BlockChange>[];
    final rows = await db.rawQuery(
      '''
      SELECT k.*, t.state, c.content
      FROM block_clock k
      LEFT JOIN block_text t ON t.block_id = k.block_id
      LEFT JOIN block_content c ON c.block_id = k.block_id
      WHERE k.dead = 0 AND k.max_stamp > ?
      ''',
      [floor],
    );
    for (final r in rows) {
      final change = blockOf(r);
      if (change.stamps.any((s) => !coveredBy(s, peer))) blocks.add(change);
    }

    // Tombstones, with what is known of their block: sent when either has
    // a stamp the peer lacks.
    final tombstones = <TombstoneChange>[];
    for (final r in await db.rawQuery(
      '''
      SELECT s.stamp AS tombstone_stamp, s.seen, s.block_id AS dead_id,
             k.*, t.state
      FROM sync_tombstone s
      LEFT JOIN block_clock k ON k.block_id = s.block_id
      LEFT JOIN block_text t ON t.block_id = s.block_id
      WHERE s.stamp > ?1 OR k.max_stamp > ?1
      ''',
      [floor],
    )) {
      final block = r['block_id'] == null ? null : blockOf(r);
      final stamp = r['tombstone_stamp'] as String;
      if (coveredBy(stamp, peer) &&
          (block == null || block.stamps.every((s) => coveredBy(s, peer)))) {
        continue;
      }
      tombstones.add(
        TombstoneChange(
          blockId: r['dead_id'] as String,
          stamp: stamp,
          seen: (jsonDecode(r['seen'] as String) as Map).cast(),
          block: block,
        ),
      );
    }

    // A block sent goes with all its properties, so the peer has all of
    // them whatever it held before.
    final sent = {
      for (final b in blocks) b.id,
      for (final t in tombstones) t.blockId,
    };
    final properties = <PropertyChange>[
      for (final r in await db.rawQuery(
        sent.isEmpty
            ? 'SELECT * FROM property_clock WHERE stamp > ?'
            : 'SELECT * FROM property_clock',
        [if (sent.isEmpty) floor],
      ))
        if (sent.contains(r['block_id']) ||
            !coveredBy(r['stamp'] as String, peer))
          PropertyChange(
            blockId: r['block_id'] as String,
            key: r['key'] as String,
            value: r['value'] as String?,
            stamp: r['stamp'] as String,
          ),
    ];

    return SyncChanges(
      replica: replica,
      vector: vector,
      blocks: blocks,
      properties: properties,
      tombstones: tombstones,
    );
  }
}
