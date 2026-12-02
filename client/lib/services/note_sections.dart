import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:sqflite/sqflite.dart';

/// One block of a note as read from the database, for a preview.
class SectionBlock {
  const SectionBlock(this.id, this.type, this.text);

  final String id;
  final BlockType type;
  final String text;
}

/// The headings of a saved note and the blocks under one of them, read from
/// the database: links to a heading (FR-5.15) and link previews (FR-5.16).
class NoteSections {
  NoteSections._();

  /// The blocks of [noteId] in order, the title first.
  static Future<List<SectionBlock>> blocksOf(
    DatabaseExecutor db,
    String noteId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
      SELECT b.id AS id, b.parent_id AS parent_id, b.type AS type,
             bc.content AS content
      FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id
      LEFT JOIN block_content bc ON bc.block_id = b.id
      ORDER BY b."order" ASC, b.id ASC
      ''',
      [noteId],
    );
    // Nested blocks (FR-3.28) come after their parent.
    final ordered = NoteTree.documentOrder(
      noteId,
      rows,
      id: (r) => r['id'] as String,
      parent: (r) => r['parent_id'] as String?,
    );
    return [
      for (final r in ordered)
        SectionBlock(
          r['id'] as String,
          BlockType.values.firstWhere(
            (t) => t.name == r['type'],
            orElse: () => BlockType.paragraph,
          ),
          (r['content'] as String?) ?? '',
        ),
    ];
  }

  /// The outline of [noteId] (FR-4.13), whatever its length.
  static Future<List<OutlineHeading>> headingsOf(
    DatabaseExecutor db,
    String noteId,
  ) async => headingsIn(await blocksOf(db, noteId));

  static List<OutlineHeading> headingsIn(List<SectionBlock> blocks) =>
      NoteOutline.headingsOf([for (final b in blocks) (b.id, b.type, b.text)]);

  /// The block of the heading of [noteId] named [heading], or null when the
  /// note has no such heading (any more).
  static Future<String?> headingBlockId(
    DatabaseExecutor db,
    String noteId,
    String heading,
  ) async => NoteOutline.find(await headingsOf(db, noteId), heading)?.blockId;

  /// What a preview shows (FR-5.16): the blocks under [headingId] up to the
  /// next heading of the same level or higher, the heading itself first; the
  /// whole note but its title without one. At most [limit] blocks.
  static List<SectionBlock> sectionIn(
    List<SectionBlock> blocks, {
    String? headingId,
    int limit = 40,
  }) {
    if (blocks.isEmpty) return const [];
    if (headingId == null) return blocks.skip(1).take(limit).toList();
    final start = blocks.indexWhere((b) => b.id == headingId);
    if (start == -1) return blocks.skip(1).take(limit).toList();
    final level = NoteOutline.levelOf(blocks[start].type) ?? 1;
    final result = [blocks[start]];
    for (var i = start + 1; i < blocks.length && result.length < limit; i++) {
      final l = NoteOutline.levelOf(blocks[i].type);
      if (l != null && l <= level) break;
      result.add(blocks[i]);
    }
    return result;
  }
}
