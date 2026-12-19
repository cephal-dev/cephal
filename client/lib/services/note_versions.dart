import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/note_rename_events.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:sqflite/sqflite.dart';

/// One saved state of a note (FR-2.14), without its blocks.
class NoteVersion {
  const NoteVersion({
    required this.id,
    required this.noteId,
    required this.createdAt,
    required this.title,
    required this.blockCount,
    required this.reason,
  });

  final String id;
  final String noteId;
  final DateTime createdAt;
  final String title;
  final int blockCount;

  /// Why it was taken: [NoteVersions.reasonAuto],
  /// [NoteVersions.reasonBeforeRestore], [NoteVersions.reasonBeforeReplace]
  /// or [NoteVersions.reasonBeforeSync].
  final String reason;
}

/// A block as it was in a version, or as it is now.
class VersionBlock {
  const VersionBlock({
    required this.id,
    required this.type,
    this.rawType,
    required this.order,
    required this.text,
    this.parent,
  });

  final String id;
  final BlockType type;

  /// The stored name of a type of a newer version (`Block.rawType`).
  final String? rawType;

  /// The type as stored.
  String get typeName => typeNameOf(type, rawType);
  final double order;
  final String text;

  /// The block this one is nested under (FR-3.28); null at the top level of
  /// the note, and in versions taken before nesting.
  final String? parent;
}

enum DiffKind {
  /// Same text and type in the version and now.
  same,

  /// In both, with other text or type: restoring brings the old one back.
  changed,

  /// Only in the version: restoring adds it back.
  onlyInVersion,

  /// Only now: restoring removes it (it stays in the version taken first).
  onlyNow,
}

class DiffEntry {
  const DiffEntry(this.kind, {this.version, this.current});
  final DiffKind kind;
  final VersionBlock? version;
  final VersionBlock? current;
}

/// What a restore did.
class RestoredVersion {
  const RestoredVersion({
    required this.noteId,
    required this.title,
    this.renamedFrom,
    this.safetyVersionId,
  });

  final String noteId;
  final String title;

  /// The title the note had before, when the version carries another one and
  /// the links to the note were rewritten.
  final String? renamedFrom;

  /// The version holding the state before the restore, to undo it.
  final String? safetyVersionId;
}

/// Version history of notes (FR-2.14).
///
/// Before a save overwrites a note, the note as it is in the database may be
/// stored in `note_version` (gzipped JSON of its blocks). That keeps the state
/// *before* every change reachable, and never needs to be called for a note
/// nobody changed. A version is taken at the first save of an editing session
/// and then at most once every [interval]; one identical to the last is not
/// kept twice. Versions older than [retention] go, and a note keeps at most
/// [maxPerNote].
class NoteVersions {
  NoteVersions._();
  static final NoteVersions instance = NoteVersions._();

  static const interval = Duration(minutes: 5);
  static const retention = Duration(days: 30);
  static const maxPerNote = 200;

  static const reasonAuto = 'auto';
  static const reasonBeforeRestore = 'before-restore';

  /// Taken just before a replace all in the note (FR-3.23).
  static const reasonBeforeReplace = 'before-replace';

  /// Taken just before a sync changes the note (sync design §9).
  static const reasonBeforeSync = 'before-sync';

  Future<Database> get _db => BlockDatabase.instance.database;

  static Future<void> onCreate(DatabaseExecutor db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS note_version (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        title TEXT NOT NULL,
        block_count INTEGER NOT NULL,
        reason TEXT NOT NULL,
        content_hash TEXT NOT NULL,
        payload BLOB NOT NULL
      );
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_note_version_note '
      'ON note_version(note_id, created_at)',
    );
  }

  // ---------------------------------------------------------------------------
  // Taking versions
  // ---------------------------------------------------------------------------

  /// Stores the note as it is in the database now, if [force] or if the last
  /// version is [interval] old, and it differs from it. Cheap when it is not
  /// due: one indexed query. Returns whether a version was taken.
  ///
  /// Call it **before** the save that changes the note, in the same
  /// transaction.
  Future<bool> snapshotIfDue(
    DatabaseExecutor db,
    String noteId, {
    bool force = false,
    String reason = reasonAuto,
    DateTime? now,
  }) async {
    final when = now ?? DateTime.now();
    final last = await db.query(
      'note_version',
      columns: ['created_at', 'content_hash'],
      where: 'note_id = ?',
      whereArgs: [noteId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (!force &&
        last.isNotEmpty &&
        when.millisecondsSinceEpoch - (last.first['created_at'] as int) <
            interval.inMilliseconds) {
      return false;
    }

    final blocks = await _currentBlocks(db, noteId);
    if (blocks.isEmpty) return false;
    final json = jsonEncode([
      for (final b in blocks)
        {
          'id': b.id,
          'type': b.typeName,
          'order': b.order,
          'text': b.text,
          if (b.parent != null) 'parent': b.parent,
        },
    ]);
    final hash = _hash(json);
    // The same content as the last version is not kept again, unless a
    // forced version says why it was taken (before a replace all, a
    // restore): the user looks for that label.
    if (last.isNotEmpty &&
        last.first['content_hash'] == hash &&
        !(force && reason != reasonAuto)) {
      return false;
    }

    final title = blocks.first.text.trim();
    await db.insert('note_version', {
      'id': IdFactory.generate(),
      'note_id': noteId,
      'created_at': when.millisecondsSinceEpoch,
      'title': title,
      'block_count': blocks.length,
      'reason': reason,
      'content_hash': hash,
      'payload': gzip.encode(utf8.encode(json)),
    });
    await _prune(db, noteId, when);
    return true;
  }

  Future<void> _prune(DatabaseExecutor db, String noteId, DateTime now) async {
    await db.delete(
      'note_version',
      where: 'note_id = ? AND created_at < ?',
      whereArgs: [noteId, now.subtract(retention).millisecondsSinceEpoch],
    );
    await db.rawDelete(
      '''
      DELETE FROM note_version WHERE note_id = ? AND id NOT IN (
        SELECT id FROM note_version WHERE note_id = ?
        ORDER BY created_at DESC LIMIT ?
      )
    ''',
      [noteId, noteId, maxPerNote],
    );
  }

  /// FNV-1a over the UTF-8 bytes: only used to tell two states apart.
  String _hash(String text) {
    var h = 0xcbf29ce484222325;
    for (final byte in utf8.encode(text)) {
      h ^= byte;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toRadixString(16);
  }

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  /// The versions of a note, the most recent first.
  Future<List<NoteVersion>> list(String noteId) async {
    final db = await _db;
    final rows = await db.query(
      'note_version',
      columns: [
        'id',
        'note_id',
        'created_at',
        'title',
        'block_count',
        'reason',
      ],
      where: 'note_id = ?',
      whereArgs: [noteId],
      orderBy: 'created_at DESC',
    );
    return [for (final r in rows) _version(r)];
  }

  NoteVersion _version(Map<String, Object?> r) => NoteVersion(
    id: r['id'] as String,
    noteId: r['note_id'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
    title: r['title'] as String,
    blockCount: r['block_count'] as int,
    reason: r['reason'] as String,
  );

  Future<NoteVersion?> byId(String versionId) async {
    final db = await _db;
    final rows = await db.query(
      'note_version',
      columns: [
        'id',
        'note_id',
        'created_at',
        'title',
        'block_count',
        'reason',
      ],
      where: 'id = ?',
      whereArgs: [versionId],
    );
    return rows.isEmpty ? null : _version(rows.first);
  }

  /// The blocks of a version, in order.
  Future<List<VersionBlock>> blocksOf(String versionId) async {
    final db = await _db;
    return _blocksOf(db, versionId);
  }

  Future<List<VersionBlock>> _blocksOf(
    DatabaseExecutor db,
    String versionId,
  ) async {
    final rows = await db.query(
      'note_version',
      columns: ['payload'],
      where: 'id = ?',
      whereArgs: [versionId],
    );
    if (rows.isEmpty) throw StateError('no version $versionId');
    final json =
        jsonDecode(utf8.decode(gzip.decode(rows.first['payload'] as List<int>)))
            as List;
    return [
      for (final b in json)
        VersionBlock(
          id: b['id'] as String,
          type: _typeOf(b['type'] as String?),
          rawType: BlockType.rawOf(b['type'] as String?),
          order: (b['order'] as num).toDouble(),
          text: (b['text'] as String?) ?? '',
          parent: b['parent'] as String?,
        ),
    ];
  }

  /// The blocks of the note as they are in the database.
  Future<List<VersionBlock>> currentBlocks(String noteId) async {
    final db = await _db;
    return _currentBlocks(db, noteId);
  }

  Future<List<VersionBlock>> _currentBlocks(
    DatabaseExecutor db,
    String noteId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
      SELECT b.id AS id, b.parent_id AS parent_id, b.type AS type,
             b."order" AS ord, bc.content AS text
      FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id
      LEFT JOIN block_content bc ON bc.block_id = b.id
      ORDER BY b."order" ASC, b.created_at, b.id
    ''',
      [noteId],
    );
    // Every block at any depth, each after its parent (FR-3.28).
    final ordered = NoteTree.documentOrder(
      noteId,
      rows,
      id: (r) => r['id'] as String,
      parent: (r) => r['parent_id'] as String?,
    );
    return [
      for (final r in ordered)
        VersionBlock(
          id: r['id'] as String,
          type: _typeOf(r['type'] as String?),
          rawType: BlockType.rawOf(r['type'] as String?),
          order: (r['ord'] as num).toDouble(),
          text: (r['text'] as String?) ?? '',
          parent: r['parent_id'] == noteId ? null : r['parent_id'] as String?,
        ),
    ];
  }

  BlockType _typeOf(String? name) => BlockType.parse(name);

  // ---------------------------------------------------------------------------
  // Comparing
  // ---------------------------------------------------------------------------

  /// What restoring [version] would change in [current]: the blocks of the
  /// version in their order, then the blocks that exist only now.
  static List<DiffEntry> diff(
    List<VersionBlock> version,
    List<VersionBlock> current,
  ) {
    final now = {for (final b in current) b.id: b};
    final inVersion = {for (final b in version) b.id};
    return [
      for (final v in version)
        if (now[v.id] == null)
          DiffEntry(DiffKind.onlyInVersion, version: v)
        else if (now[v.id]!.text == v.text && now[v.id]!.typeName == v.typeName)
          DiffEntry(DiffKind.same, version: v, current: now[v.id])
        else
          DiffEntry(DiffKind.changed, version: v, current: now[v.id]),
      for (final c in current)
        if (!inVersion.contains(c.id)) DiffEntry(DiffKind.onlyNow, current: c),
    ];
  }

  // ---------------------------------------------------------------------------
  // Restoring
  // ---------------------------------------------------------------------------

  /// Puts a note back as it was in [versionId]. The state it is in now is
  /// stored first (as a version), so the restore can be undone by restoring
  /// that one.
  ///
  /// Blocks that are in the version and in the note keep their id and take the
  /// old text; blocks only in the version come back with their id (a new one
  /// if that id is used elsewhere now, a block moved to another note); blocks
  /// only in the note are taken out (images and PDFs go to the trash, so their
  /// files stay). Tags, links and references are worked out again, and a
  /// title that differs is applied like a rename: links to the note follow.
  Future<RestoredVersion> restore(String versionId, {DateTime? now}) async {
    final db = await _db;
    late RestoredVersion result;
    String? oldTitle;
    await db.transaction((txn) async {
      final info = await txn.query(
        'note_version',
        columns: ['note_id'],
        where: 'id = ?',
        whereArgs: [versionId],
      );
      if (info.isEmpty) throw StateError('no version $versionId');
      final noteId = info.first['note_id'] as String;
      final note = await txn.query(
        'block',
        where: 'id = ? AND type = ?',
        whereArgs: [noteId, BlockType.note.name],
      );
      if (note.isEmpty) throw StateError('the note $noteId is gone');

      final wanted = await _blocksOf(txn, versionId);
      if (wanted.isEmpty) throw StateError('empty version');

      // The way back.
      await snapshotIfDue(
        txn,
        noteId,
        force: true,
        reason: reasonBeforeRestore,
        now: now,
      );
      final safety = await txn.query(
        'note_version',
        columns: ['id'],
        where: 'note_id = ? AND reason = ?',
        whereArgs: [noteId, reasonBeforeRestore],
        orderBy: 'created_at DESC',
        limit: 1,
      );

      final current = await _currentBlocks(txn, noteId);
      final currentIds = {for (final b in current) b.id};
      final keep = <String>{};
      final stamp = (now ?? DateTime.now());

      // The rows, in the order of the version.
      final texts = <String, String>{};
      final types = <String, BlockType>{};
      // The id each block of the version has now, for its children's parent.
      final ids = <String, String>{};
      // A table's columns, by table: a cell's id comes from its row and its
      // column (FR-3.24), so it follows theirs.
      final parentOfVersion = {for (final v in wanted) v.id: v.parent};
      final columnsOf = <String, List<String>>{};
      for (final v in wanted) {
        if (v.type == BlockType.tableColumn && v.parent != null) {
          (columnsOf[v.parent!] ??= []).add(v.id);
        }
      }
      String? cellIdOf(VersionBlock v) {
        final row = v.parent;
        final table = row == null ? null : parentOfVersion[row];
        for (final column in columnsOf[table] ?? const <String>[]) {
          if (TableTree.cellId(row!, column) != v.id) continue;
          return TableTree.cellId(ids[row] ?? row, ids[column] ?? column);
        }
        return null;
      }

      for (var i = 0; i < wanted.length; i++) {
        final v = wanted[i];
        var id = v.id;
        final cellId = v.type == BlockType.tableCell ? cellIdOf(v) : null;
        if (cellId != null) {
          id = cellId;
        } else if (!currentIds.contains(id)) {
          // Back in the note; another id if this one lives elsewhere now.
          final used = await txn.query(
            'block',
            columns: ['id'],
            where: 'id = ?',
            whereArgs: [id],
          );
          if (used.isNotEmpty) id = IdFactory.generate();
        }
        keep.add(id);
        ids[v.id] = id;
        final block = Block(
          id: id,
          // Nested under its parent in the version when that one is back
          // (it comes first: the version is in document order, FR-3.28).
          parentId: ids[v.parent] ?? noteId,
          type: v.type,
          rawType: v.rawType,
          order: v.order,
          createdAt: stamp,
          updatedAt: stamp,
        );
        if (currentIds.contains(id)) {
          await BlockDatabase.instance.updateBlock(block, txn: txn);
          await _setText(txn, block, v.text);
        } else {
          await BlockDatabase.instance.insertBlock(block, txn: txn);
          await BlockContentDatabase.instance.insertBlockContent(
            _content(block, v.text),
            block,
            txn: txn,
          );
        }
        texts[id] = v.text;
        types[id] = v.type;
      }

      // Out of the note: what the version does not have.
      for (final c in current) {
        if (keep.contains(c.id)) continue;
        if (c.type.isAttachment) {
          await TrashService.instance.moveToTrashIn(txn, c.id);
        } else {
          await BlockDatabase.instance.deleteBlock(c.id, txn: txn);
        }
      }

      // The title is the first block. It must stay free, and a change of it is
      // a rename: the links written with the old one follow.
      final firstId = (await _currentBlocks(txn, noteId)).first.id;
      var title = (texts[firstId] ?? '').trim();
      oldTitle =
          ((await txn.query(
                    'block_content',
                    columns: ['content'],
                    where: 'block_id = ?',
                    whereArgs: [noteId],
                  )).firstOrNull?['content']
                  as String?)
              ?.trim() ??
          '';
      if (title.isNotEmpty &&
          await NoteTitles.findNoteByTitle(txn, title, excludeId: noteId) !=
              null) {
        title = await NoteTitles.uniqueTitle(txn, title, excludeId: noteId);
      }
      if (title != texts[firstId]) {
        texts[firstId] = title;
        await _setText(
          txn,
          Block(
            id: firstId,
            parentId: noteId,
            type: types[firstId] ?? BlockType.heading1,
            order: 0,
            createdAt: stamp,
            updatedAt: stamp,
          ),
          title,
        );
      }
      await txn.update(
        'block_content',
        {'content': title, 'updated_at': stamp.millisecondsSinceEpoch},
        where: 'block_id = ?',
        whereArgs: [noteId],
      );
      await txn.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
        noteId,
      ]);
      await txn.rawInsert(
        'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
        [title, noteId],
      );
      if (oldTitle!.isNotEmpty && title.isNotEmpty && oldTitle != title) {
        await LinkDatabase.rewriteLinkText(txn, oldTitle!, title);
      }
      await txn.update(
        'block',
        {'updated_at': stamp.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [noteId],
      );

      // The indexes follow the text, as a save does (code is not read).
      String indexed(String id) =>
          (types[id]?.isVerbatim ?? false) ? '' : (texts[id] ?? '');
      await TagDatabase.syncTags(txn, {
        for (final id in keep) id: BlockParser.extractTags(indexed(id)),
      });
      await BlockReferenceDatabase.syncRefs(txn, {
        for (final id in keep) id: BlockParser.extractBlockRefIds(indexed(id)),
      });
      for (final id in keep) {
        await LinkDatabase.resyncLinks(txn, id, indexed(id));
      }

      result = RestoredVersion(
        noteId: noteId,
        title: title,
        renamedFrom:
            oldTitle!.isNotEmpty && oldTitle != title ? oldTitle : null,
        safetyVersionId: safety.isEmpty ? null : safety.first['id'] as String,
      );
    });

    if (result.renamedFrom != null) {
      NoteRenameEvents.emit(NoteRenamed(result.renamedFrom!, result.title));
    }
    RefactoringEvents.emit(NotesRefactored(changed: {result.noteId}));
    return result;
  }

  /// A block's text and its full-text entry (a media block is indexed by its
  /// extracted text, not by its file reference).
  Future<void> _setText(Transaction txn, Block block, String text) async {
    final rows = await txn.query(
      'block_content',
      where: 'block_id = ?',
      whereArgs: [block.id],
    );
    if (rows.isEmpty) {
      await BlockContentDatabase.instance.insertBlockContent(
        _content(block, text),
        block,
        txn: txn,
      );
      return;
    }
    await BlockContentDatabase.instance.updateBlockContent(
      _content(block, text, id: rows.first['id'] as String),
      block,
      txn: txn,
    );
  }

  BlockContent _content(Block block, String text, {String? id}) => BlockContent(
    id: id ?? IdFactory.generate(),
    blockId: block.id,
    content: text,
    createdAt: block.createdAt,
    updatedAt: block.updatedAt,
  );

  // ---------------------------------------------------------------------------
  // Erasing
  // ---------------------------------------------------------------------------

  /// Erases versions older than [retention]. Returns how many went.
  Future<int> purgeExpired({DateTime? now}) async {
    final db = await _db;
    final limit = (now ?? DateTime.now()).subtract(retention);
    return db.delete(
      'note_version',
      where: 'created_at < ?',
      whereArgs: [limit.millisecondsSinceEpoch],
    );
  }

  /// Erases every version of [noteIds]: what the trash does when it erases a
  /// note for good, so its text does not linger here.
  Future<void> deleteForNotes(
    DatabaseExecutor db,
    Iterable<String> noteIds,
  ) async {
    for (final id in noteIds) {
      await db.delete('note_version', where: 'note_id = ?', whereArgs: [id]);
    }
  }
}
