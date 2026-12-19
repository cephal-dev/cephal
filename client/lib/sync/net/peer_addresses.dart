import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// Where a paired device was last reached: its addresses, most recent
/// first, and the port it listened on. Kept on this device only, in
/// `sync_meta`, so that it can be reached when its announcement does not
/// come or is stale (#236).
class PeerAddress {
  const PeerAddress(this.addresses, this.port);

  final List<String> addresses;
  final int? port;

  static const keep = 6;

  Map<String, Object?> toJson() => {'a': addresses, 'p': port};

  static PeerAddress? parse(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return PeerAddress([
        for (final a in json['a'] as List<Object?>? ?? const [])
          if (a is String && a.isNotEmpty) a,
      ], json['p'] as int?);
    } catch (_) {
      return null;
    }
  }

  /// [addresses] first, then those already known, at most [keep]; the port
  /// is kept when [port] is null.
  PeerAddress merged(List<String> addresses, int? port) => PeerAddress(
    [
      ...{...addresses, ...this.addresses},
    ].take(keep).toList(),
    port ?? this.port,
  );
}

class PeerAddresses {
  PeerAddresses(this.db);

  final Database db;

  static const _prefix = 'peer_addr:';

  Future<Map<String, PeerAddress>> all() async => {
    for (final r in await db.query(
      'sync_meta',
      // Not LIKE: `_` is one of its wildcards.
      where: 'substr(key, 1, ${_prefix.length}) = ?',
      whereArgs: [_prefix],
    ))
      if (PeerAddress.parse(r['value'] as String?) case final a?)
        (r['key'] as String).substring(_prefix.length): a,
  };

  Future<PeerAddress> remember(
    String id,
    List<String> addresses,
    int? port,
  ) async {
    final rows = await db.query(
      'sync_meta',
      where: 'key = ?',
      whereArgs: ['$_prefix$id'],
    );
    final before =
        PeerAddress.parse(rows.firstOrNull?['value'] as String?) ??
        const PeerAddress([], null);
    final now = before.merged(addresses, port);
    await db.insert('sync_meta', {
      'key': '$_prefix$id',
      'value': jsonEncode(now.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return now;
  }

  Future<void> forget(String id) =>
      db.delete('sync_meta', where: 'key = ?', whereArgs: ['$_prefix$id']);
}
