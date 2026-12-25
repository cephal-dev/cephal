part of '../rich_text_editor.dart';

/// Moving a block and what is under it: with the keyboard, or by its handle
/// (FR-3.4, FR-3.19).
mixin _Moving on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding {
  /// At the first or last place of a list of to-dos, [block] moves past
  /// the block above or below the list, at the list's level: the list is
  /// not a level of its own (FR-3.32). False when it is not in a list.
  bool _moveOutOfList(EditorBlock block, int delta) {
    final index = editorBlocks.indexOf(block);
    final listIndex = _parentIndex(index);
    if (listIndex < 0 || !_isTodoList(editorBlocks[listIndex])) return false;
    final list = editorBlocks[listIndex];
    final end = _subtreeEnd(index);
    final size = end - index;
    if (delta < 0) {
      final before = _previousSibling(listIndex);
      if (before >= 0 && !isTitleBlock(editorBlocks[before].node)) {
        _restructure(block, () {
          block.node.parentId = _parentOf(list);
          _moveRange(index, end, before);
        });
      } else if (list.depth > 0) {
        final outer = _parentIndex(listIndex);
        _restructure(block, () {
          block.node.parentId = _parentOf(editorBlocks[outer]);
          _moveRange(index, end, outer);
        });
      }
    } else {
      final listEnd = _subtreeEnd(listIndex);
      if (listEnd < editorBlocks.length &&
          editorBlocks[listEnd].depth == list.depth) {
        final nextEnd = _subtreeEnd(listEnd);
        _restructure(block, () {
          block.node.parentId = _parentOf(list);
          _moveRange(index, end, nextEnd - size);
        });
      } else if (list.depth > 0) {
        final outer = _parentIndex(listIndex);
        final outerEnd = _subtreeEnd(outer);
        _restructure(block, () {
          block.node.parentId = _parentOf(editorBlocks[outer]);
          _moveRange(index, end, outerEnd - size);
        });
      }
    }
    return true;
  }

  /// Moves [block] with everything under it one place up ([delta] -1) or
  /// down (1) among its siblings; past the first or last one, it moves out
  /// to its parent's level (FR-3.19, FR-3.28). The title stays first.
  void moveBlock(EditorBlock block, int delta) {
    final index = editorBlocks.indexOf(block);
    if (index < 0 || isTitleBlock(block.node)) return;
    final end = _subtreeEnd(index);
    final size = end - index;
    if (delta < 0) {
      final sibling = _previousSibling(index);
      if (sibling >= 0 && !isTitleBlock(editorBlocks[sibling].node)) {
        _restructure(block, () => _moveRange(index, end, sibling));
      } else if (_moveOutOfList(block, delta)) {
        // Moved out of its list of to-dos (FR-3.32).
      } else if (block.depth > 0) {
        final parentIndex = _parentIndex(index);
        final parent = editorBlocks[parentIndex];
        _restructure(block, () {
          block.node.parentId = _parentOf(parent);
          _moveRange(index, end, parentIndex);
        });
      }
    } else {
      final hasNext =
          end < editorBlocks.length && editorBlocks[end].depth == block.depth;
      if (hasNext) {
        final nextEnd = _subtreeEnd(end);
        _restructure(block, () => _moveRange(index, end, nextEnd - size));
      } else if (_moveOutOfList(block, delta)) {
        // Moved out of its list of to-dos (FR-3.32).
      } else if (block.depth > 0) {
        final parentIndex = _parentIndex(index);
        final parent = editorBlocks[parentIndex];
        final parentEnd = _subtreeEnd(parentIndex);
        _restructure(block, () {
          block.node.parentId = _parentOf(parent);
          _moveRange(index, end, parentEnd - size);
        });
      }
    }
  }

  /// [newIndex] is already adjusted for the removal of the dragged item
  /// (`onReorderItem` semantics), so it can be used as is.
  void _onReorder(int oldIndex, int newIndex) {
    // Dropped on another note: the page moves it there (FR-3.4).
    if (widget.drag?.consumed ?? false) return;
    // The list shows the blocks that are not folded away (FR-3.29).
    final shown = _visibleBlocks;
    final dragged = shown[oldIndex];
    final rest = [...shown]..removeAt(oldIndex);
    final following = newIndex < rest.length ? rest[newIndex] : null;
    _reorder(
      editorBlocks.indexOf(dragged),
      following == null
          ? editorBlocks.length - 1
          : editorBlocks.indexOf(following) -
              (editorBlocks.indexOf(following) > editorBlocks.indexOf(dragged)
                  ? 1
                  : 0),
    );
  }

  /// A dragged block takes everything under it. It lands under the block
  /// above the drop point: as its first child when that block's children
  /// follow it, else as its sibling (nesting design §4.2).
  void _reorder(int oldIndex, int newIndex) {
    final block = editorBlocks[oldIndex];
    // A folded heading takes the section it hides (FR-3.29).
    final end = block.folded ? _foldEnd(oldIndex) : _subtreeEnd(oldIndex);
    // The block that would follow the dragged one, in the list without it.
    final rest = [...editorBlocks]..removeAt(oldIndex);
    final following = newIndex < rest.length ? rest[newIndex] : null;
    final moved = editorBlocks.sublist(oldIndex, end);
    if (following != null && moved.contains(following)) return;
    setState(() {
      editorBlocks.removeRange(oldIndex, end);
      var to =
          following == null
              ? editorBlocks.length
              : editorBlocks.indexOf(following);
      // The title stays first.
      if (to < 1) to = 1;
      editorBlocks.insertAll(to, moved);
      final above = editorBlocks[to - 1];
      final nextIsChild =
          following != null &&
          _parentOf(following) == above.node.id &&
          _canHoldChildren(above);
      final oldParent = _parentOf(block);
      final newParent =
          nextIsChild
              ? above.node.id
              : isTitleBlock(above.node)
              ? widget.node.id
              : _parentOf(above);
      // The blocks of a folded heading's section are its siblings: they
      // move to the same parent (FR-3.29).
      for (final b in moved) {
        if (b == block || _parentOf(b) == oldParent)
          b.node.parentId = newParent;
      }
      _structureChanged();
    });
    _observeSoon();

    widget.onNodesUpdated?.call(widget.node.children!);
  }
}
