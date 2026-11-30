import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/sync/sync_changes.dart';
import 'package:sqflite/sqflite.dart';

/// A paired device (§7.2), a row of `sync_peer`.
class SyncPeer {
  const SyncPeer({
    required this.id,
    required this.name,
    required this.publicKey,
    this.vector,
    this.lastSync,
    this.lastError,
  });

  final String id;
  final String name;
  final Uint8List publicKey;

  /// What it knew at the end of the last session.
  final VersionVector? vector;
  final DateTime? lastSync;
  final String? lastError;

  static SyncPeer of(Map<String, Object?> r) => SyncPeer(
    id: r['peer_id'] as String,
    name: r['name'] as String,
    publicKey: r['public_key'] as Uint8List,
    vector:
        r['vv'] == null
            ? null
            : (jsonDecode(r['vv'] as String) as Map).cast<String, String>(),
    lastSync:
        r['last_sync'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['last_sync'] as int),
    lastError: r['last_error'] as String?,
  );
}

/// The paired devices of this database. `sync_peer` stays on this device:
/// it has no trigger and does not sync.
class SyncPeers {
  SyncPeers(this.db);

  final Database db;

  Future<List<SyncPeer>> all() async => [
    for (final r in await db.query('sync_peer', orderBy: 'name, peer_id'))
      SyncPeer.of(r),
  ];

  Future<SyncPeer?> byId(String id) async {
    final rows = await db.query(
      'sync_peer',
      where: 'peer_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : SyncPeer.of(rows.first);
  }

  Future<bool> isEmpty() async =>
      (await db.rawQuery('SELECT 1 FROM sync_peer LIMIT 1')).isEmpty;

  /// Pairs [id]; a device paired again keeps its last sync.
  Future<void> add(String id, String name, Uint8List publicKey) async {
    final updated = await db.update(
      'sync_peer',
      {'name': name, 'public_key': publicKey},
      where: 'peer_id = ?',
      whereArgs: [id],
    );
    if (updated == 0) {
      await db.insert('sync_peer', {
        'peer_id': id,
        'name': name,
        'public_key': publicKey,
      });
    }
  }

  Future<void> recordSession(String id, VersionVector vector, DateTime at) =>
      db.update(
        'sync_peer',
        {
          'vv': jsonEncode(vector),
          'last_sync': at.millisecondsSinceEpoch,
          'last_error': null,
        },
        where: 'peer_id = ?',
        whereArgs: [id],
      );

  Future<void> recordError(String id, String error) => db.update(
    'sync_peer',
    {'last_error': error},
    where: 'peer_id = ?',
    whereArgs: [id],
  );

  /// The name this device shows for [id]; the other device is not told.
  Future<void> rename(String id, String name) => db.update(
    'sync_peer',
    {'name': name},
    where: 'peer_id = ?',
    whereArgs: [id],
  );

  /// "Forget this device": its next connection is refused.
  Future<void> forget(String id) =>
      db.delete('sync_peer', where: 'peer_id = ?', whereArgs: [id]);
}
