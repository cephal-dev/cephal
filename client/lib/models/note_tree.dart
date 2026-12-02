import 'package:Cephal/models/block_node.dart';

/// The blocks of one note as a tree (nesting design §5, FR-3.28): a block's
/// `parentId` is the note for a top-level block and the block above it for a
/// nested one; `order` places a block among its siblings.
///
/// Built from the note's blocks in any order, it gives the document order (a
/// depth-first walk, children after their parent) and each block's depth.
/// A block whose parent is not among the blocks (a parent deleted elsewhere,
/// a merge not repaired yet) is read as top level, so no block is ever lost
/// from view.
class NoteTree {
  NoteTree._(this.noteId, this.ordered, this._depth, this._children);

  factory NoteTree.of(String noteId, Iterable<BlockNode> blocks) {
    final byId = {for (final b in blocks) b.id: b};
    final children = <String, List<BlockNode>>{};
    for (final b in byId.values) {
      final parent = b.parentId;
      final key =
          parent != null && parent != b.id && byId.containsKey(parent)
              ? parent
              : noteId;
      (children[key] ??= []).add(b);
    }
    for (final list in children.values) {
      list.sort(_bySiblingOrder);
    }

    final ordered = <BlockNode>[];
    final depth = <String, int>{};
    void walk(String parent, int level) {
      for (final child in children[parent] ?? const <BlockNode>[]) {
        // A cycle never reached from the note is caught below.
        if (depth.containsKey(child.id)) continue;
        depth[child.id] = level;
        ordered.add(child);
        walk(child.id, level + 1);
      }
    }

    walk(noteId, 0);
    // Blocks in a cycle cannot be reached from the note: they come last, at
    // top level, until sync repairs the cycle (nesting design §8.3).
    final lost =
        byId.values.where((b) => !depth.containsKey(b.id)).toList()
          ..sort(_bySiblingOrder);
    for (final b in lost) {
      if (depth.containsKey(b.id)) continue;
      depth[b.id] = 0;
      ordered.add(b);
      walk(b.id, 1);
    }
    return NoteTree._(noteId, ordered, depth, children);
  }

  final String noteId;

  /// [items] of the note [noteId], already in sibling order (`order`, then
  /// id), as a depth-first walk: each followed by its children. One whose
  /// parent is not among them is read as top level, and a cycle comes last,
  /// so none is lost (nesting design §5, §8.3).
  static List<T> documentOrder<T>(
    String noteId,
    Iterable<T> items, {
    required String Function(T) id,
    required String? Function(T) parent,
  }) {
    final ids = {for (final item in items) id(item)};
    final children = <String, List<T>>{};
    for (final item in items) {
      final p = parent(item);
      final key = p != null && p != id(item) && ids.contains(p) ? p : noteId;
      (children[key] ??= []).add(item);
    }
    final out = <T>[];
    final seen = <String>{};
    void walk(String at) {
      for (final item in children[at] ?? <T>[]) {
        if (!seen.add(id(item))) continue;
        out.add(item);
        walk(id(item));
      }
    }

    walk(noteId);
    for (final item in items) {
      if (seen.add(id(item))) {
        out.add(item);
        walk(id(item));
      }
    }
    return out;
  }

  /// Every block, in document order.
  final List<BlockNode> ordered;

  final Map<String, int> _depth;
  final Map<String, List<BlockNode>> _children;

  /// 0 for a top-level block, 1 for its children, and so on.
  int depthOf(String blockId) => _depth[blockId] ?? 0;

  /// The direct children of [parentId] (the note's id for the top level), in
  /// order.
  List<BlockNode> childrenOf(String parentId) =>
      _children[parentId] ?? const [];

  /// [blockId] and everything under it, in document order.
  List<BlockNode> subtreeOf(String blockId) {
    final start = ordered.indexWhere((b) => b.id == blockId);
    if (start < 0) return const [];
    final level = depthOf(blockId);
    final out = [ordered[start]];
    for (var i = start + 1; i < ordered.length; i++) {
      if (depthOf(ordered[i].id) <= level) break;
      out.add(ordered[i]);
    }
    return out;
  }

  /// Same order as the database reads them: `order`, then `id` for blocks a
  /// sync left with one order (sync design §4.2).
  static int _bySiblingOrder(BlockNode a, BlockNode b) {
    final byOrder = a.order.compareTo(b.order);
    return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
  }
}
