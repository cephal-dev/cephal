/// The recursive SQL every query uses to walk the block tree (nesting design,
/// `docs/NESTING_DESIGN.md` §3).
///
/// A content block's `parent_id` is its real parent: the note for a top-level
/// block, the block above it for a nested one (FR-3.28). So "the note of a
/// block" and "the blocks of a note" are walks, written once here.
///
/// The walks put their own table first with `CROSS JOIN`, and so must the
/// queries that read them (`FROM note_blocks nb CROSS JOIN block b ...`):
/// SQLite then follows the index on `parent_id` or the primary key instead
/// of scanning `block` or every note, which costs a scan of the whole
/// workspace on each query (`docs/benchmarks/nesting.md`).
///
/// Both are CTE fragments for `WITH RECURSIVE ${...} SELECT ...`. They take
/// the place of `?` parameters in the order they appear, so a query lists
/// their arguments first.
class NoteTreeSql {
  NoteTreeSql._();

  /// Far above any real nesting; stops a walk if a merge leaves a cycle for
  /// a moment (nesting design §8.3).
  static const maxDepth = 64;

  /// `note_blocks(id, depth)`: every block of the note [note] (an SQL
  /// expression, `?` by default), at any depth; its top-level blocks have
  /// depth 1. The note itself is not in it.
  static String noteBlocks({String note = '?'}) => '''
note_blocks(id, depth) AS (
  SELECT id, 1 FROM block WHERE parent_id = $note
  UNION ALL
  SELECT b.id, nb.depth + 1 FROM note_blocks nb
  CROSS JOIN block b ON b.parent_id = nb.id
  WHERE nb.depth < $maxDepth
)''';

  /// `block_note(block_id, note_id)`: the note of each content block whose id
  /// [start] selects (an SQL query of one column of ids, or a list of `?`).
  /// A note, a folder and a block outside any note (a home-level image, PDF
  /// or bookmark) have no row: use `COALESCE(bn.note_id, b.id)` after a
  /// `LEFT JOIN block_note bn` when such a block is its own "note".
  static String blockNote(String start) => blockNoteWhere('b.id IN ($start)');

  /// [blockNote] for the content blocks `b` that [condition] keeps (an SQL
  /// condition on `block b`, such as `b.type = ?`): no list of ids to look
  /// up one by one.
  ///
  /// Each step carries the type of the block it reached, so a block right
  /// under its note (most blocks) costs one join, as before nesting.
  static String blockNoteWhere(String condition) => '''
note_walk(block_id, at, at_type, depth) AS (
  SELECT b.id, b.parent_id, p.type, 1 FROM block b
  CROSS JOIN block p ON p.id = b.parent_id
  WHERE ($condition) AND b.type NOT IN ('note', 'folder')
  UNION ALL
  SELECT w.block_id, p.parent_id, q.type, w.depth + 1 FROM note_walk w
  CROSS JOIN block p ON p.id = w.at
  CROSS JOIN block q ON q.id = p.parent_id
  WHERE w.at_type NOT IN ('note', 'folder') AND w.depth < $maxDepth
),
block_note(block_id, note_id) AS (
  SELECT block_id, at FROM note_walk WHERE at_type = 'note'
)''';

  /// `block_note(block_id, note_id, depth)` walking down: every block of
  /// the notes [notes] selects (an SQL list such as `?, ?` or a query of
  /// ids), at any depth, or of every note when it is null. For a pass over
  /// whole notes (the semantic index); a query that starts from a few
  /// matches uses [blockNote].
  static String blocksOfNotes([String? notes]) => '''
block_note(block_id, note_id, depth) AS (
  SELECT b.id, b.parent_id, 1 FROM block n
  CROSS JOIN block b ON b.parent_id = n.id
  WHERE n.type = 'note' ${notes == null ? '' : 'AND n.id IN ($notes)'}
  UNION ALL
  SELECT b.id, bn.note_id, bn.depth + 1 FROM block_note bn
  CROSS JOIN block b ON b.parent_id = bn.block_id
  WHERE bn.depth < $maxDepth
)''';

  /// SQL condition: the block [alias] is the title of its note, the note's
  /// first direct child (nesting design I3).
  static String isTitle(String alias) => '''
(EXISTS (SELECT 1 FROM block tn WHERE tn.id = $alias.parent_id AND tn.type = 'note')
 AND NOT EXISTS (SELECT 1 FROM block e
                 WHERE e.parent_id = $alias.parent_id AND e."order" < $alias."order"))''';
}
