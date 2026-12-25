part of '../rich_text_editor.dart';

/// Enter and Backspace: a block added, deleted, merged into the one above.
mixin _Editing on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Outline, _References {
  /// Removes a block that has no text field to delete it from (image, PDF).
  Future<void> _removeBlock(EditorBlock block) async {
    if (editorBlocks.length <= 1 || block.isTablePart) return;
    if (block.node.type == BlockType.table) return removeTable(block);
    if (!await _confirmDeleteReferenced(block)) return;
    final index = editorBlocks.indexOf(block);
    if (!mounted || index == -1) return;

    final reference = block.node.blockContent.content;
    setState(() {
      // A recording's transcript, a link's page, an image's text stay, where
      // they were.
      _handChildrenTo(block, _parentOf(block));
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      _structureChanged();
    });
    // A file added and removed before any save has no block in the database:
    // it goes when the editor closes, unless an undo brings the block back.
    if (block.node.type.isSecret) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).secretRemoved)),
      );
    } else if (reference != null) {
      _filesToCheck.add(reference);
    }
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  void _addBlockAfter(EditorBlock editorBlock, String textAfterCursor) {
    // A cell's Enter is its table's (FR-3.24).
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1) return;

    // Enter on an empty nested block outdents it, as an empty list item
    // ends the list (FR-3.28). A list of to-dos is not a level (FR-3.32).
    if (editorBlock.text.isEmpty &&
        textAfterCursor.isEmpty &&
        editorBlock.drawDepth > 0) {
      outdent(editorBlock);
      return;
    }

    final isListType =
        editorBlock.node.type == BlockType.listItem ||
        editorBlock.node.type == BlockType.numberedItem ||
        editorBlock.isTodo;
    if (isListType && editorBlock.text.isEmpty) {
      // Enter on an empty item ends the list.
      editorBlock.setType(BlockType.paragraph);
      setState(() {});

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editorBlock.focusNode.requestFocus();
      });
      return;
    }

    // A list carries on with the next item; anything else, including a quote
    // or a code block, goes back to a paragraph.
    // (a new to-do item after a checked one starts unchecked).
    final newType =
        editorBlock.node.type == BlockType.todoDone
            ? BlockType.todoItem
            : isListType
            ? editorBlock.node.type
            : BlockType.paragraph;

    final newId = IdFactory.generate();
    final newNode = BlockNode(
      id: newId,
      // A sibling right after it, or its first child when it has children
      // shown under it (FR-3.28).
      parentId: _newBlockParent(index),
      type: newType,
      order: editorBlock.node.order + 1,
      blockContent: BlockContentFactory.create(
        blockId: newId,
        content: textAfterCursor,
      ),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final newEditorBlock = _makeEditorBlock(newNode);
    // After a folded block, the new one comes after what it hides.
    final at = editorBlock.folded ? _foldEnd(index) : index + 1;

    setState(() {
      widget.node.children!.insert(at, newNode);
      editorBlocks.insert(at, newEditorBlock);
      focusedBlockIndex = at;
    });
    _observeSoon();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(newEditorBlock.focusNode);
        newEditorBlock.selection = TextSelection.collapsed(offset: 0);
      }
    });
  }

  bool _isPrecededByProtectedBlock(int index) {
    if (index <= 0) return false;
    final target = _mergeTarget(index);
    if (target < 0) return true;
    final prev = editorBlocks[target];
    final prevType = prev.node.type;
    return prevType == BlockType.webbookmark ||
        prevType == BlockType.image ||
        prevType.isSecret ||
        prevType == BlockType.table ||
        prevType.isTablePart ||
        prev.referenceId != null;
  }

  /// The block [index] merges into: the one above it, or above its list
  /// when it is the first item of a list of to-dos (FR-3.32).
  int _mergeTarget(int index) =>
      index > 0 && _isTodoList(editorBlocks[index - 1]) ? index - 2 : index - 1;

  void _focusClosestNonProtectedAbove(int index) {
    for (int i = index - 1; i >= 0; i--) {
      if (!_isProtectedBlock(editorBlocks[i]) &&
          !_hidden.contains(editorBlocks[i].node.id)) {
        final target = editorBlocks[i];
        setState(() => focusedBlockIndex = i);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            // A table takes the caret into its cells (FR-3.24).
            if (target.onEnterView case final enter?) {
              enter(fromBelow: true);
              return;
            }
            FocusScope.of(context).requestFocus(target.focusNode);
            target.selection = TextSelection.collapsed(
              offset: target.text.length,
            );
          }
        });
        return;
      }
    }
  }

  void _focusClosestNonProtectedBelow(int index) {
    for (int i = index + 1; i < editorBlocks.length; i++) {
      if (!_isProtectedBlock(editorBlocks[i]) &&
          !_hidden.contains(editorBlocks[i].node.id)) {
        final target = editorBlocks[i];
        setState(() {
          focusedBlockIndex = i;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            // A table takes the caret into its cells (FR-3.24).
            if (target.onEnterView case final enter?) {
              enter(fromBelow: false);
              return;
            }
            FocusScope.of(context).requestFocus(target.focusNode);
            target.selection = TextSelection.collapsed(
              offset: target.text.length,
            );
          }
        });
        return;
      }
    }
  }

  Future<void> _mergeWithPreviousBlock(EditorBlock editorBlock) async {
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    var index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;
    if (_isPrecededByProtectedBlock(index)) {
      _focusClosestNonProtectedAbove(index);
      return;
    }

    // The merged block disappears: warn if others reference it (FR-5.14).
    if (!await _confirmDeleteReferenced(editorBlock)) return;
    index = editorBlocks.indexOf(editorBlock);
    if (!mounted || index < 1) return;
    // The block it merges into is shown first (FR-3.29).
    final target = _mergeTarget(index);
    if (target < 0) return;
    _unfoldToShow(editorBlocks[target]);

    setState(() {
      final into = editorBlocks[target];
      into.merge(editorBlock);
      // Its children follow its text (FR-3.28); the title holds none.
      _handChildrenTo(
        editorBlock,
        isTitleBlock(into.node) ? widget.node.id : into.node.id,
      );
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      focusedBlockIndex = target.clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  Future<void> _deleteBlock(EditorBlock editorBlock) async {
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    var index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) {
      return;
    }

    // if the block is not yet a paragraph, turn
    // it into one before deleting it
    if (editorBlock.node.type != BlockType.paragraph) {
      setState(() => editorBlock.setType(BlockType.paragraph));
      return;
    }

    // Do not delete the last block when a protected one precedes it.
    if (index == editorBlocks.length - 1 &&
        _isPrecededByProtectedBlock(index)) {
      _focusClosestNonProtectedAbove(index);
      return;
    }

    // FR-5.14: warn before breaking references to this block.
    if (!await _confirmDeleteReferenced(editorBlock)) return;
    index = editorBlocks.indexOf(editorBlock);
    if (!mounted || index == -1) return;

    setState(() {
      // Its children take its place: deleting a block never deletes what
      // is under it (FR-3.28).
      _handChildrenTo(editorBlock, _parentOf(editorBlock));
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();
    _focusClosestNonProtectedAbove(index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }
}
