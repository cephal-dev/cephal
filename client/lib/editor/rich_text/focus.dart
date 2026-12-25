part of '../rich_text_editor.dart';

/// Where the caret goes when the note opens.
mixin _Focus on _EditorBase, _Images, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Outline, _Undo {
  void focusFirstBlock() {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].focusNode.requestFocus();
  }

  /// Puts the caret at the end of the first line of text under the title,
  /// ready to write. Images, files, bookmarks and transclusions cannot take
  /// it; a note with no line of text under its title gets an empty paragraph
  /// at its end.
  Future<void> focusBodyStart() => _focusBody(atEnd: false);

  /// Puts the caret at the end of the note's last line (FR-3.31), to go on
  /// writing: when the note ends with an image, a file, a bookmark or a
  /// transclusion, or has nothing under its title, in an empty paragraph
  /// added at its end.
  Future<void> focusBodyEnd() => _focusBody(atEnd: true);

  Future<void> _focusBody({required bool atEnd}) async {
    if (editorBlocks.isEmpty) return;
    EditorBlock? target;
    if (atEnd) {
      await _foldsLoaded;
      if (!mounted || editorBlocks.isEmpty) return;
      final last = editorBlocks.length > 1 ? editorBlocks.last : null;
      if (last != null && _hidden.contains(last.node.id)) {
        // The end is folded away: the caret goes to the last line shown,
        // and the fold stays.
        final shown = _visibleBlocks.skip(1).lastOrNull;
        if (shown == null || _isProtectedBlock(shown)) return;
        target = shown;
      } else if (last != null && !_isProtectedBlock(last)) {
        target = last;
      }
    } else {
      target =
          editorBlocks
              .skip(1)
              .where(
                (b) => !_isProtectedBlock(b) && !_hidden.contains(b.node.id),
              )
              .firstOrNull;
    }
    if (target == null) {
      final id = IdFactory.generate();
      final now = DateTime.now();
      final added = _makeEditorBlock(
        BlockNode(
          id: id,
          parentId: widget.node.id,
          type: BlockType.paragraph,
          // After the last block of the note's top level: the last block
          // may be nested, its order counts among its siblings only.
          order:
              editorBlocks
                  .where((b) => b.node.parentId == widget.node.id)
                  .map((b) => b.node.order)
                  .fold(editorBlocks.last.node.order, math.max) +
              1,
          blockContent: BlockContentFactory.create(blockId: id, content: ''),
          children: [],
          createdAt: now,
          updatedAt: now,
        ),
      );
      // Not an undo step: it is part of opening the note.
      _changeQuietly(() {
        setState(() {
          editorBlocks.add(added);
          _structureChanged();
        });
      });
      widget.onContentChanged?.call();
      widget.onNodesUpdated?.call(List.from(widget.node.children!));
      await WidgetsBinding.instance.endOfFrame;
      target = added;
    }
    if (!mounted) return;
    final index = editorBlocks.indexOf(target);
    // Further down than the second line: bring it into view.
    if (index > 1) await _reveal(target, alignment: 0.5);
    if (!mounted) return;
    setState(() => focusedBlockIndex = index);
    target.focusNode.requestFocus();
    target.selection = TextSelection.collapsed(offset: target.text.length);
    // A caret after a `#tag` or a `[[` must not open the suggestions.
    _closeOverlays();
  }
}
