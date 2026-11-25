import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_reminders.dart';

import 'package:sqflite/sqflite.dart';

/// One item of the trash: a block with everything under it (FR-2.13).
class TrashItem {
  const TrashItem({
    required this.id,
    required this.blockId,
    required this.type,
    required this.title,
    required this.place,
    required this.blockCount,
    required this.deletedAt,
  });

  /// Identifies the entry in the trash (not the block).
  final String id;

  /// The id of the deleted block, kept when it is restored.
  final String blockId;
  final BlockType type;

  /// What to show: a title, a file name, a URL or the start of a text.
  final String title;

  /// Where it was, as `Folder / Note`; empty at the top level.
  final String place;

  /// How many blocks the item holds, itself included.
  final int blockCount;
  final DateTime deletedAt;

  /// When the item is erased for good.
  DateTime get expiresAt => deletedAt.add(TrashService.retention);
}

/// What came back from the trash.
class RestoredItem {
  const RestoredItem({
    required this.blockId,
    required this.parentId,
    this.renamed = const [],
    this.inNewNote = false,
  });

  final String blockId;
  final String? parentId;

  /// Notes that got another title because theirs had been taken meanwhile,
  /// as (old title, new title).
  final List<(String, String)> renamed;

  /// The note the block belonged to is gone: it was put in a new note.
  final bool inNewNote;
}

/// The trash (FR-2.13). Deleting a note, a folder or a media block does not
/// erase it: it is written, with everything under it, into `trash_item` and
/// its rows are removed from the live tables. Search, backlinks, tags, graphs
/// and exports therefore never see it, and no query needs to know about it.
/// Restoring writes the rows back with the same ids. After [retention] the
/// item is erased for good, and its attachments with it.
class TrashService {
  TrashService._();
  static final TrashService instance = TrashService._();

  /// How long an item stays in the trash.
  static const retention = Duration(days: 30);

  /// Blocks that can sit at the top of a folder: a restored one with a missing
  /// parent goes to the root. Anything else belongs to a note.
  static const _homeTypes = {
    BlockType.note,
    BlockType.folder,
    BlockType.webbookmark,
    BlockType.image,
    BlockType.document,
  };

  Future<Database> get _db => BlockDatabase.instance.database;

  static Future<void> onCreate(DatabaseExecutor db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS trash_item (
        id TEXT PRIMARY KEY,
        block_id TEXT NOT NULL,
        parent_id TEXT,
        parent_type TEXT,
        block_order DOUBLE NOT NULL,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        place TEXT NOT NULL,
        block_count INTEGER NOT NULL,
        deleted_at INTEGER NOT NULL,
        payload TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS trash_attachment (
        item_id TEXT NOT NULL,
        reference TEXT NOT NULL,
        FOREIGN KEY (item_id) REFERENCES trash_item(id) ON DELETE CASCADE
      );
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_trash_attachment_ref '
      'ON trash_attachment(reference)',
    );
  }

  // ---------------------------------------------------------------------------
  // Deleting
  // ---------------------------------------------------------------------------

  /// Moves [blockId] and everything under it to the trash.
  Future<TrashItem> moveToTrash(String blockId, {DateTime? now}) async {
    final db = await _db;
    final item = await db.transaction(
      (txn) => moveToTrashIn(txn, blockId, now: now),
    );
    // Tasks in what was deleted are no longer reminded of (FR-3.22).
    TaskReminders.requestResync();
    return item;
  }

  /// Same, inside the transaction of the caller (a note being saved).
  Future<TrashItem> moveToTrashIn(
    Transaction txn,
    String blockId, {
    DateTime? now,
  }) async {
    final rows = await txn.rawQuery(
      '''
      WITH RECURSIVE subtree AS (
        SELECT id FROM block WHERE id = ?
        UNION ALL
        SELECT b.id FROM block b INNER JOIN subtree s ON b.parent_id = s.id
      )
      SELECT b.* FROM block b JOIN subtree s ON s.id = b.id
    ''',
      [blockId],
    );
    final root = rows.where((r) => r['id'] == blockId).firstOrNull;
    if (root == null) throw StateError('no block $blockId');
    final ids = [for (final r in rows) r['id'] as String];

    final contents = <String, String>{};
    final properties = <String, Map<String, String>>{};
    final tags = <String, List<String>>{};
    final references = <String, List<String>>{};
    for (final chunk in _chunks(ids)) {
      final marks = List.filled(chunk.length, '?').join(',');
      for (final r in await txn.rawQuery(
        'SELECT block_id, content FROM block_content '
        'WHERE block_id IN ($marks)',
        chunk,
      )) {
        contents[r['block_id'] as String] = (r['content'] as String?) ?? '';
      }
      for (final r in await txn.rawQuery(
        'SELECT block_id, key, value FROM block_property '
        'WHERE block_id IN ($marks)',
        chunk,
      )) {
        (properties[r['block_id'] as String] ??= {})[r['key'] as String] =
            r['value'] as String;
      }
      for (final r in await txn.rawQuery(
        'SELECT block_id, tag FROM block_tags WHERE block_id IN ($marks)',
        chunk,
      )) {
        (tags[r['block_id'] as String] ??= []).add(r['tag'] as String);
      }
      for (final r in await txn.rawQuery(
        'SELECT source_block_id, target_block_id FROM block_references '
        'WHERE source_block_id IN ($marks)',
        chunk,
      )) {
        (references[r['source_block_id'] as String] ??= []).add(
          r['target_block_id'] as String,
        );
      }
    }

    final payload = jsonEncode({
      'formatVersion': 1,
      'root': blockId,
      'blocks': [
        for (final r in rows)
          {
            'id': r['id'],
            'parentId': r['parent_id'],
            'type': r['type'],
            'order': r['order'],
            'createdAt': r['created_at'],
            'updatedAt': r['updated_at'],
            'content': contents[r['id']] ?? '',
            if (properties[r['id']] != null) 'properties': properties[r['id']],
            if (tags[r['id']] != null) 'tags': tags[r['id']],
            if (references[r['id']] != null) 'references': references[r['id']],
          },
      ],
    });

    final type = _typeOf(root['type'] as String?);
    final parentId = root['parent_id'] as String?;
    final itemId = IdFactory.generate();
    final when = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final title = _titleOf(type, contents[blockId] ?? '');
    final place = await _placeOf(txn, parentId);
    await txn.insert('trash_item', {
      'id': itemId,
      'block_id': blockId,
      'parent_id': parentId,
      'parent_type': await _typeName(txn, parentId),
      'block_order': (root['order'] as num).toDouble(),
      'type': type.name,
      'title': title,
      'place': place,
      'block_count': rows.length,
      'deleted_at': when,
      'payload': payload,
    });
    // The files stay until the item is purged.
    for (final r in rows) {
      final t = _typeOf(r['type'] as String?);
      final content = contents[r['id']] ?? '';
      if ((t == BlockType.image || t == BlockType.document) &&
          AttachmentStore.isManaged(content)) {
        await txn.insert('trash_attachment', {
          'item_id': itemId,
          'reference': content,
        });
      }
    }

    // Out of the live tables. Dependent rows are deleted by hand rather than
    // left to the cascade, and links into the subtree go too: they are worked
    // out again when it comes back.
    for (final chunk in _chunks(ids)) {
      final marks = List.filled(chunk.length, '?').join(',');
      await txn.rawDelete(
        'DELETE FROM block_content_fts WHERE block_id IN ($marks)',
        chunk,
      );
      await txn.rawDelete(
        'DELETE FROM links WHERE source_block_id IN ($marks) '
        'OR target_note_id IN ($marks)',
        [...chunk, ...chunk],
      );
      for (final table in const [
        'block_content',
        'block_tags',
        'block_property',
      ]) {
        await txn.rawDelete(
          'DELETE FROM $table WHERE block_id IN ($marks)',
          chunk,
        );
      }
      await txn.rawDelete(
        'DELETE FROM block_references WHERE source_block_id IN ($marks)',
        chunk,
      );
      await txn.rawDelete('DELETE FROM block WHERE id IN ($marks)', chunk);
    }

    return TrashItem(
      id: itemId,
      blockId: blockId,
      type: type,
      title: title,
      place: place,
      blockCount: rows.length,
      deletedAt: DateTime.fromMillisecondsSinceEpoch(when),
    );
  }

  // ---------------------------------------------------------------------------
  // Listing
  // ---------------------------------------------------------------------------

  /// Everything in the trash, the most recently deleted first.
  Future<List<TrashItem>> list() async {
    final db = await _db;
    final rows = await db.query(
      'trash_item',
      columns: [
        'id',
        'block_id',
        'type',
        'title',
        'place',
        'block_count',
        'deleted_at',
      ],
      orderBy: 'deleted_at DESC, id',
    );
    return [for (final r in rows) _item(r)];
  }

  Future<int> count() async {
    final db = await _db;
    final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM trash_item');
    return rows.first['n'] as int;
  }

  TrashItem _item(Map<String, Object?> r) => TrashItem(
    id: r['id'] as String,
    blockId: r['block_id'] as String,
    type: _typeOf(r['type'] as String?),
    title: r['title'] as String,
    place: r['place'] as String,
    blockCount: r['block_count'] as int,
    deletedAt: DateTime.fromMillisecondsSinceEpoch(r['deleted_at'] as int),
  );

  // ---------------------------------------------------------------------------
  // Restoring
  // ---------------------------------------------------------------------------

  /// Puts an item back where it was, with its ids, tags, references and links.
  ///
  /// If the place is gone, a folder or note goes to the root, and a block of a
  /// note goes into a new note. A note whose title was taken meanwhile gets
  /// `Title (2)`.
  Future<RestoredItem> restore(String itemId) async {
    final db = await _db;
    late RestoredItem result;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'trash_item',
        where: 'id = ?',
        whereArgs: [itemId],
      );
      if (rows.isEmpty) throw StateError('no trash item $itemId');
      final item = rows.first;
      final payload = jsonDecode(item['payload'] as String) as Map;
      final rootId = payload['root'] as String;
      final blocks = [
        for (final b in payload['blocks'] as List) Map<String, Object?>.from(b),
      ];
      final rootType = _typeOf(item['type'] as String?);

      // Where it goes.
      var parentId = item['parent_id'] as String?;
      var order = (item['block_order'] as num).toDouble();
      var inNewNote = false;
      final parentGone = parentId != null && !await _exists(txn, parentId);
      if (parentGone) parentId = null;
      final belongsToNote =
          item['parent_type'] == BlockType.note.name ||
          !_homeTypes.contains(rootType);
      if (parentId == null && belongsToNote) {
        // The note it was in is gone: keep the block in a note of its own.
        final title = await NoteTitles.uniqueTitle(txn, 'Restored blocks');
        final note = BlockFactory.create(type: BlockType.note, order: 0);
        await _insertBlock(txn, note, title, const {});
        final heading = BlockFactory.create(
          type: BlockType.heading1,
          parent: note.id,
          order: 0,
        );
        await _insertBlock(txn, heading, title, const {});
        parentId = note.id;
        order = 1;
        inNewNote = true;
      } else if (parentGone) {
        // Back at the root, after what is there now.
        order = await _nextOrder(txn);
      }

      // A restored note must not take a title that is used now.
      final renamed = <(String, String)>[];
      for (final b in blocks) {
        if (b['type'] != BlockType.note.name) continue;
        final title = ((b['content'] as String?) ?? '').trim();
        if (title.isEmpty) continue;
        if (await NoteTitles.findNoteByTitle(txn, title) == null) continue;
        final fresh = await NoteTitles.uniqueTitle(txn, title);
        b['content'] = fresh;
        final heading =
            blocks.where((c) => c['parentId'] == b['id']).toList()..sort(
              (x, y) => (x['order'] as num).compareTo((y['order'] as num)),
            );
        if (heading.isNotEmpty && heading.first['content'] == title) {
          heading.first['content'] = fresh;
        }
        renamed.add((title, fresh));
      }

      // The rows, parents first (the payload is in that order).
      for (final b in blocks) {
        final id = b['id'] as String;
        final isRoot = id == rootId;
        final block = Block(
          id: id,
          parentId: isRoot ? parentId : b['parentId'] as String?,
          type: _typeOf(b['type'] as String?),
          order: isRoot ? order : (b['order'] as num).toDouble(),
          createdAt: DateTime.fromMillisecondsSinceEpoch(b['createdAt'] as int),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(b['updatedAt'] as int),
        );
        final props = {
          for (final e in ((b['properties'] as Map?) ?? const {}).entries)
            '${e.key}': '${e.value}',
        };
        await _insertBlock(txn, block, (b['content'] as String?) ?? '', props);
        for (final tag in (b['tags'] as List?) ?? const []) {
          await txn.insert('block_tags', {
            'block_id': id,
            'tag': tag,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        for (final target in (b['references'] as List?) ?? const []) {
          await txn.insert('block_references', {
            'source_block_id': id,
            'target_block_id': target,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }

      // Links are worked out from the text, as a save does: the ones written
      // in the restored blocks, and the ones elsewhere that name a restored
      // note.
      for (final b in blocks) {
        if (b['type'] == BlockType.code.name) continue;
        final text = (b['content'] as String?) ?? '';
        if (text.contains('[[')) {
          await LinkDatabase.resyncLinks(txn, b['id'] as String, text);
        }
      }
      for (final b in blocks) {
        if (b['type'] != BlockType.note.name) continue;
        final title = ((b['content'] as String?) ?? '').trim();
        if (title.isEmpty) continue;
        final linking = await txn.rawQuery(
          "SELECT block_id, content FROM block_content "
          "WHERE content LIKE ? ESCAPE '\\'",
          ['%[[${_likeEscape(title)}]]%'],
        );
        for (final r in linking) {
          await LinkDatabase.resyncLinks(
            txn,
            r['block_id'] as String,
            r['content'] as String,
          );
        }
      }

      await txn.delete('trash_item', where: 'id = ?', whereArgs: [itemId]);
      result = RestoredItem(
        blockId: rootId,
        parentId: parentId,
        renamed: renamed,
        inNewNote: inNewNote,
      );
    });
    TaskReminders.requestResync();
    // An open editor of the note the block came back to shows it.
    if (result.parentId != null) {
      RefactoringEvents.emit(NotesRefactored(changed: {result.parentId!}));
    }
    return result;
  }

  /// [blockId] is back in its note after a save put it in the trash (an undo
  /// in the editor, FR-3.6): its item goes, without touching its files, which
  /// the block uses again.
  Future<void> forgetBlockIn(DatabaseExecutor txn, String blockId) async {
    await txn.rawDelete(
      'DELETE FROM trash_attachment WHERE item_id IN '
      '(SELECT id FROM trash_item WHERE block_id = ?)',
      [blockId],
    );
    await txn.delete('trash_item', where: 'block_id = ?', whereArgs: [blockId]);
  }

  // ---------------------------------------------------------------------------
  // Erasing
  // ---------------------------------------------------------------------------

  /// Erases one item for good, and its files if nothing else uses them.
  Future<void> purge(String itemId) async {
    final db = await _db;
    await _purgeWhere(db, 'id = ?', [itemId]);
  }

  /// Empties the trash. Returns how many items went.
  Future<int> empty() async {
    final db = await _db;
    return _purgeWhere(db, '1 = 1', const []);
  }

  /// Erases what has been in the trash for [retention] or more. Returns how
  /// many items went.
  Future<int> purgeExpired({DateTime? now}) async {
    final db = await _db;
    final limit = (now ?? DateTime.now()).subtract(retention);
    return _purgeWhere(db, 'deleted_at <= ?', [limit.millisecondsSinceEpoch]);
  }

  Future<int> _purgeWhere(Database db, String where, List<Object?> args) async {
    final references = <String>{};
    late int removed;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'trash_item',
        columns: ['id', 'payload'],
        where: where,
        whereArgs: args,
      );
      final ids = [for (final r in rows) r['id'] as String];
      removed = ids.length;
      // The notes erased for good take their version history with them.
      final notes = <String>[
        for (final r in rows)
          for (final b
              in (jsonDecode(r['payload'] as String) as Map)['blocks'] as List)
            if (b['type'] == BlockType.note.name) b['id'] as String,
      ];
      await NoteVersions.instance.deleteForNotes(txn, notes);
      for (final chunk in _chunks(ids)) {
        final marks = List.filled(chunk.length, '?').join(',');
        for (final r in await txn.rawQuery(
          'SELECT reference FROM trash_attachment WHERE item_id IN ($marks)',
          chunk,
        )) {
          references.add(r['reference'] as String);
        }
        await txn.rawDelete(
          'DELETE FROM trash_attachment WHERE item_id IN ($marks)',
          chunk,
        );
        await txn.rawDelete(
          'DELETE FROM trash_item WHERE id IN ($marks)',
          chunk,
        );
      }
    });
    for (final reference in references) {
      await AttachmentStore.instance.deleteIfUnreferenced(db, reference);
    }
    return removed;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Iterable<List<T>> _chunks<T>(List<T> list, [int size = 400]) sync* {
    for (var i = 0; i < list.length; i += size) {
      yield list.sublist(i, i + size > list.length ? list.length : i + size);
    }
  }

  BlockType _typeOf(String? name) => BlockType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => BlockType.paragraph,
  );

  String _titleOf(BlockType type, String content) {
    final text = content.trim();
    if (type == BlockType.image || type == BlockType.document) {
      return text.split('/').last;
    }
    final line = text.split('\n').first.trim();
    return line.length > 80 ? '${line.substring(0, 80)}…' : line;
  }

  Future<String?> _typeName(DatabaseExecutor db, String? id) async {
    if (id == null) return null;
    final rows = await db.query(
      'block',
      columns: ['type'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first['type'] as String?;
  }

  /// `Folder / Note` for the block's parent chain (the nearest last).
  Future<String> _placeOf(DatabaseExecutor db, String? parentId) async {
    final names = <String>[];
    var id = parentId;
    for (var i = 0; id != null && i < 32; i++) {
      final rows = await db.rawQuery(
        'SELECT b.parent_id AS parent, bc.content AS content FROM block b '
        'LEFT JOIN block_content bc ON bc.block_id = b.id WHERE b.id = ?',
        [id],
      );
      if (rows.isEmpty) break;
      final name = ((rows.first['content'] as String?) ?? '').trim();
      names.insert(0, name.isEmpty ? '…' : name);
      id = rows.first['parent'] as String?;
    }
    return names.join(' / ');
  }

  Future<bool> _exists(DatabaseExecutor db, String id) async =>
      (await db.query(
        'block',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      )).isNotEmpty;

  Future<double> _nextOrder(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL',
    );
    final max = rows.first['m'];
    return max == null ? 0 : (max as num).toDouble() + 1;
  }

  /// A block, its text and its properties, with its full-text entry. The
  /// properties go first: a media block is indexed by its extracted text.
  Future<void> _insertBlock(
    Transaction txn,
    Block block,
    String text,
    Map<String, String> properties,
  ) async {
    await BlockDatabase.instance.insertBlock(block, txn: txn);
    for (final e in properties.entries) {
      await txn.insert('block_property', {
        'id': IdFactory.generate(),
        'block_id': block.id,
        'key': e.key,
        'value': e.value,
        'created_at': block.createdAt.millisecondsSinceEpoch,
        'updated_at': block.updatedAt.millisecondsSinceEpoch,
      });
    }
    final BlockContent content = BlockContentFactory.create(
      blockId: block.id,
      content: text,
    );
    await BlockContentDatabase.instance.insertBlockContent(
      content,
      block,
      txn: txn,
    );
  }

  String _likeEscape(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}
