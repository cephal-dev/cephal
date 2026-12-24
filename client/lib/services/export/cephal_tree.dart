import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:Cephal/services/factories/id_factory.dart';

import 'package:sqflite/sqflite.dart';

/// `cephal.json`: the complete block tree as JSON (FR-11.5).
///
/// ```
/// {
///   "format": "cephal-tree", "formatVersion": 1, "dbVersion": 8,
///   "exportedAt": "<ISO 8601 UTC>",
///   "blocks": [ <block>, ... ]            // top level, in order
/// }
/// block = {
///   "id": "<uuid>", "type": "note|folder|paragraph|heading1|...",
///   "order": 1.5, "createdAt": "<ISO>", "updatedAt": "<ISO>",
///   "content": "<text>",
///   "properties": {"key": "value"},        // left out when empty
///   "tags": ["a/b"], "links": ["<note id>"], "references": ["<block id>"],
///   "children": [ <block>, ... ]
/// }
/// ```
///
/// It holds everything the SQLite file holds, so a workspace can be rebuilt
/// from it alone ([restoreInto]).
class CephalTree {
  CephalTree._();

  static const fileName = 'cephal.json';
  static const formatName = 'cephal-tree';
  static const formatVersion = 1;

  static Map<String, dynamic> toJson(
    WorkspaceSnapshot snapshot, {
    DateTime? now,
  }) => {
    'format': formatName,
    'formatVersion': formatVersion,
    'dbVersion': BlockDatabase.schemaVersion,
    'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'blocks': [for (final b in snapshot.roots) _blockToJson(b)],
  };

  static Map<String, dynamic> _blockToJson(SnapshotBlock b) => {
    'id': b.id,
    'type': b.typeName,
    'order': b.order,
    'createdAt': b.createdAt.toUtc().toIso8601String(),
    'updatedAt': b.updatedAt.toUtc().toIso8601String(),
    'content': b.content,
    if (b.properties.isNotEmpty) 'properties': b.properties,
    if (b.tags.isNotEmpty) 'tags': b.tags,
    if (b.links.isNotEmpty) 'links': b.links,
    if (b.references.isNotEmpty) 'references': b.references,
    if (b.children.isNotEmpty)
      'children': [for (final c in b.children) _blockToJson(c)],
  };

  /// Writes the tree into [db], a database with the Cephal tables (see
  /// [BlockDatabase.onCreate]). Throws [FormatException] when [json] is not a
  /// `cephal-tree` this version understands.
  static Future<void> restoreInto(
    Database db,
    Map<String, dynamic> json,
  ) async {
    if (json['format'] != formatName) {
      throw const FormatException('not a cephal-tree file');
    }
    final version = json['formatVersion'];
    if (version is! int || version > formatVersion) {
      throw FormatException('unsupported cephal-tree version: $version');
    }
    final roots = json['blocks'];
    if (roots is! List) throw const FormatException('"blocks" is missing');

    await db.transaction((txn) async {
      final batch = txn.batch();
      final seen = <String>{};
      // Links and references point at other blocks; they are added last, once
      // every id is known.
      final links = <(String, String)>[];
      final refs = <(String, String)>[];
      final searchable = <String, String>{};

      void visit(Object? raw, String? parentId) {
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('a block is not an object');
        }
        final id = raw['id'];
        if (id is! String || id.isEmpty || !seen.add(id)) {
          throw const FormatException('a block has no unique id');
        }
        final created = _time(raw['createdAt']);
        final updated = _time(raw['updatedAt']);
        batch.insert('block', {
          'id': id,
          'parent_id': parentId,
          'type': _type(raw['type']),
          'order': (raw['order'] as num?)?.toDouble() ?? 0.0,
          'created_at': created,
          'updated_at': updated,
        });
        final content = (raw['content'] as String?) ?? '';
        batch.insert('block_content', {
          'id': IdFactory.generate(),
          'block_id': id,
          'content': content,
          'created_at': created,
          'updated_at': updated,
        });
        final props = raw['properties'];
        if (props is Map) {
          props.forEach((k, v) {
            batch.insert('block_property', {
              'id': IdFactory.generate(),
              'block_id': id,
              'key': '$k',
              'value': '$v',
              'created_at': created,
              'updated_at': updated,
            });
          });
        }
        final type = BlockType.parse(_type(raw['type']));
        String? property(String key) =>
            props is Map ? props[key]?.toString() : null;
        searchable[id] =
            type == BlockType.unknown || type.isVault || type.isSecret
                ? ''
                : type.isAttachment
                ? SearchIndex.attachmentText(
                  name: property(BlockPropertyDatabase.keyFileName),
                  extracted: property(BlockPropertyDatabase.keyExtractedText),
                )
                : content;
        for (final tag in _strings(raw['tags'])) {
          batch.insert('block_tags', {
            'block_id': id,
            'tag': tag,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        for (final target in _strings(raw['links'])) {
          links.add((id, target));
        }
        for (final target in _strings(raw['references'])) {
          refs.add((id, target));
        }
        final children = raw['children'];
        if (children is List) {
          for (final child in children) {
            visit(child, id);
          }
        }
      }

      for (final root in roots) {
        visit(root, null);
      }
      for (final (source, target) in links) {
        // A link to a note that is not in the file is dropped.
        if (!seen.contains(target)) continue;
        batch.insert('links', {
          'id': IdFactory.generate(),
          'source_block_id': source,
          'target_note_id': target,
          'created_at': DateTime.now().millisecondsSinceEpoch,
        });
      }
      // A reference may outlive its target, so it is kept even when the
      // target is not in the file.
      for (final (source, target) in refs) {
        batch.insert('block_references', {
          'source_block_id': source,
          'target_block_id': target,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
      await SearchIndex.setAll(txn, searchable);
    });
  }

  static int _time(Object? iso) {
    final parsed = iso is String ? DateTime.tryParse(iso) : null;
    return (parsed ?? DateTime.now()).millisecondsSinceEpoch;
  }

  /// The stored name of a block's type: a type of a newer version is kept
  /// as it is (sync design §7.7), a missing one is a paragraph.
  static String _type(Object? name) =>
      name is String && name.isNotEmpty && name != BlockType.unknown.name
          ? name
          : BlockType.paragraph.name;

  static Iterable<String> _strings(Object? value) =>
      value is List ? value.whereType<String>() : const [];
}
