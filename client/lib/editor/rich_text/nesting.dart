part of '../rich_text_editor.dart';

/// Nesting (FR-3.28, nesting design §4).
///
/// The blocks stay one flat list in document order: a block's children come
/// right after it, deeper. A block's `parentId` is the note at the top level and
/// the block above it when nested; its depth follows from that.
mixin _Nesting on _EditorBase {
  bool _hasChildren(EditorBlock block) =>
      editorBlocks.any((b) => _parentOf(b) == block.node.id);

  /// The parent a block is saved with: the note, or a block of this list.
  String _parentOf(EditorBlock block) {
    final parent = block.node.parentId;
    return parent == null || parent == block.node.id ? widget.node.id : parent;
  }

  /// Sets every block's depth from its parent; a parent that is not before
  /// it in the list (gone, or not loaded) makes it a top-level block.
  void _computeDepths() {
    final depths = <String, int>{};
    final byId = <String, EditorBlock>{};
    for (final b in editorBlocks) {
      final parent = _parentOf(b);
      final above = depths[parent];
      if (above == null) {
        b.node.parentId = widget.node.id;
        b.depth = 0;
        b.drawDepth = 0;
        b.listId = null;
      } else {
        b.depth = above + 1;
        // The items of a list of to-dos are drawn where the list is
        // (FR-3.32).
        final up = byId[parent]!;
        b.drawDepth = _isTodoList(up) ? up.drawDepth : up.drawDepth + 1;
        b.listId = _isTodoList(up) ? up.node.id : null;
      }
      if (_isTodoList(b)) b.listId = b.node.id;
      depths[b.node.id] = b.depth;
      byId[b.node.id] = b;
    }
  }

  /// The index after the last block nested under the block at [index].
  int _subtreeEnd(int index) {
    final depth = editorBlocks[index].depth;
    var end = index + 1;
    while (end < editorBlocks.length && editorBlocks[end].depth > depth) {
      end++;
    }
    return end;
  }

  /// The block before [index] with the same parent, or -1.
  int _previousSibling(int index) {
    final depth = editorBlocks[index].depth;
    for (var i = index - 1; i >= 0; i--) {
      final d = editorBlocks[i].depth;
      if (d < depth) return -1;
      if (d == depth) return i;
    }
    return -1;
  }

  /// The index of the block [index] is nested under, or -1 at top level.
  int _parentIndex(int index) {
    final depth = editorBlocks[index].depth;
    if (depth == 0) return -1;
    for (var i = index - 1; i >= 0; i--) {
      if (editorBlocks[i].depth < depth) return i;
    }
    return -1;
  }

  /// The parent of a block added right after the one at [index]: that block
  /// when its children follow it (the new one is its first child), else its
  /// own parent. Never the title, nor a media block other than a recording, a
  /// link or an image (nesting design I3, I4; derived text design §1).
  String _newBlockParent(int index) {
    final block = editorBlocks[index];
    final hasChildren =
        !block.folded &&
        index + 1 < editorBlocks.length &&
        editorBlocks[index + 1].depth > block.depth;
    return hasChildren && _canHoldChildren(block)
        ? block.node.id
        : _parentOf(block);
  }

  /// The title and media blocks hold no children (nesting design I3, I4),
  /// but a recording, a link or an image holds the text that comes from it
  /// (derived text design §1).
  bool _canHoldChildren(EditorBlock block) =>
      !isTitleBlock(block.node) &&
      (block.node.type.holdsDerivedText ||
          !block.node.type.isCard) &&
      block.node.type != BlockType.table &&
      !block.isTablePart;

  /// Gives the direct children of [block] to [parentId], in place.
  void _handChildrenTo(EditorBlock block, String parentId) {
    for (final b in editorBlocks) {
      if (b.node.parentId == block.node.id) b.node.parentId = parentId;
    }
  }

  /// Moves the blocks `[start, end)` so that they begin at [to], an index of
  /// the list without them.
  void _moveRange(int start, int end, int to) {
    final moved = editorBlocks.sublist(start, end);
    editorBlocks.removeRange(start, end);
    editorBlocks.insertAll(to, moved);
  }

  /// After a change of structure: the note's children follow the list, the
  /// orders of each group of siblings follow it too (only the blocks that
  /// need one get a new order, sync design §5.7), depths are worked out.
  void _structureChanged() {
    final children =
        widget.node.children!
          ..clear()
          ..addAll([for (final b in editorBlocks) b.node]);
    final siblings = <String, List<BlockNode>>{};
    for (final node in children) {
      (siblings[node.parentId ?? widget.node.id] ??= []).add(node);
    }
    siblings.values.forEach(BlockOrders.normalize);
    _computeDepths();
  }

  /// Runs a change of structure as one step: redraws, keeps the caret in
  /// [block], tells the page.
  void _restructure(EditorBlock block, void Function() change) {
    _closeOverlays();
    final selection = block.selection;
    final hadFocus = block.focusNode.hasFocus;
    setState(() {
      change();
      _structureChanged();
      focusedBlockIndex = editorBlocks
          .indexOf(block)
          .clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    if (hadFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        block.focusNode.requestFocus();
        if (selection.isValid) block.selection = selection;
      });
    }
  }

  /// Whether Tab would nest [block] (its previous sibling can hold it).
  bool canIndent(EditorBlock block) {
    final index = editorBlocks.indexOf(block);
    if (index < 1 || isTitleBlock(block.node) || block.isTablePart) {
      return false;
    }
    final sibling = _previousSibling(index);
    return sibling >= 0 && _canHoldChildren(editorBlocks[sibling]);
  }

  /// A list of to-dos is not a level of its own (FR-3.32).
  bool canOutdent(EditorBlock block) =>
      block.drawDepth > 0 && !block.isTablePart;

  /// Tab: [block] becomes the last child of its previous sibling, with its
  /// own children (FR-3.28).
  void indent(EditorBlock block) {
    if (!canIndent(block)) return;
    _restructure(block, () {
      final index = editorBlocks.indexOf(block);
      block.node.parentId = editorBlocks[_previousSibling(index)].node.id;
    });
  }

  /// Shift+Tab: [block] becomes the next sibling of its parent; its younger
  /// siblings stay with the old parent (nesting design §4.2).
  void outdent(EditorBlock block) {
    if (!canOutdent(block)) return;
    _restructure(block, () {
      final index = editorBlocks.indexOf(block);
      var parentIndex = _parentIndex(index);
      // Out of a list nested in a to-do: next to that to-do (FR-3.32).
      if (parentIndex >= 0 && _isTodoList(editorBlocks[parentIndex])) {
        parentIndex = _parentIndex(parentIndex);
      }
      if (parentIndex < 0) return;
      final parent = editorBlocks[parentIndex];
      final end = _subtreeEnd(index);
      final parentEnd = _subtreeEnd(parentIndex);
      block.node.parentId = _parentOf(parent);
      _moveRange(index, end, parentEnd - (end - index));
    });
  }
}
