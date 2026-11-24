import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:sqflite/sqflite.dart';

/// A note or folder pinned to the top of the home screen (FR-4.10).
class PinnedItem {
  const PinnedItem({
    required this.id,
    required this.type,
    required this.title,
    required this.parentId,
    required this.order,
  });

  final String id;
  final BlockType type;
  final String title;
  final String? parentId;

  /// Its place in the pinned section, set by the user.
  final double order;

  bool get isFolder => type == BlockType.folder;
}

/// Pins are stored with the item, as its `pinned` property whose value is its
/// place in the section (FR-4.10). A pin is no copy: an item moved to the
/// trash takes its properties with it, so it leaves the section and comes back
/// when restored.
class PinService {
  PinService._();
  static final PinService instance = PinService._();

  Future<Database> get _db => BlockDatabase.instance.database;

  /// The pinned notes and folders, in the order of the section.
  Future<List<PinnedItem>> list() async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT b.id AS id, b.type AS type, b.parent_id AS parent_id,
             bc.content AS title, p.value AS pin
      FROM block_property p
      JOIN block b ON b.id = p.block_id
      LEFT JOIN block_content bc ON bc.block_id = b.id
      WHERE p.key = ? AND b.type IN ('note', 'folder')
    ''',
      [BlockPropertyDatabase.keyPinned],
    );
    final items = [
      for (final r in rows)
        PinnedItem(
          id: r['id'] as String,
          type: BlockType.values.byName(r['type'] as String),
          title: (r['title'] as String?) ?? '',
          parentId: r['parent_id'] as String?,
          order: double.tryParse(r['pin'] as String) ?? 0,
        ),
    ]..sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.title.compareTo(b.title);
    });
    return items;
  }

  Future<bool> isPinned(String blockId) async =>
      await BlockPropertyDatabase.getValue(
        await _db,
        blockId,
        BlockPropertyDatabase.keyPinned,
      ) !=
      null;

  /// Pins [blockId] at the end of the section.
  Future<void> pin(String blockId) async {
    final db = await _db;
    final rows = await db.query(
      'block_property',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [BlockPropertyDatabase.keyPinned],
    );
    var last = -1.0;
    for (final r in rows) {
      final order = double.tryParse(r['value'] as String) ?? 0;
      if (order > last) last = order;
    }
    await BlockPropertyDatabase.setValue(
      db,
      blockId,
      BlockPropertyDatabase.keyPinned,
      '${last + 1}',
    );
  }

  Future<void> unpin(String blockId) async {
    await (await _db).delete(
      'block_property',
      where: 'block_id = ? AND key = ?',
      whereArgs: [blockId, BlockPropertyDatabase.keyPinned],
    );
  }

  /// Gives the section the order of [ids].
  Future<void> reorder(List<String> ids) async {
    final db = await _db;
    await db.transaction((txn) async {
      for (var i = 0; i < ids.length; i++) {
        await txn.update(
          'block_property',
          {'value': '$i', 'updated_at': DateTime.now().millisecondsSinceEpoch},
          where: 'block_id = ? AND key = ?',
          whereArgs: [ids[i], BlockPropertyDatabase.keyPinned],
        );
      }
    });
  }
}
