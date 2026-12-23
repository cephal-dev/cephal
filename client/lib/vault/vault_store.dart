import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:sqflite/sqflite.dart';

/// One encrypted version of an item, as stored.
typedef StoredRevision = ({String item, String id, Uint8List envelope});

/// The vault in the database (vault design §3): blocks, so that it syncs, is
/// in the backups and survives older versions of Cephal like anything else.
/// It sees ciphertext only.
///
/// Its blocks get no search entry, tag, link or reference: nothing but this
/// class and the sync reads them.
class VaultStore {
  const VaultStore(this.db);

  final Database db;

  static Future<void> _insert(
    DatabaseExecutor txn, {
    required String id,
    required String? parent,
    required BlockType type,
    required String content,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await txn.insert('block', {
      'id': id,
      'parent_id': parent,
      'type': type.name,
      // The time orders them; the versions say themselves what they follow.
      'order': now.toDouble(),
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
  }

  /// The vaults, the oldest first: two when two devices each made one before
  /// they met.
  Future<List<String>> vaults() async => [
    for (final r in await db.query(
      'block',
      columns: ['id'],
      where: 'type = ?',
      whereArgs: [BlockType.vault.name],
      orderBy: 'created_at, id',
    ))
      r['id'] as String,
  ];

  Future<VaultHeader?> header(String vault) async {
    final rows = await db.query(
      'block_content',
      columns: ['content'],
      where: 'block_id = ?',
      whereArgs: [vault],
    );
    if (rows.isEmpty) return null;
    return VaultHeader.decode(rows.first['content'] as String? ?? '');
  }

  /// Writes a new vault, or the header of one that changed.
  Future<void> writeHeader(VaultHeader header) => db.transaction((txn) async {
    final content = header.encode();
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = await txn.update(
      'block_content',
      {'content': content, 'updated_at': now},
      where: 'block_id = ?',
      whereArgs: [header.vaultId],
    );
    if (changed > 0) return;
    await _insert(
      txn,
      id: header.vaultId,
      parent: null,
      type: BlockType.vault,
      content: content,
    );
  });

  /// Every version of every item of [vault]. A version that is not even
  /// base64 is left out.
  Future<List<StoredRevision>> revisions(String vault) async {
    final out = <StoredRevision>[];
    for (final r in await db.rawQuery(
      '''
      SELECT r.id, r.parent_id AS item, c.content
      FROM block i
      JOIN block r ON r.parent_id = i.id AND r.type = ?
      JOIN block_content c ON c.block_id = r.id
      WHERE i.parent_id = ? AND i.type = ?
      ''',
      [BlockType.vaultRevision.name, vault, BlockType.vaultItem.name],
    )) {
      try {
        out.add((
          item: r['item'] as String,
          id: r['id'] as String,
          envelope: base64Decode(r['content'] as String? ?? ''),
        ));
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  /// Adds one version of an item, and the item when it is new.
  Future<void> addRevision(String vault, StoredRevision revision) =>
      db.transaction((txn) async {
        final known = await txn.query(
          'block',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [revision.item],
        );
        if (known.isEmpty) {
          await _insert(
            txn,
            id: revision.item,
            parent: vault,
            type: BlockType.vaultItem,
            content: '',
          );
        }
        await _insert(
          txn,
          id: revision.id,
          parent: revision.item,
          type: BlockType.vaultRevision,
          content: base64Encode(revision.envelope),
        );
      });

  /// The place where [device] asks for the key of [vault] and is given it:
  /// one block per device, so that asking twice is asking once.
  static String accessId(String vault, String device) =>
      IdFactory.named('vault-access:$vault:$device');

  /// What was written for each device that asks for the key of [vault].
  Future<List<({String id, Map<String, Object?> content})>> access(
    String vault,
  ) async {
    final out = <({String id, Map<String, Object?> content})>[];
    for (final r in await db.rawQuery(
      '''
      SELECT b.id, c.content FROM block b
      JOIN block_content c ON c.block_id = b.id
      WHERE b.parent_id = ? AND b.type = ? ORDER BY b.id
      ''',
      [vault, BlockType.vaultAccess.name],
    )) {
      try {
        final content = jsonDecode(r['content'] as String? ?? '');
        if (content is Map<String, Object?>) {
          out.add((id: r['id'] as String, content: content));
        }
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  Future<void> writeAccess(
    String vault,
    String device,
    Map<String, Object?> content,
  ) => db.transaction((txn) async {
    final id = accessId(vault, device);
    final text = jsonEncode(content);
    final changed = await txn.update(
      'block_content',
      {'content': text, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'block_id = ?',
      whereArgs: [id],
    );
    if (changed > 0) return;
    await _insert(
      txn,
      id: id,
      parent: vault,
      type: BlockType.vaultAccess,
      content: text,
    );
  });

  /// Erases [ids], items or versions, with what is under them.
  Future<void> erase(Iterable<String> ids) => db.transaction((txn) async {
    for (final id in ids) {
      for (final table in ['block_content', 'block']) {
        final column = table == 'block' ? 'id' : 'block_id';
        await txn.delete(
          table,
          where:
              '$column = ? OR $column IN '
              '(SELECT id FROM block WHERE parent_id = ?)',
          whereArgs: [id, id],
        );
      }
    }
  });
}
