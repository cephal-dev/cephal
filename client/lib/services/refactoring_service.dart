import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/web/page_text.dart';

import 'package:sqflite/sqflite.dart';

/// Why a refactoring was refused. Nothing was changed when one is thrown.
enum RefactoringProblem {
  /// The new note needs a title.
  emptyTitle,

  /// Another note already has that title (FR-2.6).
  titleTaken,

  /// No block to work on, or a block that does not exist any more.
  noBlocks,

  /// A note's first block is its title: it cannot be moved on its own.
  titleBlock,

  /// The blocks already are in that note, or a note cannot merge into itself.
  sameNote,

  /// The block or the target is not what the operation needs (a note).
  notANote,
}

class RefactoringException implements Exception {
  final RefactoringProblem problem;
  const RefactoringException(this.problem);

  @override
  String toString() => 'RefactoringException($problem)';
}

/// What a refactoring did, and how to take it back (FR-10.6).
class RefactoringResult {
  /// The note the operation created (promote, split), or null.
  final String? newNoteId;

  /// How many blocks were moved.
  final int blockCount;

  /// Puts everything back as it was. Meant to be used right after the
  /// refactoring: text typed since in a note it created goes with that note.
  final Future<void> Function() undo;

  const RefactoringResult({
    required this.newNoteId,
    required this.blockCount,
    required this.undo,
  });
}

/// Moves blocks between notes (FR-10.1 to FR-10.4). Every operation is one
/// SQLite transaction and returns the means of undoing it (FR-10.6).
///
/// Blocks keep their id when they move, so block references, tags and the
/// links written in them follow without any rewriting. The notes involved must
/// be saved first: this works on what is in the database.
class RefactoringService {
  RefactoringService._();
  static final RefactoringService instance = RefactoringService._();

  Future<Database> get _db => BlockDatabase.instance.database;

  // ---------------------------------------------------------------------------
  // FR-10.4: move blocks to another note
  // ---------------------------------------------------------------------------

  /// Appends [blockIds] (in their current order) to the end of [targetNoteId].
  Future<RefactoringResult> moveBlocks(
    List<String> blockIds,
    String targetNoteId,
  ) async {
    final db = await _db;
    late final List<_Position> before;
    await db.transaction((txn) async {
      await _requireNote(txn, targetNoteId);
      final blocks = await _movable(txn, blockIds);
      if (blocks.any((b) => b.noteId == targetNoteId)) {
        throw const RefactoringException(RefactoringProblem.sameNote);
      }
      before = blocks;
      await _append(txn, blocks, targetNoteId);
      await _touch(txn, {targetNoteId, ...blocks.map((b) => b.noteId)});
    });
    _announce({targetNoteId, ...before.map((b) => b.noteId)});
    return RefactoringResult(
      newNoteId: null,
      blockCount: before.length,
      undo: () => _restore(before),
    );
  }

  /// The kinds of home screen item that can go into a note: a link and the
  /// attachments (an image, a PDF, any file, audio).
  static bool canGoIntoNote(BlockType type) =>
      type == BlockType.webbookmark || type.isAttachment;

  /// Puts [blockId], an item of the home screen (a link or an attachment, in
  /// a folder or at the root), at the end of [targetNoteId], where it becomes
  /// one of the note's blocks (FR-4.3).
  Future<RefactoringResult> moveIntoNote(
    String blockId,
    String targetNoteId,
  ) async {
    final db = await _db;
    late final String? parentId;
    late final double order;
    await db.transaction((txn) async {
      await _requireNote(txn, targetNoteId);
      final rows = await txn.query(
        'block',
        where: 'id = ?',
        whereArgs: [blockId],
      );
      if (rows.isEmpty) {
        throw const RefactoringException(RefactoringProblem.noBlocks);
      }
      final type = BlockType.values.byName(rows.first['type'] as String);
      parentId = rows.first['parent_id'] as String?;
      order = (rows.first['order'] as num).toDouble();
      final parentType =
          parentId == null
              ? null
              : (await txn.query(
                    'block',
                    columns: ['type'],
                    where: 'id = ?',
                    whereArgs: [parentId],
                  )).firstOrNull?['type'];
      // Only an item of the home screen: one already in a note moves with
      // [moveBlocks].
      if (!canGoIntoNote(type) ||
          (parentId != null && parentType != BlockType.folder.name)) {
        throw const RefactoringException(RefactoringProblem.notANote);
      }
      await txn.update(
        'block',
        {
          'parent_id': targetNoteId,
          'order': await _nextOrder(txn, targetNoteId),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [blockId],
      );
      await _touch(txn, {targetNoteId});
    });
    _announce({targetNoteId});
    return RefactoringResult(
      newNoteId: null,
      blockCount: 1,
      undo: () async {
        final db = await _db;
        await db.transaction((txn) async {
          await txn.update(
            'block',
            {
              'parent_id': parentId,
              'order': order,
              'updated_at': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'id = ?',
            whereArgs: [blockId],
          );
          await _touch(txn, {targetNoteId});
        });
        _announce({targetNoteId});
      },
    );
  }

  /// Whether a block of a note can be taken out of it, to its folder: a
  /// link, a PDF, an image or a file (derived text design §4). A recording
  /// stays: the home screen has no tile for it.
  static bool canLeaveNote(BlockType type) =>
      canGoIntoNote(type) && type != BlockType.audio;

  /// Takes [blockId], a link or an attachment of a note, out of it: it goes
  /// to the end of the note's folder (the root for a note at the root), as
  /// an item of the home screen. What is nested under it stays in the note,
  /// where it was (derived text design §4).
  Future<RefactoringResult> takeOutOfNote(String blockId) async {
    final db = await _db;
    late final String noteId;
    late final String? parentId;
    late final double order;
    late final String? folderId;
    final children = <_Position>[];
    var wasFolded = false;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'block',
        where: 'id = ?',
        whereArgs: [blockId],
      );
      if (rows.isEmpty) {
        throw const RefactoringException(RefactoringProblem.noBlocks);
      }
      final type = BlockType.values.byName(rows.first['type'] as String);
      final note = await BlockDatabase.noteIdOf(txn, blockId);
      if (!canLeaveNote(type) || note == null || note == blockId) {
        throw const RefactoringException(RefactoringProblem.notANote);
      }
      noteId = note;
      parentId = rows.first['parent_id'] as String?;
      order = (rows.first['order'] as num).toDouble();
      folderId =
          (await _requireNote(txn, noteId))['parent_id'] as String?;
      final now = DateTime.now().millisecondsSinceEpoch;

      // Its children take its place, in their order.
      final kids = await txn.query(
        'block',
        columns: ['id', 'order'],
        where: 'parent_id = ?',
        whereArgs: [blockId],
        orderBy: '"order" ASC, id ASC',
      );
      if (kids.isNotEmpty) {
        final next = await txn.rawQuery(
          'SELECT MIN("order") AS m FROM block '
          'WHERE parent_id = ? AND "order" > ?',
          [parentId, order],
        );
        final end = (next.first['m'] as num?)?.toDouble() ?? order + 1;
        final step = (end - order) / (kids.length + 1);
        for (var i = 0; i < kids.length; i++) {
          final id = kids[i]['id'] as String;
          children.add(
            _Position(id, blockId, (kids[i]['order'] as num).toDouble()),
          );
          await txn.update(
            'block',
            {'parent_id': parentId, 'order': order + step * (i + 1)},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
      }
      wasFolded =
          await txn.delete(
            'block_property',
            where: 'block_id = ? AND key = ?',
            whereArgs: [blockId, BlockPropertyDatabase.keyCollapsed],
          ) >
          0;
      await txn.update(
        'block',
        {
          'parent_id': folderId,
          'order': await _nextOrder(txn, folderId),
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [blockId],
      );
      await _touch(txn, {noteId});
    });
    _announce({noteId});
    return RefactoringResult(
      newNoteId: null,
      blockCount: 1,
      undo: () async {
        final db = await _db;
        await db.transaction((txn) async {
          await txn.update(
            'block',
            {
              'parent_id': parentId,
              'order': order,
              'updated_at': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'id = ?',
            whereArgs: [blockId],
          );
          for (final c in children) {
            await txn.update(
              'block',
              {'parent_id': c.parentId, 'order': c.order},
              where: 'id = ?',
              whereArgs: [c.id],
            );
          }
          if (wasFolded) {
            await BlockPropertyDatabase.setValue(
              txn,
              blockId,
              BlockPropertyDatabase.keyCollapsed,
              '1',
            );
          }
          await _touch(txn, {noteId});
        });
        _announce({noteId});
      },
    );
  }

  /// Whether a note can be made around an item of the home screen: a PDF or
  /// a link to a web page (FR-4.3).
  static bool canBecomeNote(BlockType type) =>
      type == BlockType.document || type == BlockType.webbookmark;

  /// Makes a note called [title] (`title (2)` when taken, FR-2.6) holding
  /// [blockId], a PDF or a link of the home screen. The note takes the
  /// item's place in its folder.
  Future<RefactoringResult> noteFromItem(
    String blockId,
    String title, {
    String? pageText,
  }) async {
    final db = await _db;
    late final String noteId;
    late final String? parentId;
    late final double order;
    var written = const <String>[];
    await db.transaction((txn) async {
      final rows = await txn.query(
        'block',
        where: 'id = ?',
        whereArgs: [blockId],
      );
      if (rows.isEmpty) {
        throw const RefactoringException(RefactoringProblem.noBlocks);
      }
      final type = BlockType.values.byName(rows.first['type'] as String);
      parentId = rows.first['parent_id'] as String?;
      order = (rows.first['order'] as num).toDouble();
      final parentType =
          parentId == null
              ? null
              : (await txn.query(
                    'block',
                    columns: ['type'],
                    where: 'id = ?',
                    whereArgs: [parentId],
                  )).firstOrNull?['type'];
      if (!canBecomeNote(type) ||
          (parentId != null && parentType != BlockType.folder.name)) {
        throw const RefactoringException(RefactoringProblem.notANote);
      }
      var wanted = title.trim();
      if (wanted.isEmpty) {
        throw const RefactoringException(RefactoringProblem.emptyTitle);
      }
      wanted = await NoteTitles.uniqueTitle(txn, wanted);
      final note = BlockFactory.create(
        type: BlockType.note,
        parent: parentId,
        order: order,
      );
      noteId = note.id;
      await _insert(txn, note, wanted);
      await _insert(
        txn,
        BlockFactory.create(
          type: BlockType.heading1,
          parent: note.id,
          order: 0,
        ),
        wanted,
      );
      await txn.update(
        'block',
        {
          'parent_id': note.id,
          'order': 1.0,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [blockId],
      );
      // A link's page goes under it, folded (derived text design §1).
      if (pageText != null && type == BlockType.webbookmark) {
        written = await PageText.writeUnder(
          txn,
          blockId,
          pageText,
          folded: true,
        );
      }
    });
    return RefactoringResult(
      newNoteId: noteId,
      blockCount: 1,
      undo: () async {
        final db = await _db;
        await db.transaction((txn) async {
          await txn.update(
            'block',
            {
              'parent_id': parentId,
              'order': order,
              'updated_at': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'id = ?',
            whereArgs: [blockId],
          );
          // The page's blocks go: a link of the home screen holds none.
          for (final id in written.reversed) {
            await BlockDatabase.instance.deleteBlock(id, txn: txn);
          }
          await txn.delete(
            'block_property',
            where: 'block_id = ? AND key = ?',
            whereArgs: [blockId, BlockPropertyDatabase.keyCollapsed],
          );
          final rest = await txn.query(
            'block',
            columns: ['id'],
            where: 'parent_id = ?',
            whereArgs: [noteId],
          );
          for (final r in rest) {
            await BlockDatabase.instance.deleteBlock(
              r['id'] as String,
              txn: txn,
            );
          }
          await BlockDatabase.instance.deleteBlock(noteId, txn: txn);
        });
        _announce(const {}, deleted: {noteId});
      },
    );
  }

  // ---------------------------------------------------------------------------
  // FR-10.1 and FR-10.2: a new note from some blocks
  // ---------------------------------------------------------------------------

  /// Promotes [blockIds] (they must belong to one note) to a new note called
  /// [title], in the same folder as that note. A paragraph holding
  /// `[[title]]` takes the place of the first block (FR-10.1).
  ///
  /// [splitNote] is the same thing for the blocks from one onward (FR-10.2).
  Future<RefactoringResult> promoteBlocks(
    List<String> blockIds,
    String title,
  ) async {
    final db = await _db;
    final wanted = title.trim();
    late final String noteId;
    late final String linkBlockId;
    late final List<_Position> before;
    await db.transaction((txn) async {
      if (wanted.isEmpty) {
        throw const RefactoringException(RefactoringProblem.emptyTitle);
      }
      if (await NoteTitles.findNoteByTitle(txn, wanted) != null) {
        throw const RefactoringException(RefactoringProblem.titleTaken);
      }
      final blocks = await _movable(txn, blockIds);
      // The blocks are siblings; the note they are in gives the folder.
      final sourceId = blocks.first.parentId;
      final sourceNote = blocks.first.noteId;
      if (blocks.any((b) => b.parentId != sourceId)) {
        throw const RefactoringException(RefactoringProblem.notANote);
      }
      before = blocks;

      final source =
          (await txn.query(
            'block',
            columns: ['parent_id'],
            where: 'id = ?',
            whereArgs: [sourceNote],
          )).first;
      final folderId = source['parent_id'] as String?;

      // The new note, next to the one it comes from.
      final note = BlockFactory.create(
        type: BlockType.note,
        parent: folderId,
        order: await _nextOrder(txn, folderId),
      );
      noteId = note.id;
      await _insert(txn, note, wanted);
      await _insert(
        txn,
        BlockFactory.create(
          type: BlockType.heading1,
          parent: note.id,
          order: 0,
        ),
        wanted,
      );
      await _append(txn, blocks, note.id, firstOrder: 1);

      // The link left where the blocks were.
      final link = BlockFactory.create(
        parent: sourceId,
        order: blocks.first.order,
      );
      linkBlockId = link.id;
      final text = '[[$wanted]]';
      await _insert(txn, link, text);
      await LinkDatabase.resyncLinks(txn, link.id, text);
      await _touch(txn, {sourceNote});
    });
    _announce({before.first.noteId});
    return RefactoringResult(
      newNoteId: noteId,
      blockCount: before.length,
      undo: () => _undoPromote(noteId, linkBlockId, before),
    );
  }

  /// Moves the blocks of [noteId] from [fromBlockId] to the end into a new
  /// note called [title], leaving a `[[link]]` to it (FR-10.2).
  Future<RefactoringResult> splitNote(
    String noteId,
    String fromBlockId,
    String title,
  ) async {
    final db = await _db;
    final rows = await db.query(
      'block',
      columns: ['id', 'order'],
      where: 'parent_id = ?',
      whereArgs: [noteId],
      orderBy: '"order" ASC',
    );
    // A nested block splits at its top-level ancestor (nesting design §6).
    final top = await _topLevelAncestor(db, fromBlockId, noteId);
    final start = rows.indexWhere((r) => r['id'] == top);
    if (start == -1) {
      throw const RefactoringException(RefactoringProblem.noBlocks);
    }
    return promoteBlocks([
      for (final r in rows.skip(start)) r['id'] as String,
    ], title);
  }

  Future<void> _undoPromote(
    String noteId,
    String linkBlockId,
    List<_Position> before,
  ) async {
    final db = await _db;
    await db.transaction((txn) async {
      await _put(txn, before);
      await BlockDatabase.instance.deleteBlock(linkBlockId, txn: txn);
      final rest = await txn.query(
        'block',
        columns: ['id'],
        where: 'parent_id = ?',
        whereArgs: [noteId],
      );
      for (final r in rest) {
        await BlockDatabase.instance.deleteBlock(r['id'] as String, txn: txn);
      }
      await BlockDatabase.instance.deleteBlock(noteId, txn: txn);
      await _touch(txn, {before.first.noteId});
    });
    _announce({before.first.noteId}, deleted: {noteId});
  }

  // ---------------------------------------------------------------------------
  // FR-10.3: merge notes
  // ---------------------------------------------------------------------------

  /// Appends every block of [sourceId] (its title apart) to [targetId], points
  /// the `[[links]]` to the source at the target and deletes the source note.
  Future<RefactoringResult> mergeNotes(String sourceId, String targetId) async {
    if (sourceId == targetId) {
      throw const RefactoringException(RefactoringProblem.sameNote);
    }
    final db = await _db;
    late final _MergeUndo undo;
    late final int moved;
    var linkingNotes = <String>{};
    await db.transaction((txn) async {
      final source = await _requireNote(txn, sourceId);
      await _requireNote(txn, targetId);
      final sourceTitle = await _title(txn, sourceId);
      final targetTitle = await _title(txn, targetId);

      final children = await _children(txn, sourceId);
      if (children.isEmpty) {
        throw const RefactoringException(RefactoringProblem.noBlocks);
      }
      final titleBlock = children.first;
      final body = children.skip(1).toList();
      moved = body.length;

      // Links written as text before they are rewritten, to put them back.
      final texts = <String, String>{};
      if (sourceTitle.isNotEmpty && targetTitle.isNotEmpty) {
        final rows = await txn.rawQuery(
          "SELECT block_id, content FROM block_content "
          "WHERE content LIKE '%[[%'",
        );
        for (final row in rows) {
          final text = row['content'] as String;
          if (BlockParser.renameLink(text, sourceTitle, targetTitle) != text) {
            texts[row['block_id'] as String] = text;
          }
        }
      }

      final titleContent = await _content(txn, titleBlock.id);
      undo = _MergeUndo(
        sourceId: sourceId,
        sourceParentId: source['parent_id'] as String?,
        sourceOrder: source['order'] as double,
        sourceCreatedAt: source['created_at'] as int,
        sourceTitle: sourceTitle,
        titleBlock: titleBlock,
        titleBlockType: await _type(txn, titleBlock.id),
        titleText: titleContent,
        body: body,
        linkTexts: texts,
      );

      await _append(txn, body, targetId);

      if (texts.isNotEmpty) {
        final changed = await LinkDatabase.rewriteLinkText(
          txn,
          sourceTitle,
          targetTitle,
        );
        for (final id in changed) {
          await LinkDatabase.resyncLinks(
            txn,
            id,
            await _content(txn, id) ?? '',
          );
        }
      }

      // Its title block and links to it go with it (ON DELETE CASCADE).
      await BlockDatabase.instance.deleteBlock(titleBlock.id, txn: txn);
      await BlockDatabase.instance.deleteBlock(sourceId, txn: txn);
      await _touch(txn, {targetId});
      linkingNotes = await _notesOf(txn, undo.linkTexts.keys);
    });
    _announce({targetId, ...linkingNotes}, deleted: {sourceId});
    return RefactoringResult(
      newNoteId: null,
      blockCount: moved,
      undo: () => _undoMerge(undo, targetId),
    );
  }

  Future<void> _undoMerge(_MergeUndo u, String targetId) async {
    final db = await _db;
    var linkingNotes = <String>{};
    await db.transaction((txn) async {
      final now = DateTime.now();
      final note = Block(
        id: u.sourceId,
        parentId: u.sourceParentId,
        type: BlockType.note,
        order: u.sourceOrder,
        createdAt: DateTime.fromMillisecondsSinceEpoch(u.sourceCreatedAt),
        updatedAt: now,
      );
      await _insert(txn, note, u.sourceTitle);
      final title = Block(
        id: u.titleBlock.id,
        parentId: u.sourceId,
        type: u.titleBlockType,
        order: u.titleBlock.order,
        createdAt: now,
        updatedAt: now,
      );
      await _insert(txn, title, u.titleText);
      await _put(txn, u.body);

      // Links written to the source as text, as they were.
      for (final entry in u.linkTexts.entries) {
        await _setText(txn, entry.key, entry.value);
        await LinkDatabase.resyncLinks(txn, entry.key, entry.value);
      }
      await _touch(txn, {targetId});
      linkingNotes = await _notesOf(txn, u.linkTexts.keys);
    });
    _announce({targetId, ...linkingNotes});
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  Future<Map<String, Object?>> _requireNote(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query('block', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty || rows.first['type'] != BlockType.note.name) {
      throw const RefactoringException(RefactoringProblem.notANote);
    }
    return rows.first;
  }

  Future<List<_Position>> _children(DatabaseExecutor db, String noteId) async {
    final rows = await db.query(
      'block',
      where: 'parent_id = ?',
      whereArgs: [noteId],
      orderBy: '"order" ASC',
    );
    return [
      for (final r in rows)
        _Position(r['id'] as String, noteId, r['order'] as double),
    ];
  }

  /// The top-level block of [noteId] that [blockId] is in (itself when it
  /// is top level, FR-3.28).
  Future<String> _topLevelAncestor(
    DatabaseExecutor db,
    String blockId,
    String noteId,
  ) async {
    var at = blockId;
    for (var i = 0; i < NoteTreeSql.maxDepth; i++) {
      final rows = await db.query(
        'block',
        columns: ['parent_id'],
        where: 'id = ?',
        whereArgs: [at],
      );
      final parent = rows.isEmpty ? null : rows.first['parent_id'] as String?;
      if (parent == null || parent == noteId) return at;
      at = parent;
    }
    return at;
  }

  /// The blocks to move, in the order they have in their note. Refuses a block
  /// that is missing, outside a note, or the title of its note. A block moves
  /// with everything nested under it (FR-3.28), so a block whose ancestor is
  /// moved too is left where it is, inside that ancestor.
  Future<List<_Position>> _movable(
    DatabaseExecutor db,
    List<String> blockIds,
  ) async {
    if (blockIds.isEmpty) {
      throw const RefactoringException(RefactoringProblem.noBlocks);
    }
    final wanted = blockIds.toSet();
    final found = <_Position>[];
    final topOrder = <String, double>{};
    for (final id in wanted) {
      final rows = await db.query('block', where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty) {
        throw const RefactoringException(RefactoringProblem.noBlocks);
      }
      final parentId = rows.first['parent_id'] as String?;
      final noteId = await BlockDatabase.noteIdOf(db, id);
      if (parentId == null || noteId == null || noteId == id) {
        throw const RefactoringException(RefactoringProblem.notANote);
      }
      await _requireNote(db, noteId);
      if (parentId == noteId) {
        final children = await _children(db, noteId);
        if (children.first.id == id) {
          throw const RefactoringException(RefactoringProblem.titleBlock);
        }
      }
      if (await _hasAncestorIn(db, parentId, noteId, wanted)) continue;
      found.add(
        _Position(id, parentId, rows.first['order'] as double, noteId: noteId),
      );
      final top = await _topLevelAncestor(db, id, noteId);
      final topRow = await db.query(
        'block',
        columns: ['order'],
        where: 'id = ?',
        whereArgs: [top],
      );
      topOrder[id] = topRow.first['order'] as double;
    }
    // In the order of the note: by top-level block, then by own order.
    found.sort((a, b) {
      final byTop = topOrder[a.id]!.compareTo(topOrder[b.id]!);
      return byTop != 0 ? byTop : a.order.compareTo(b.order);
    });
    return found;
  }

  /// Whether one of the blocks from [parentId] up to [noteId] is in [ids].
  Future<bool> _hasAncestorIn(
    DatabaseExecutor db,
    String parentId,
    String noteId,
    Set<String> ids,
  ) async {
    var at = parentId;
    for (var i = 0; i < NoteTreeSql.maxDepth && at != noteId; i++) {
      if (ids.contains(at)) return true;
      final rows = await db.query(
        'block',
        columns: ['parent_id'],
        where: 'id = ?',
        whereArgs: [at],
      );
      final parent = rows.isEmpty ? null : rows.first['parent_id'] as String?;
      if (parent == null) return false;
      at = parent;
    }
    return false;
  }

  /// Puts [blocks] at the end of [noteId], in the order given.
  Future<void> _append(
    DatabaseExecutor db,
    List<_Position> blocks,
    String noteId, {
    double? firstOrder,
  }) async {
    var order = firstOrder ?? await _nextOrder(db, noteId);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final b in blocks) {
      await db.update(
        'block',
        {'parent_id': noteId, 'order': order, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [b.id],
      );
      order += 1;
    }
  }

  /// Gives each block back its parent and order.
  Future<void> _put(DatabaseExecutor db, List<_Position> blocks) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final b in blocks) {
      await db.update(
        'block',
        {'parent_id': b.parentId, 'order': b.order, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [b.id],
      );
    }
  }

  Future<void> _restore(List<_Position> blocks) async {
    final db = await _db;
    late final Set<String> before;
    await db.transaction((txn) async {
      // The notes the blocks are in now lose them.
      before = await _notesOf(txn, blocks.map((b) => b.id));
      await _put(txn, blocks);
      await _touch(txn, blocks.map((b) => b.noteId).toSet());
    });
    _announce({...before, ...blocks.map((b) => b.noteId)});
  }

  /// Tells the open editors which notes changed or went (see
  /// [RefactoringEvents]).
  void _announce(Set<String?> changed, {Set<String> deleted = const {}}) =>
      RefactoringEvents.emit(
        NotesRefactored(
          changed: changed.whereType<String>().toSet(),
          deleted: deleted,
        ),
      );

  /// The notes holding [blockIds].
  Future<Set<String>> _notesOf(
    DatabaseExecutor db,
    Iterable<String> blockIds,
  ) async {
    final notes = <String>{};
    for (final id in blockIds) {
      final note = await BlockDatabase.noteIdOf(db, id);
      if (note != null && note != id) notes.add(note);
    }
    return notes;
  }

  Future<double> _nextOrder(DatabaseExecutor db, String? parentId) async {
    final rows = await db.rawQuery(
      'SELECT MAX("order") AS m FROM block WHERE parent_id IS ?',
      [parentId],
    );
    final max = rows.first['m'];
    return max == null ? 0 : (max as num).toDouble() + 1;
  }

  Future<void> _touch(DatabaseExecutor db, Set<String?> ids) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ids.whereType<String>()) {
      await db.update(
        'block',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  Future<void> _insert(Transaction txn, Block block, String? text) async {
    await BlockDatabase.instance.insertBlock(block, txn: txn);
    await BlockContentDatabase.instance.insertBlockContent(
      text == null
          ? BlockContent(
            id: IdFactory.generate(),
            blockId: block.id,
            content: null,
            createdAt: block.createdAt,
            updatedAt: block.updatedAt,
          )
          : BlockContentFactory.create(blockId: block.id, content: text),
      block,
      txn: txn,
    );
  }

  Future<String?> _content(DatabaseExecutor db, String blockId) async {
    final rows = await db.query(
      'block_content',
      columns: ['content'],
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    return rows.isEmpty ? null : rows.first['content'] as String?;
  }

  Future<String> _title(DatabaseExecutor db, String noteId) async =>
      (await _content(db, noteId))?.trim() ?? '';

  Future<BlockType> _type(DatabaseExecutor db, String blockId) async {
    final rows = await db.query(
      'block',
      columns: ['type'],
      where: 'id = ?',
      whereArgs: [blockId],
    );
    return BlockType.values.byName(rows.first['type'] as String);
  }

  /// Sets a block's text and its full-text index entry.
  Future<void> _setText(
    DatabaseExecutor db,
    String blockId,
    String text,
  ) async {
    await db.update(
      'block_content',
      {'content': text, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
      blockId,
    ]);
    await db.rawInsert(
      'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
      [text, blockId],
    );
  }
}

/// A block's place: its note and its order in it.
class _Position {
  final String id;

  /// The note for a top-level block, the block above for a nested one.
  final String parentId;
  final double order;

  /// The note the block is in (FR-3.28).
  final String noteId;
  const _Position(this.id, this.parentId, this.order, {String? noteId})
    : noteId = noteId ?? parentId;
}

/// What it takes to bring a merged note back.
class _MergeUndo {
  final String sourceId;
  final String? sourceParentId;
  final double sourceOrder;
  final int sourceCreatedAt;
  final String sourceTitle;
  final _Position titleBlock;
  final BlockType titleBlockType;
  final String? titleText;
  final List<_Position> body;
  final Map<String, String> linkTexts;

  const _MergeUndo({
    required this.sourceId,
    required this.sourceParentId,
    required this.sourceOrder,
    required this.sourceCreatedAt,
    required this.sourceTitle,
    required this.titleBlock,
    required this.titleBlockType,
    required this.titleText,
    required this.body,
    required this.linkTexts,
  });
}
