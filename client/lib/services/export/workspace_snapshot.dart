import 'package:Cephal/models/block.dart';

import 'package:sqflite/sqflite.dart';

/// One block with everything stored about it, and its children (FR-11.5).
class SnapshotBlock {
  SnapshotBlock({
    required this.id,
    required this.parentId,
    required this.type,
    this.rawType,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
    required this.content,
    this.properties = const {},
    this.tags = const [],
    this.links = const [],
    this.references = const [],
  });

  final String id;
  final String? parentId;
  final BlockType type;

  /// The stored name of a type of a newer version (`Block.rawType`).
  final String? rawType;

  /// The type as stored.
  String get typeName => typeNameOf(type, rawType);
  final double order;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The text of the block: a title for a note or folder, a file reference
  /// for an image or PDF, a URL for a bookmark.
  final String content;

  /// Key / value metadata (`extracted_text`, `system`, ...).
  final Map<String, String> properties;

  /// Tags written in the block, lowercase, without `#`.
  final List<String> tags;

  /// Ids of the notes this block links to with `[[Title]]`.
  final List<String> links;

  /// Ids of the blocks this block quotes with `((id))`.
  final List<String> references;

  final List<SnapshotBlock> children = [];
}

/// The whole workspace read from a database, as a tree. It feeds both
/// `cephal.json` and the Markdown files of the hybrid archive.
class WorkspaceSnapshot {
  WorkspaceSnapshot._(this.roots, this.byId);

  /// Blocks without a parent, ordered.
  final List<SnapshotBlock> roots;

  final Map<String, SnapshotBlock> byId;

  static Future<WorkspaceSnapshot> read(DatabaseExecutor db) async {
    final blocks = await db.rawQuery(
      'SELECT id, parent_id, type, "order" AS ord, created_at, updated_at '
      'FROM block ORDER BY "order", created_at, id',
    );
    final contents = <String, String>{
      for (final r in await db.query('block_content'))
        r['block_id'] as String: (r['content'] as String?) ?? '',
    };
    final properties = <String, Map<String, String>>{};
    for (final r in await db.query('block_property', orderBy: 'key')) {
      (properties[r['block_id'] as String] ??= {})[r['key'] as String] =
          r['value'] as String;
    }
    Map<String, List<String>> grouped(
      List<Map<String, Object?>> rows,
      String keyColumn,
      String valueColumn,
    ) {
      final out = <String, List<String>>{};
      for (final r in rows) {
        (out[r[keyColumn] as String] ??= []).add(r[valueColumn] as String);
      }
      for (final list in out.values) {
        list.sort();
      }
      return out;
    }

    final tags = grouped(await db.query('block_tags'), 'block_id', 'tag');
    final links = grouped(
      await db.query('links'),
      'source_block_id',
      'target_note_id',
    );
    final refs = grouped(
      await db.query('block_references'),
      'source_block_id',
      'target_block_id',
    );

    final byId = <String, SnapshotBlock>{};
    for (final r in blocks) {
      final id = r['id'] as String;
      byId[id] = SnapshotBlock(
        id: id,
        parentId: r['parent_id'] as String?,
        type: _typeOf(r['type'] as String?),
        rawType: BlockType.rawOf(r['type'] as String?),
        order: (r['ord'] as num).toDouble(),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          r['created_at'] as int,
          isUtc: true,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          r['updated_at'] as int,
          isUtc: true,
        ),
        content: contents[id] ?? '',
        properties: properties[id] ?? const {},
        tags: tags[id] ?? const [],
        links: links[id] ?? const [],
        references: refs[id] ?? const [],
      );
    }

    // `blocks` is already ordered, so children are appended in order. A block
    // whose parent is missing is shown at the top level rather than lost.
    final roots = <SnapshotBlock>[];
    for (final r in blocks) {
      final block = byId[r['id']]!;
      final parent = block.parentId == null ? null : byId[block.parentId];
      (parent?.children ?? roots).add(block);
    }
    return WorkspaceSnapshot._(roots, byId);
  }

  static BlockType _typeOf(String? name) => BlockType.parse(name);
}
