part of '../rich_text_editor.dart';

/// Selecting text over several blocks (FR-3.34): the selection itself, made
/// with the mouse or the keyboard. Making it with a finger is in
/// `touch_ranges.dart`, what is done to it in `range_edits.dart`.
mixin _Ranges on _EditorBase, _Images, _Nesting, _Markdown, _Spelling, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Moving, _Outline, _References, _Editing, _Undo, _Focus, _Links {
  // Dragging the mouse out of a block, Shift+click in another one or Shift with
  // the arrows makes a [BlockRange]. The first block with text it covers keeps
  // the focus: it is the one that stays when the selection is replaced, so what
  // is typed lands in it.

  late final BlockRange _range = BlockRange(
    blocks: () => editorBlocks,
    isHidden: (b) => _hidden.contains(b.node.id),
    isWhole: _isRangeAtom,
    foldEnd: (index) => _foldEnd(index),
  );

  /// What is selected over several blocks, in document order; empty when
  /// nothing is.
  List<RangePart> get rangeParts => _range.parts;

  /// The blocks drawn by the last build.
  List<EditorBlock> _shown = const [];

  /// True while the selection or what it covers is being changed here: a
  /// change of the text from elsewhere ends it.
  bool _rangeHeld = false;

  /// The mouse button is down in the text of [_dragFrom], at [_dragOffset].
  int? _dragPointer;
  EditorBlock? _dragFrom;
  int _dragOffset = 0;
  Offset _dragAt = Offset.zero;

  /// The word the drag began on, all of it selected whichever way it goes;
  /// null when it began at [_dragOffset].
  TextRange? _dragWord;
  Timer? _dragScroll;

  /// The column the up and down arrows keep to.
  double? _rangeX;

  final GlobalKey _listKey = GlobalKey();

  bool _isRangeAtom(EditorBlock block) =>
      _isProtectedBlock(block) ||
      block.node.type == BlockType.table ||
      block.node.type == BlockType.query;

  @override
  void _clearRange() {
    _rangeX = null;
    _range.clear();
  }

  /// The text of a block changed: a selection made before no longer tells
  /// what it covers.
  void _rangeTextChanged() {
    if (!_rangeHeld && _range.active) _clearRange();
  }

  /// The focus left the note for another field: its selection goes, as that
  /// of a field does. A window that loses the focus keeps it.
  void _rangeFocusLost() {
    if (!_range.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rangeHeld || !_range.active) return;
      final now = FocusManager.instance.primaryFocus;
      if (now == null || now is FocusScopeNode) return;
      if (!editorBlocks.any((b) => b.focusNode == now)) _clearRange();
    });
  }

  // --- With the mouse

  /// The row under [global], or the closest one.
  EditorBlock? _rowAt(Offset global) {
    EditorBlock? closest;
    var distance = double.infinity;
    for (final b in _shown) {
      final row = b.row;
      if (row == null) continue;
      if (_isTodoList(b)) continue;
      final rect = row.localToGlobal(Offset.zero) & row.size;
      final d =
          global.dy < rect.top
              ? rect.top - global.dy
              : global.dy > rect.bottom
              ? global.dy - rect.bottom
              : 0.0;
      if (d < distance) {
        distance = d;
        closest = b;
      }
      if (d == 0) break;
    }
    return closest;
  }

  /// The place in the text of [block] closest to [global].
  int _offsetIn(EditorBlock block, Offset global) {
    if (_isRangeAtom(block)) return 0;
    final render = block.renderEditable;
    if (render == null) return 0;
    return render
        .getPositionForPoint(global)
        .offset
        .clamp(0, block.text.length);
  }

  bool _inField(EditorBlock block, Offset global) {
    final render = block.renderEditable;
    return render != null &&
        !_isRangeAtom(block) &&
        (Offset.zero & render.size).contains(render.globalToLocal(global));
  }

  /// A finger is put on the note (`touch_ranges.dart`).
  void _onTouchInNote(PointerDownEvent event);

  void _onRangePointerDown(PointerDownEvent event) {
    _endRangeDrag();
    if (event.kind != PointerDeviceKind.mouse) return _onTouchInNote(event);
    _dragWord = null;
    final at = event.position;
    if (event.buttons & kSecondaryMouseButton != 0) {
      // The menu of a right click on the selection is about the selection.
      final block = _rowAt(at);
      if (_range.active && block?.rangePart.value != null) {
        _holdRangeForClick();
      } else {
        _clearRange();
      }
      return;
    }
    if (event.buttons & kPrimaryMouseButton == 0) return _clearRange();

    final block = _rowAt(at);
    if (HardwareKeyboard.instance.isShiftPressed && block != null) {
      final focused =
          editorBlocks
              .where((b) => b.focusNode.hasFocus && !_isRangeAtom(b))
              .where((b) => !b.isTablePart && b.selection.isValid)
              .firstOrNull;
      final anchor = _range.anchor ?? focused;
      if (anchor != null) {
        final offset =
            _range.active ? _range.anchorOffset : anchor.selection.baseOffset;
        _dragPointer = event.pointer;
        _dragFrom = anchor;
        _dragOffset = offset;
        _dragAt = at;
        if (identical(anchor, block)) {
          final wasOver = _range.active;
          _clearRange();
          if (wasOver) {
            // The field still has the part that went to its edge.
            anchor.selection = TextSelection.collapsed(offset: offset);
          }
          return;
        }
        _holdRangeForClick();
        _setRange(anchor, offset, block, _offsetIn(block, at));
        return;
      }
    }

    _clearRange();
    if (block == null || !_inField(block, at)) return;
    _dragPointer = event.pointer;
    _dragFrom = block;
    _dragOffset = _offsetIn(block, at);
    _dragAt = at;
  }

  /// Keeps the selection while the fields take a click of their own, then
  /// gives the focus back to where typing goes.
  void _holdRangeForClick() {
    _rangeHeld = true;
    _rangeClick = true;
  }

  bool _rangeClick = false;

  void _onRangePointerMove(PointerMoveEvent event) {
    if (event.pointer != _dragPointer) return;
    if (event.buttons & kPrimaryMouseButton == 0) return;
    _dragAt = event.position;
    _dragRange();
    _dragScroll ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _scrollWithDrag(),
    );
  }

  void _dragRange() {
    final from = _dragFrom;
    if (from == null || !mounted) return;
    final view = _listRect;
    // Rows built out of sight are not under the mouse.
    final at =
        view == null
            ? _dragAt
            : Offset(_dragAt.dx, _dragAt.dy.clamp(view.top, view.bottom - 1));
    final to = _rowAt(at);
    if (to == null) return;
    if (identical(to, from)) {
      _onDragBackInField(from, at);
      return;
    }
    if (!_range.active) _closeOverlays();
    if (_dragWord case final word?) {
      final down = _shown.indexOf(to) > _shown.indexOf(from);
      _dragOffset = down ? word.start : word.end;
    }
    _setRange(from, _dragOffset, to, _offsetIn(to, at));
    _syncDragField();
  }

  /// The drag is back in the block it started in: the selection is the
  /// field's own.
  void _onDragBackInField(EditorBlock from, Offset at) {
    if (_range.active) _clearRange();
  }

  /// The field the drag started in goes on selecting as if it were alone, up
  /// to the closest place in its own text: it is put back to its part.
  void _syncDragField() {
    scheduleMicrotask(() {
      final from = _dragFrom;
      final part = from?.rangePart.value;
      if (!mounted || from == null || part == null) return;
      final wanted = TextSelection(
        baseOffset: part.start,
        extentOffset: part.end,
      );
      if (from.selection != wanted) from.selection = wanted;
    });
  }

  Rect? get _listRect {
    final box = _listKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// How close to the top or bottom of the note the mouse makes it scroll.
  static const _dragEdge = 28.0;

  void _scrollWithDrag() {
    final view = _listRect;
    if (!mounted || view == null || !_scroll.hasClients) return;
    final above = view.top + _dragEdge - _dragAt.dy;
    final below = _dragAt.dy - (view.bottom - _dragEdge);
    final over = below > 0 ? below : (above > 0 ? -above : 0.0);
    if (over == 0) return;
    final position = _scroll.position;
    final to = (position.pixels + (over / 3).clamp(-24.0, 24.0)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels) return;
    _scroll.jumpTo(to);
    WidgetsBinding.instance.addPostFrameCallback((_) => _dragRange());
  }

  void _onRangePointerUp(PointerEvent event) {
    // A finger is followed on its own (`touch_ranges.dart`).
    if (event.kind != PointerDeviceKind.mouse) return;
    // A menu open on a block closes when that block loses the focus.
    final menu = _rangeClick && event.pointer != _dragPointer;
    if (event.pointer == _dragPointer) {
      _syncDragField();
      _endRangeDrag();
    }
    if (!_range.active) {
      _rangeHeld = _rangeClick = false;
      return;
    }
    // Once the field has had this click too.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rangeHeld = _rangeClick = false;
      if (mounted && _range.active && !menu) _focusRange();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _endRangeDrag() {
    _dragPointer = null;
    _dragScroll?.cancel();
    _dragScroll = null;
    // [_dragFrom] stays until the next click, for [_syncDragField].
  }

  // --- The selection itself

  void _setRange(EditorBlock anchor, int from, EditorBlock extent, int to) {
    _preview?.leave();
    if (_allSelected) setState(() => _allSelected = false);
    _range.set(anchor, from, extent, to);
  }

  /// The block that stays when the selection is replaced.
  EditorBlock? get _rangeKeeper =>
      _range.parts.where((p) => p.isText).firstOrNull?.block;

  /// Gives the focus to the block typing goes to, with its part selected.
  void _focusRange() {
    final keeper = _rangeKeeper;
    final part = keeper?.rangePart.value;
    if (keeper == null || part == null) return _clearRange();
    final held = _rangeHeld;
    _rangeHeld = true;
    if (!keeper.focusNode.hasFocus) keeper.focusNode.requestFocus();
    keeper.selection = TextSelection(
      baseOffset: part.start,
      extentOffset: part.end,
    );
    _rangeHeld = held;
    _closeOverlays();
  }

  /// Ends the selection with the caret at one of its ends.
  void _collapseRange({required bool toEnd}) {
    final parts = _range.parts.where((p) => p.isText).toList();
    _clearRange();
    if (parts.isEmpty) return;
    final part = toEnd ? parts.last : parts.first;
    part.block.focusNode.requestFocus();
    part.block.selection = TextSelection.collapsed(
      offset: toEnd ? part.end : part.start,
    );
    _closeOverlays();
    _showRow(part.block);
  }

  /// Scrolls as little as needed to see [block].
  void _showRow(EditorBlock block) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = block.row, view = _listRect;
      if (!mounted || view == null || !_scroll.hasClients) return;
      if (row == null) {
        unawaited(_reveal(block, alignment: 0.3));
        return;
      }
      final rect = row.localToGlobal(Offset.zero) & row.size;
      var by = 0.0;
      if (rect.bottom > view.bottom) by = rect.bottom - view.bottom;
      if (rect.top - by < view.top) by = rect.top - view.top;
      if (by == 0) return;
      final position = _scroll.position;
      _scroll.jumpTo(
        (position.pixels + by).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  // --- With the keyboard

  static final _arrows = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  /// Shift with an arrow: extends the selection, into the next block at the
  /// edge of one. False leaves the key to the field.
  bool _extendRange(EditorBlock focused, LogicalKeyboardKey key, bool word) {
    final active = _range.active;
    if (!active &&
        (focused.isTablePart ||
            _isRangeAtom(focused) ||
            !focused.selection.isValid)) {
      return false;
    }
    final block = active ? _range.extent! : focused;
    final offset =
        active ? _range.extentOffset : focused.selection.extentOffset;
    final atom = _isRangeAtom(block);
    final text = block.text;

    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      _rangeX = null;
      final forward = key == LogicalKeyboardKey.arrowRight;
      final atEdge = atom || offset == (forward ? text.length : 0);
      if (!atEdge) {
        if (!active) return false;
        _extendTo(
          block,
          forward ? _after(text, offset, word) : _before(text, offset, word),
        );
        return true;
      }
      final next = _shownBeside(block, forward ? 1 : -1);
      if (next == null) return active;
      _extendTo(next, forward ? 0 : next.text.length);
      return true;
    }

    final down = key == LogicalKeyboardKey.arrowDown;
    final render = atom ? null : block.renderEditable;
    if (render != null) {
      final caret = render.getLocalRectForCaret(TextPosition(offset: offset));
      final x = _rangeX ??= render.localToGlobal(caret.center).dx;
      final line = render.preferredLineHeight;
      final y = caret.center.dy + (down ? line : -line);
      if (y >= 0 && y < render.size.height) {
        final at = Offset(x, render.localToGlobal(Offset(0, y)).dy);
        _extendTo(block, _offsetIn(block, at));
        return true;
      }
    }
    final next = _shownBeside(block, down ? 1 : -1);
    if (next == null) {
      // The first or the last line: up to its edge.
      if (!atom) _extendTo(block, down ? text.length : 0);
      return true;
    }
    final into = _isRangeAtom(next) ? null : next.renderEditable;
    if (into == null) {
      _extendTo(next, down ? 0 : next.text.length);
    } else {
      final y = down ? 1.0 : into.size.height - 1;
      final at = Offset(
        _rangeX ?? into.localToGlobal(Offset.zero).dx,
        into.localToGlobal(Offset(0, y)).dy,
      );
      _extendTo(next, _offsetIn(next, at));
    }
    return true;
  }

  /// Takes the moving end of the selection to [offset] in [block].
  void _extendTo(EditorBlock block, int offset) {
    final x = _rangeX;
    final focused =
        _range.anchor ?? editorBlocks.firstWhere((b) => b.focusNode.hasFocus);
    final from =
        _range.active ? _range.anchorOffset : focused.selection.baseOffset;
    if (identical(block, focused)) {
      _clearRange();
      focused.focusNode.requestFocus();
      focused.selection = TextSelection(baseOffset: from, extentOffset: offset);
    } else {
      _closeOverlays();
      _setRange(focused, from, block, offset);
      _focusRange();
      _showRow(block);
    }
    _rangeX = x;
  }

  /// The block with something to select drawn [delta] rows from [block].
  EditorBlock? _shownBeside(EditorBlock block, int delta) {
    var i = _shown.indexOf(block);
    if (i < 0) return null;
    do {
      i += delta;
      if (i < 0 || i >= _shown.length) return null;
    } while (_isTodoList(_shown[i]));
    return _shown[i];
  }

  static final _word = RegExp(r'[\p{L}\p{N}_]+', unicode: true);

  static int _after(String text, int offset, bool word) {
    if (!word) return offset + text.substring(offset).characters.first.length;
    final m = _word.allMatches(text, offset).firstOrNull;
    return m?.end ?? text.length;
  }

  static int _before(String text, int offset, bool word) {
    final before = text.substring(0, offset);
    if (!word) return offset - before.characters.last.length;
    return _word.allMatches(before).lastOrNull?.start ?? 0;
  }
}
