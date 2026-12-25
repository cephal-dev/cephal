part of '../rich_text_editor.dart';

/// Undo and redo (FR-3.6), and what another device changed meanwhile.
mixin _Undo on _EditorBase, _Images, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Outline {
  /// Undo and redo (FR-3.6).
  late final NoteHistory _history;
  late final bool _ownsHistory;

  /// True while the blocks are changed by an undo / redo or from elsewhere:
  /// such a change is not a step of its own.
  bool _quiet = false;

  /// A look at the note is due once the current change is over.
  bool _observeScheduled = false;

  /// The note as it is on screen, with the caret.
  NoteSnapshot _snapshot() {
    EditorBlock? focused;
    for (final b in editorBlocks) {
      if (b.focusNode.hasFocus) {
        focused = b;
        break;
      }
    }
    focused ??=
        editorBlocks.isEmpty
            ? null
            : editorBlocks[focusedBlockIndex.clamp(0, editorBlocks.length - 1)];
    return NoteSnapshot(
      [
        for (final b in editorBlocks)
          BlockSnapshot(b.node, b.node.type, b.text, parentId: b.node.parentId),
      ],
      focusId: focused?.node.id,
      selection: focused?.selection,
    );
  }

  /// The note as last looked at, with the text and the caret of [block] as
  /// they are now. Null when that does not tell the whole change: a block of
  /// another type or at another place, a heading (the outline follows its
  /// text), a caret elsewhere.
  NoteSnapshot? _snapshotAfterTyping(EditorBlock block) {
    final last = _history.current;
    if (last == null ||
        last.blocks.length != editorBlocks.length ||
        !block.focusNode.hasFocus) {
      return null;
    }
    final index = editorBlocks.indexOf(block);
    if (index == -1) return null;
    final node = block.node;
    final old = last.blocks[index];
    if (old.id != node.id ||
        old.type != node.type ||
        old.parentId != node.parentId) {
      return null;
    }
    final text = block.text;
    var blocks = last.blocks;
    if (old.text != text) {
      if (NoteOutline.levelOf(node.type) != null) return null;
      blocks = List.of(blocks);
      blocks[index] = BlockSnapshot(
        node,
        node.type,
        text,
        parentId: node.parentId,
      );
    }
    return NoteSnapshot(blocks, focusId: node.id, selection: block.selection);
  }

  /// Looks at the note once the change under way is over: Enter, for one,
  /// cuts the text of a block and then adds the next one, which together
  /// are one step.
  @override
  void _observeSoon() {
    if (_quiet) return;
    _touched = null;
    _touchedMore = true;
    _scheduleObserve();
  }

  /// [_observeSoon] for the text or the caret of [block] alone, which is
  /// most of what happens in a note.
  void _observeBlockSoon(EditorBlock block) {
    if (_quiet || _touchedMore) return;
    if (_touched != null && !identical(_touched, block)) {
      return _observeSoon();
    }
    _touched = block;
    _scheduleObserve();
  }

  /// The one block touched since the note was last looked at; null, with
  /// [_touchedMore], when anything else may have changed.
  EditorBlock? _touched;
  bool _touchedMore = false;

  void _scheduleObserve() {
    if (_observeScheduled) return;
    _observeScheduled = true;
    scheduleMicrotask(_observe);
  }

  void _observe() {
    if (!_observeScheduled) return;
    _observeScheduled = false;
    final touched = _touched;
    _touched = null;
    _touchedMore = false;
    if (!mounted || _quiet) return;
    // A key or a move of the caret does not walk the whole note, which a
    // long one would feel (FR-15.1).
    final typed = touched == null ? null : _snapshotAfterTyping(touched);
    if (typed != null) {
      _history.record(typed);
      return;
    }
    // The to-dos typed, removed or moved find their list (FR-3.32), in the
    // same step.
    if (_groupTodoLists()) {
      setState(_structureChanged);
      widget.onContentChanged?.call();
      widget.onNodesUpdated?.call(List.from(widget.node.children!));
    }
    _history.record(_snapshot());
    _updateOutline();
  }

  /// Runs [change] without making a step of it, then takes the note as it is
  /// as the new starting point.
  void _changeQuietly(void Function() change) {
    _observe();
    _quiet = true;
    try {
      change();
    } finally {
      _quiet = false;
    }
    _history.settle(_snapshot());
  }

  bool get canUndo => _history.canUndo;

  bool get canRedo => _history.canRedo;

  /// Takes the note back one step.
  void undo() {
    _observe();
    final target = _history.undo(_snapshot());
    if (target != null) _restore(target);
  }

  /// Goes forward again one step.
  void redo() {
    _observe();
    final target = _history.redo(_snapshot());
    if (target != null) _restore(target);
  }

  /// Puts the blocks back as they are in [target]. Blocks still there keep
  /// their field; blocks that come back are built again from their node.
  void _restore(NoteSnapshot target) {
    _closeOverlays();
    _clearRange();
    final from = _snapshot();
    _quiet = true;
    try {
      setState(() {
        _allSelected = false;
        final byId = {for (final b in editorBlocks) b.node.id: b};
        final blocks = <EditorBlock>[];
        for (final snap in target.blocks) {
          final block = byId.remove(snap.id) ?? _makeEditorBlock(snap.node);
          if (block.text != snap.text) {
            block.controller.value = TextEditingValue(
              text: snap.text,
              selection: TextSelection.collapsed(offset: snap.text.length),
            );
          }
          if (block.node.type != snap.type) block.setType(snap.type);
          block.node.parentId = snap.parentId ?? block.node.parentId;
          block.referenceCount = _refCounts[snap.id] ?? 0;
          blocks.add(block);
        }
        editorBlocks
          ..clear()
          ..addAll(blocks);
        final children = widget.node.children!;
        children
          ..clear()
          ..addAll([for (final b in blocks) b.node]);
        _structureChanged();
      });
    } finally {
      _quiet = false;
    }
    _history.settle(_snapshot());

    // The caret goes where the step was, or where it was at the time.
    final changed = NoteHistory.firstChange(from, target);
    final focusId = changed ?? target.focusId;
    final index = editorBlocks.indexWhere((b) => b.node.id == focusId);
    if (index != -1) {
      setState(() => focusedBlockIndex = index);
      final block = editorBlocks[index];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isProtectedBlock(block)) return;
        block.focusNode.requestFocus();
        final length = block.text.length;
        final selection = target.selection;
        block.selection =
            focusId == target.focusId && selection != null && selection.isValid
                ? TextSelection(
                  baseOffset: selection.baseOffset.clamp(0, length),
                  extentOffset: selection.extentOffset.clamp(0, length),
                )
                : TextSelection.collapsed(offset: length);
        _closeOverlays();
      });
    }

    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    refreshLinkStatus();
  }

  /// Shows [nodes], the note after a change from another device was merged
  /// in (sync design §5.7). Blocks still there keep their field; the caret
  /// stays where it was in its text. The undo history starts again here: it
  /// does not go back over a remote change.
  void applyRemote(List<BlockNode> nodes) {
    EditorBlock? focused;
    for (final b in editorBlocks) {
      if (b.focusNode.hasFocus) focused = b;
    }
    final focusId = focused?.node.id;
    _clearRange();
    _quiet = true;
    try {
      setState(() {
        final byId = {for (final b in editorBlocks) b.node.id: b};
        final blocks = <EditorBlock>[];
        for (final node in nodes) {
          final block = byId.remove(node.id) ?? _makeEditorBlock(node);
          final text = node.blockContent.content ?? '';
          final value = block.value;
          if (value.text != text) {
            block.controller.value = TextEditingValue(
              text: text,
              selection:
                  node.id == focusId
                      ? _shiftSelection(value.text, text, value.selection)
                      : TextSelection.collapsed(offset: text.length),
            );
          }
          if (block.node.type != node.type) block.setType(node.type);
          block.referenceCount = _refCounts[node.id] ?? 0;
          blocks.add(block);
        }
        editorBlocks
          ..clear()
          ..addAll(blocks);
        widget.node.children = nodes;
        // A row and a column added on two devices leave a cell to make.
        if (_ensureTableCells()) _structureChanged();
        final index = editorBlocks.indexWhere((b) => b.node.id == focusId);
        if (index != -1) {
          focusedBlockIndex = index;
        } else if (editorBlocks.isNotEmpty) {
          focusedBlockIndex = focusedBlockIndex.clamp(
            0,
            editorBlocks.length - 1,
          );
        }
      });
    } finally {
      _quiet = false;
    }
    _history.reset(_snapshot());
    _updateOutline();
    refreshLinkStatus();
    unawaited(_loadImageWidths());
  }

  /// [selection] in [before], moved to the same place in [after]: what
  /// comes before the change keeps its offset, what comes after it moves
  /// with it.
  static TextSelection _shiftSelection(
    String before,
    String after,
    TextSelection selection,
  ) {
    var prefix = 0;
    final shortest =
        before.length < after.length ? before.length : after.length;
    while (prefix < shortest &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shortest - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    int shift(int offset) {
      if (offset <= prefix) return offset;
      if (offset >= before.length - suffix) {
        return offset + after.length - before.length;
      }
      return after.length - suffix;
    }

    if (!selection.isValid) {
      return TextSelection.collapsed(offset: after.length);
    }
    return TextSelection(
      baseOffset: shift(selection.baseOffset).clamp(0, after.length),
      extentOffset: shift(selection.extentOffset).clamp(0, after.length),
    );
  }
}
