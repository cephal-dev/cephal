import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// A note of the Templates folder (FR-6.7).
class NoteTemplate {
  const NoteTemplate(this.id, this.title);
  final String id;
  final String title;
}

/// Templates (FR-6.7) are ordinary notes kept in a `Templates` folder (found by
/// its `system = templates` property, so it can be renamed or moved). A new
/// note made from one gets a copy of its blocks (new ids) and of the
/// properties the user gave it, `type` included: a note type is an ordinary
/// property. `{{date}}`, `{{time}}` and `{{title}}` are filled in.
class TemplateService {
  TemplateService._();
  static final TemplateService instance = TemplateService._();

  static const folderName = 'Templates';
  static const systemValue = 'templates';
  static const _dailyKey = 'daily_note_template';

  /// SQL for the ids of the Templates folder and everything under it, to put
  /// before a query as `WITH RECURSIVE $templateTreeSql SELECT ...` and use as
  /// `NOT IN (SELECT id FROM template_tree)`.
  static const templateTreeSql = '''
    template_tree(id) AS (
      SELECT block_id FROM block_property
      WHERE key = 'system' AND value = 'templates'
      UNION
      SELECT b.id FROM block b JOIN template_tree t ON b.parent_id = t.id
    )
  ''';

  SharedPreferences? _prefs;

  Future<Database> get _db => BlockDatabase.instance.database;

  /// The id of the Templates folder, made at the root if there is none.
  Future<String> ensureFolder() async {
    final db = await _db;
    return db.transaction(_ensureFolderIn);
  }

  Future<String> _ensureFolderIn(Transaction txn) async {
    final existing = await BlockPropertyDatabase.findBlockWith(
      txn,
      BlockPropertyDatabase.keySystem,
      systemValue,
    );
    if (existing != null) return existing;
    final folder = BlockFactory.create(
      type: BlockType.folder,
      id: await BlockDatabase.freeId(txn, IdFactory.system(systemValue)),
      order: await _nextOrder(txn, null),
    );
    await BlockDatabase.instance.insertBlock(folder, txn: txn);
    await BlockContentDatabase.instance.insertBlockContent(
      BlockContentFactory.create(blockId: folder.id, content: folderName),
      folder,
      txn: txn,
    );
    await BlockPropertyDatabase.setValue(
      txn,
      folder.id,
      BlockPropertyDatabase.keySystem,
      systemValue,
    );
    return folder.id;
  }

  /// The id of the Templates folder, or null when there is none yet.
  Future<String?> folderId() async => BlockPropertyDatabase.findBlockWith(
    await _db,
    BlockPropertyDatabase.keySystem,
    systemValue,
  );

  /// The notes of the Templates folder (sub-folders included), by title.
  Future<List<NoteTemplate>> list() async {
    final rows = await (await _db).rawQuery('''
      WITH RECURSIVE $templateTreeSql
      SELECT b.id AS id, bc.content AS title FROM block b
      LEFT JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'note' AND b.id IN (SELECT id FROM template_tree)
    ''');
    return [
      for (final r in rows)
        NoteTemplate(r['id'] as String, ((r['title'] as String?) ?? '').trim()),
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// The template the daily note is made from (FR-4.11), or null for none.
  /// A template deleted since counts as none.
  Future<String?> dailyTemplate() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final id = prefs.getString(_dailyKey);
      if (id == null) return null;
      final block = await BlockDatabase.instance.getBlockById(id);
      return block?.type == BlockType.note ? id : null;
    } catch (e) {
      debugPrint('Reading the daily note template failed: $e');
      return null;
    }
  }

  Future<void> setDailyTemplate(String? templateId) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    if (templateId == null) {
      await prefs.remove(_dailyKey);
    } else {
      await prefs.setString(_dailyKey, templateId);
    }
  }

  static final _placeholder = RegExp(
    r'\{\{\s*(date|time|title)\s*\}\}',
    caseSensitive: false,
  );

  /// [text] with `{{date}}` (2026-11-24), `{{time}}` (14:05) and `{{title}}`
  /// (the new note's title) filled in.
  static String fill(String text, {required DateTime now, String title = ''}) {
    if (!text.contains('{{')) return text;
    String two(int n) => n.toString().padLeft(2, '0');
    return text.replaceAllMapped(_placeholder, (m) {
      return switch (m[1]!.toLowerCase()) {
        'date' =>
          '${now.year.toString().padLeft(4, '0')}-'
              '${two(now.month)}-${two(now.day)}',
        'time' => '${two(now.hour)}:${two(now.minute)}',
        _ => title,
      };
    });
  }

  /// Makes a note in [parentId] (the root when null) from [templateId]: titled
  /// with the template's title filled in (a title taken gets `(2)`), with a
  /// copy of its blocks and properties. Returns the new note's id.
  Future<String> createNote(
    String templateId, {
    String? parentId,
    DateTime? now,
  }) async {
    final time = now ?? DateTime.now();
    final db = await _db;
    final id = await db.transaction((txn) async {
      final rows = await txn.query(
        'block_content',
        columns: ['content'],
        where: 'block_id = ?',
        whereArgs: [templateId],
      );
      final name = rows.isEmpty ? '' : (rows.first['content'] as String?) ?? '';
      final filled = fill(name, now: time).trim();
      final title =
          filled.isEmpty ? '' : await NoteTitles.uniqueTitle(txn, filled);

      final note = BlockFactory.create(
        type: BlockType.note,
        parent: parentId,
        order: await _nextOrder(txn, parentId),
      );
      await BlockDatabase.instance.insertBlock(note, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: note.id, content: title),
        note,
        txn: txn,
      );
      final heading = BlockFactory.create(
        type: BlockType.heading1,
        parent: note.id,
        order: 0,
      );
      await BlockDatabase.instance.insertBlock(heading, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: heading.id, content: title),
        heading,
        txn: txn,
      );
      await applyIn(
        txn,
        templateId: templateId,
        noteId: note.id,
        now: time,
        title: title,
      );
      return note.id;
    });
    return id;
  }

  /// Copies the blocks of [templateId] (all but its title) under [noteId],
  /// after its title, and the properties the user gave the template that the
  /// note does not have yet. Tags, references and links of the copies are
  /// indexed. When the template has no blocks, one empty paragraph is added.
  /// [idOf] gives the id of the copy at an order (fixed ids of a daily note,
  /// sync design §5.6); random ids without it.
  Future<void> applyIn(
    Transaction txn, {
    required String templateId,
    required String noteId,
    required DateTime now,
    required String title,
    String Function(int index)? idOf,
  }) async {
    final rows = await txn.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
      SELECT b.id AS id, b.parent_id AS parent_id, b.type AS type,
             b."order" AS ord, bc.content AS content
      FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id
      LEFT JOIN block_content bc ON bc.block_id = b.id
      ORDER BY b."order" ASC, b.id ASC
    ''',
      [templateId],
    );
    // Every block at any depth, each after its parent (FR-3.28).
    final children = NoteTree.documentOrder(
      templateId,
      rows,
      id: (r) => r['id'] as String,
      parent: (r) => r['parent_id'] as String?,
    );
    // The first heading is the template's own title.
    final body = [...children];
    if (body.isNotEmpty && body.first['type'] == BlockType.heading1.name) {
      body.removeAt(0);
    }

    final tags = <String, List<String>>{};
    final refs = <String, List<String>>{};
    final linked = <(String, String)>[];
    var order = 1.0;
    // The new id of each copied block, for the nested ones' parents.
    final copied = <String, String>{};
    if (body.isEmpty) {
      body.add({'type': BlockType.paragraph.name, 'content': ''});
    }
    // A table's columns and rows get their ids first: its cells' ids come
    // from them (FR-3.24, `docs/TABLE_DESIGN.md` §2.2).
    final partIds = <String, String>{};
    var at = order;
    for (final row in body) {
      final type = BlockType.values.asNameMap()[row['type']];
      if (type == null || type == BlockType.note || type == BlockType.folder) {
        continue;
      }
      final oldId = row['id'] as String?;
      if (oldId != null &&
          (type == BlockType.tableColumn || type == BlockType.tableRow)) {
        partIds[oldId] = idOf?.call(at.toInt()) ?? IdFactory.generate();
      }
      at++;
    }
    final cellIds = TableTree.remapIds([
      for (final row in body)
        if (row['id'] case final String id)
          (
            id,
            row['parent_id'] as String?,
            BlockType.values.asNameMap()[row['type']] ?? BlockType.paragraph,
          ),
    ], (id) => partIds[id]);
    for (final row in body) {
      final type = BlockType.values.asNameMap()[row['type']];
      if (type == null || type == BlockType.note || type == BlockType.folder) {
        continue;
      }
      final block = BlockFactory.create(
        id:
            partIds[row['id']] ??
            cellIds[row['id']] ??
            idOf?.call(order.toInt()),
        type: type,
        parent: copied[row['parent_id']] ?? noteId,
        order: order++,
      );
      final oldId = row['id'] as String?;
      if (oldId != null) copied[oldId] = block.id;
      final raw = (row['content'] as String?) ?? '';
      // A file reference or a code block is copied as it is.
      final text =
          type.isVerbatim || type.isAttachment
              ? raw
              : fill(raw, now: now, title: title);
      await BlockDatabase.instance.insertBlock(block, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: block.id, content: text),
        block,
        txn: txn,
      );
      if (type.isVerbatim) continue;
      tags[block.id] = BlockParser.extractTags(text);
      refs[block.id] = BlockParser.extractBlockRefIds(text);
      if (text.contains('[[')) linked.add((block.id, text));
    }
    await TagDatabase.syncTags(txn, tags);
    await BlockReferenceDatabase.syncRefs(txn, refs);
    for (final (blockId, text) in linked) {
      await LinkDatabase.resyncLinks(txn, blockId, text);
    }

    final own = await BlockPropertyDatabase.userValues(txn, noteId);
    final wanted = {for (final k in own.keys) k.toLowerCase()};
    final properties = await BlockPropertyDatabase.userValues(txn, templateId);
    for (final MapEntry(:key, :value) in properties.entries) {
      if (wanted.contains(key.toLowerCase())) continue;
      await BlockPropertyDatabase.setValue(
        txn,
        noteId,
        key,
        fill(value, now: now, title: title),
      );
    }
  }

  static Future<double> _nextOrder(
    DatabaseExecutor db,
    String? parentId,
  ) async {
    final rows = await db.rawQuery(
      parentId == null
          ? 'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL'
          : 'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
      [if (parentId != null) parentId],
    );
    return ((rows.first['m'] as num?)?.toDouble() ?? 0) + 1;
  }
}
