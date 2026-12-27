part of '../rich_text_editor.dart';

/// What a selection over several blocks takes (FR-3.34): its keys, copy, cut,
/// paste, delete, styles, nesting and moves.
mixin _RangeEdits on _EditorBase, _Images, _Nesting, _Markdown, _Spelling, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Moving, _Outline, _References, _Editing, _Undo, _Focus, _Links, _Ranges, _TouchRanges {
  /// Whether [key] types something, so that it replaces the selection. A dead
  /// key does (GTK gives them values of their own): the accent it starts is
  /// composed in the text that is left.
  bool _typesText(EditorBlock block, LogicalKeyboardKey key) {
    final character = block.typedCharacter;
    if (character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7f) {
      return true;
    }
    final value = key.keyId & LogicalKeyboardKey.valueMask;
    return key.keyId & LogicalKeyboardKey.planeMask ==
            LogicalKeyboardKey.gtkPlane &&
        value >= 0xfe50 &&
        value <= 0xfe93;
  }

  /// A key while the selection goes over several blocks. Null leaves it to
  /// the shortcuts of the note, false to the field.
  bool? _onRangeKey(EditorBlock block, LogicalKeyboardKey key, bool command) {
    final keyboard = HardwareKeyboard.instance;
    final shift = keyboard.isShiftPressed;
    // AltGr is Ctrl+Alt on Windows: it types.
    if (keyboard.isControlPressed && keyboard.isAltPressed) command = false;

    if (_Ranges._arrows.contains(key)) {
      final vertical =
          key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown;
      if (shift && vertical && (command || keyboard.isAltPressed)) {
        _moveRangeBlocks(key == LogicalKeyboardKey.arrowUp ? -1 : 1);
        return true;
      }
      if (shift) {
        return _extendRange(block, key, command || keyboard.isAltPressed);
      }
      _collapseRange(
        toEnd:
            key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.arrowDown,
      );
      return true;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.end ||
        key == LogicalKeyboardKey.home) {
      _collapseRange(toEnd: key != LogicalKeyboardKey.home);
      return true;
    }

    if (command) {
      final marker = switch (key) {
        LogicalKeyboardKey.keyB => InlineStyles.bold,
        LogicalKeyboardKey.keyI => InlineStyles.italic,
        LogicalKeyboardKey.keyE => InlineStyles.code,
        LogicalKeyboardKey.keyX when shift => InlineStyles.strike,
        LogicalKeyboardKey.keyH when shift => InlineStyles.highlight,
        _ => null,
      };
      if (marker != null) {
        styleRange(marker);
        return true;
      }
      switch (key) {
        case LogicalKeyboardKey.keyC:
          unawaited(copyRange());
          return true;
        case LogicalKeyboardKey.keyX:
          unawaited(cutRange());
          return true;
        case LogicalKeyboardKey.keyV:
          unawaited(pasteOverRange());
          return true;
        case LogicalKeyboardKey.keyA:
          _clearRange();
          setState(() => _allSelected = true);
          return true;
        case LogicalKeyboardKey.keyZ || LogicalKeyboardKey.keyY:
          _clearRange();
          return null;
        case LogicalKeyboardKey.period:
          return true;
      }
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      unawaited(
        shift && key == LogicalKeyboardKey.delete ? cutRange() : deleteRange(),
      );
      return true;
    }
    if (key == LogicalKeyboardKey.insert && shift) {
      unawaited(pasteOverRange());
      return true;
    }
    if (command) return null;
    if (key == LogicalKeyboardKey.tab) {
      _indentRange(out: shift);
      return true;
    }

    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter || _typesText(block, key)) {
      // The selection goes now, the key then does what it does with a caret:
      // the field, which has the focus, has not seen it yet. An accent or a
      // word composed by an input method then starts in the text that is left.
      if (!_rangeIsReferenced && identical(block, _rangeKeeper)) {
        _removeRange();
        return false;
      }
      final character = enter ? '\n' : block.typedCharacter ?? '';
      unawaited(replaceRange(character));
      return true;
    }
    // Shift alone, a function key... the note's shortcuts do not apply.
    return false;
  }

  // --- Copy, cut, paste, delete

  /// The menu of a right click on the selection.
  List<ContextMenuButtonItem> _rangeMenuItems() {
    ContextMenuButtonItem item(
      ContextMenuButtonType type,
      Future<void> Function() action,
    ) => ContextMenuButtonItem(
      type: type,
      onPressed: () {
        ContextMenuController.removeAny();
        unawaited(action());
      },
    );
    return [
      item(ContextMenuButtonType.cut, cutRange),
      item(ContextMenuButtonType.copy, () async {
        _focusRange();
        await copyRange();
      }),
      item(ContextMenuButtonType.paste, pasteOverRange),
    ];
  }

  /// What is selected as blocks of their own: the first and the last with only
  /// their part, whose styles are closed again.
  List<BlockNode> _rangeNodes(List<RangePart> parts) => [
    for (final p in parts)
      () {
        final node = p.block.node;
        final cut = !p.whole;
        return BlockNode(
          id: node.id,
          parentId: node.parentId,
          // The end of a heading or of an item is only text.
          type:
              p.start > 0 && !node.type.isVerbatim
                  ? BlockType.paragraph
                  : node.type,
          order: node.order,
          blockContent: BlockContentFactory.create(
            blockId: node.id,
            content: cut ? _slice(p.block, p.start, p.end) : p.block.text,
          ),
          children: [],
          createdAt: node.createdAt,
          updatedAt: node.updatedAt,
        );
      }(),
  ];

  static String _slice(EditorBlock block, int start, int end) =>
      block.isCode
          ? block.text.substring(start, end)
          : InlineStyles.slice(block.text, start, end);

  Future<void> copyRange() async {
    final parts = _range.parts;
    if (parts.isEmpty) return;
    final nodes = _rangeNodes(parts);
    // The title is a title when all of it is there, a line of text otherwise.
    final titled = parts.first.whole && isTitleBlock(parts.first.block.node);
    if (!titled && isTitleBlock(nodes.first)) {
      nodes.first.type = BlockType.paragraph;
    }
    final (:items, :parents) = RangeCopy.itemsOf(nodes);
    final markdown = await _exportNodes(nodes, titled: titled);
    // Nothing after the last line: pasted in a sentence, it would cut it.
    final text = markdown.trimRight();
    RangeCopy.last = RangeCopy(
      markdown: text,
      items: items,
      parents: parents,
      joinFirst: parts.first.isText && parts.first.start > 0,
      joinLast:
          parts.last.isText && parts.last.end < parts.last.block.text.length,
    );
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Copies what is selected, then ends the selection as a phone does: that
  /// is what shows that it was copied.
  Future<void> copyRangeAndEnd() async {
    final copied = copyRange();
    _collapseRange(toEnd: true);
    await copied;
  }

  Future<void> cutRange() async {
    if (!_range.active) return;
    if (!await _confirmRemoveRange()) return;
    if (!mounted || !_range.active) return;
    // The copy reads the note before its first wait, so before the removal.
    final copied = copyRange();
    _removeRange();
    await copied;
  }

  Future<void> deleteRange() => replaceRange('');

  /// Puts [text], typed or from the keyboard's tools, in the place of what is
  /// selected.
  Future<void> replaceRange(String text) async {
    if (!_range.active) return;
    if (_rangeIsReferenced && !await _confirmRemoveRange()) return;
    if (!mounted || !_range.active) return;
    final keeper = _removeRange();
    if (keeper == null || text.isEmpty) return;
    if (text == '\n' && !keeper.isCode) {
      final offset = keeper.selection.baseOffset;
      final after = keeper.text.substring(offset);
      keeper.controller.value = TextEditingValue(
        text: keeper.text.substring(0, offset),
        selection: TextSelection.collapsed(offset: offset),
      );
      _addBlockAfter(keeper, after);
      return;
    }
    _insertAtCaret(keeper, text);
  }

  /// Puts the clipboard in the place of what is selected, as one step.
  Future<void> pasteOverRange() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.replaceAll('\r\n', '\n') ?? '';
    if (text.isEmpty || !mounted || !_range.active) return;
    if (_rangeIsReferenced && !await _confirmRemoveRange()) return;
    if (!mounted || !_range.active) return;
    final keeper = _removeRange();
    if (keeper == null) return;
    final offset = keeper.selection.baseOffset;
    final before = keeper.text.substring(0, offset);
    if (!keeper.isCode &&
        PasteFormatter.isStructured(
          text,
          beforeIsBlank: before.trim().isEmpty,
        )) {
      _pasteMarkdown(keeper, before, text, keeper.text.substring(offset));
    } else {
      _insertAtCaret(
        keeper,
        keeper.isCode ? text : text.replaceFirst(RegExp(r'\n+$'), ''),
      );
    }
  }

  void _insertAtCaret(EditorBlock block, String text) {
    final value = block.value;
    final offset = value.selection.baseOffset.clamp(0, value.text.length);
    block.controller.value = TextEditingValue(
      text: value.text.replaceRange(offset, offset, text),
      selection: TextSelection.collapsed(offset: offset + text.length),
    );
  }

  /// The blocks that go when the selection is removed, with the one that keeps
  /// what is left of the first and the last.
  ({EditorBlock keeper, EditorBlock? tail, bool merge, Set<EditorBlock> gone})?
  _rangeRemoval(List<RangePart> parts) {
    final keeper = parts.where((p) => p.isText).firstOrNull?.block;
    if (keeper == null) return null;
    final last = parts.last;
    final tail =
        last.isText && !identical(last.block, keeper) ? last.block : null;
    // What is left of a code block does not go into a sentence.
    final merge = tail != null && tail.isCode == keeper.isCode;
    return (
      keeper: keeper,
      tail: tail,
      merge: merge,
      gone: {
        for (final p in parts)
          if (!identical(p.block, keeper) &&
              (merge || !identical(p.block, tail)) &&
              !isTitleBlock(p.block.node))
            p.block,
      },
    );
  }

  /// Whether other blocks reference one that the removal would delete.
  bool get _rangeIsReferenced =>
      _rangeRemoval(_range.parts)?.gone.any((b) => b.referenceCount > 0) ??
      false;

  /// FR-5.14: warns before breaking references to the blocks that go.
  Future<bool> _confirmRemoveRange() async {
    final gone = _rangeRemoval(_range.parts)?.gone ?? const <EditorBlock>{};
    final count = gone.fold(0, (sum, b) => sum + b.referenceCount);
    return count == 0 || await _askDeleteReferenced(count);
  }

  /// Takes what is selected out of the note, as one step to undo, and puts the
  /// caret where it was. Returns the block with the caret.
  ///
  /// What is left of the first and the last block becomes one block. What is
  /// nested under a block that goes, and is not selected, stays (FR-3.28).
  EditorBlock? _removeRange() {
    final parts = _range.parts;
    final removal = _rangeRemoval(parts);
    _clearRange();
    if (removal == null) return null;
    final (:keeper, :tail, :merge, :gone) = removal;
    _closeOverlays();

    final own = parts.firstWhere((p) => identical(p.block, keeper));
    final head = _slice(keeper, 0, own.start);
    final rest =
        tail == null
            ? _slice(keeper, own.end, keeper.text.length)
            : _slice(tail, parts.last.end, tail.text.length);

    _rangeHeld = true;
    setState(() {
      // Where the children of the blocks that go are handed to.
      final from = editorBlocks.indexOf(keeper);
      final to = tail == null ? -1 : editorBlocks.indexOf(tail);
      final adjacent =
          merge &&
          !editorBlocks.sublist(from + 1, to).any((b) => !gone.contains(b));
      final heirs = {
        for (final b in gone)
          b.node.id:
              identical(b, tail) && adjacent && _canHoldChildren(keeper)
                  ? keeper.node.id
                  : _parentOf(b),
      };
      for (final b in editorBlocks) {
        if (gone.contains(b)) continue;
        var parent = _parentOf(b);
        while (heirs.containsKey(parent)) {
          parent = heirs[parent]!;
        }
        b.node.parentId = parent;
      }

      if (tail != null && !merge) {
        tail.controller.value = TextEditingValue(
          text: rest,
          selection: const TextSelection.collapsed(offset: 0),
        );
      }
      keeper.controller.value = TextEditingValue(
        text: tail != null && !merge ? head : head + rest,
        selection: TextSelection.collapsed(offset: head.length),
      );
      editorBlocks.removeWhere(gone.contains);

      // A note does not end on a block that takes no text.
      final end = editorBlocks.last;
      if (end.isTablePart || (_isRangeAtom(end) && !_isTodoList(end))) {
        final next = BlockNode.paragraphFromScratch(0)
          ..parentId = widget.node.id;
        next.blockContent.content = '';
        editorBlocks.add(_makeEditorBlock(next));
      }
      _structureChanged();
      focusedBlockIndex = editorBlocks.indexOf(keeper);
    });
    _rangeHeld = false;

    for (final b in gone) {
      if (b.node.type.isAttachment) _filesToCheck.add(b.text);
    }
    if (gone.any((b) => b.node.type.isSecret)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).secretRemoved)),
      );
    }
    if (!keeper.focusNode.hasFocus) keeper.focusNode.requestFocus();
    _closeOverlays();
    _showRow(keeper);
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    return keeper;
  }

  // --- Styles, nesting and moving

  /// Puts [marker] around the selected text of each block, or takes it away
  /// when all of it has it (FR-3.13).
  void styleRange(String marker) {
    final m = marker.length;
    final changes = <(RangePart, TextEditingValue, bool)>[];
    for (final p in _range.parts) {
      if (!p.isText || p.block.isCode || isTitleBlock(p.block.node)) continue;
      final text = p.block.text;
      var start = p.start, end = p.end;
      while (start < end && text[start].trim().isEmpty) {
        start++;
      }
      while (end > start && text[end - 1].trim().isEmpty) {
        end--;
      }
      if (start == end) continue;
      // The style's own markers may be selected with it.
      final inside = text.substring(start, end);
      if (end - start > 2 * m &&
          inside.startsWith(marker) &&
          inside.endsWith(marker)) {
        start += m;
        end -= m;
      }
      final value = InlineStyles.toggle(
        TextEditingValue(
          text: text,
          selection: TextSelection(baseOffset: start, extentOffset: end),
        ),
        marker,
      );
      changes.add((p, value, value.text.length > text.length));
    }
    if (changes.isEmpty) return;
    final adding = changes.any((c) => c.$3);
    final anchor = _range.anchor!, extent = _range.extent!;
    var from = _range.anchorOffset, to = _range.extentOffset;
    _rangeHeld = true;
    for (final (part, value, adds) in changes) {
      if (adds != adding) continue;
      final grown = value.text.length - part.block.text.length;
      part.block.controller.value = value;
      // The markers stay in the selection, at its two ends.
      if (part.end > part.start) {
        final end = part.end + grown;
        if (identical(part.block, anchor) && from == part.end) from = end;
        if (identical(part.block, extent) && to == part.end) to = end;
      }
    }
    _setRange(anchor, from, extent, to);
    _focusRange();
    _rangeHeld = false;
  }

  /// The selected blocks that are not under another selected one.
  List<EditorBlock> get _rangeRoots {
    final blocks = [
      for (final p in _range.parts)
        if (!p.hidden && !isTitleBlock(p.block.node)) p.block,
    ];
    final ids = {for (final b in blocks) b.node.id};
    return [
      for (final b in blocks)
        if (!ids.contains(_parentOf(b)) && !ids.contains(_parentThroughList(b)))
          b,
    ];
  }

  /// The parent of [block], or what its list of to-dos is under (FR-3.32).
  String _parentThroughList(EditorBlock block) {
    final parent = _findEditorBlock(_parentOf(block));
    return parent != null && _isTodoList(parent)
        ? _parentOf(parent)
        : _parentOf(block);
  }

  /// Tab and Shift+Tab over the selected blocks (FR-3.28).
  void _indentRange({required bool out}) {
    final roots = _rangeRoots;
    _rangeHeld = true;
    for (final b in out ? roots.reversed : roots) {
      out ? outdent(b) : indent(b);
    }
    _rangeHeld = false;
    // The selection is drawn anew on the rows that moved.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _range.active) _focusRange();
    });
  }

  /// Moves the selected blocks together one place up or down among their
  /// siblings (FR-3.28): the block next to them goes to their other side.
  void _moveRangeBlocks(int delta) {
    final roots = _rangeRoots;
    if (roots.isEmpty) return;
    final parent = _parentOf(roots.first);
    if (roots.any((b) => _parentOf(b) != parent)) return;
    final int beside;
    if (delta < 0) {
      beside = _previousSibling(editorBlocks.indexOf(roots.first));
      if (beside < 0) return;
    } else {
      beside = _subtreeEnd(editorBlocks.indexOf(roots.last));
      if (beside >= editorBlocks.length) return;
    }
    final other = editorBlocks[beside];
    if (isTitleBlock(other.node) || _parentOf(other) != parent) return;
    _rangeHeld = true;
    for (var i = 0; i < roots.length; i++) {
      moveBlock(other, -delta);
    }
    _rangeHeld = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_range.active) return;
      _focusRange();
      _showRow(delta < 0 ? roots.first : roots.last);
    });
  }
}
