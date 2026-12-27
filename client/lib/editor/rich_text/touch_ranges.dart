part of '../rich_text_editor.dart';

/// Where a finger that may select over several blocks began.
enum _TouchFrom {
  /// A handle of the selection inside a field, drawn by the system.
  fieldHandle,

  /// A long press on a word, the finger still down.
  word,

  /// A handle of the selection over several blocks, drawn by the editor.
  rangeHandle,

  /// The note, while such a selection is there: a tap ends it.
  tap,
}

/// A finger followed from the moment it is down.
class _Touch {
  _Touch(
    this.pointer,
    this.from,
    this.start, {
    this.block,
    this.fixed = 0,
    this.shift = Offset.zero,
  }) : taken = from == _TouchFrom.rangeHandle;

  final int pointer;
  final _TouchFrom from;
  final Offset start;

  /// The end of the selection that stays where it is.
  final EditorBlock? block;
  final int fixed;

  /// From the finger, which is under the line, to the line.
  final Offset shift;

  /// The word of the long press, once it is one.
  TextRange? word;

  /// The editor selects; until then the field does, as if it were alone.
  bool taken;
}

/// Selecting over several blocks with a finger (FR-3.34).
///
/// A field shows handles around what is selected in it, and keeps them inside
/// its own text. As long as the finger stays in the block, they are the
/// system's. Once it is in another one, the editor takes over: it draws its own
/// ([RangeHandles]) at the two ends, and puts the field, which goes on
/// following the finger, back to its part.
mixin _TouchRanges on _EditorBase, _Images, _Nesting, _Markdown, _Spelling, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Moving, _Outline, _References, _Editing, _Undo, _Focus, _Links, _Ranges {
  _Touch? _touch;
  Timer? _touchHold;

  /// The selection over several blocks was made with a finger: it has handles
  /// and a bar of actions.
  final ValueNotifier<bool> _byTouch = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _range.addListener(_onRangeChanged);
    // The field's handles are drawn over the page, not in the note: this is
    // how the editor hears of a finger on them.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAnyPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAnyPointer);
    _touchHold?.cancel();
    final shown = widget.touchRange;
    if (shown != null && shown.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => shown.value = false);
    }
    _range.dispose();
    _byTouch.dispose();
    super.dispose();
  }

  void _onRangeChanged() {
    if (_range.active) return;
    if (_byTouch.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _forgetParts());
    }
    _setByTouch(false);
  }

  /// A field keeps what it had selected when the focus leaves it, and shows no
  /// handles when a long press selects the same word again.
  void _forgetParts() {
    if (!mounted || _range.active) return;
    for (final b in editorBlocks) {
      final selection = b.selection;
      if (b.focusNode.hasFocus || !selection.isValid) continue;
      if (!selection.isCollapsed) {
        b.selection = const TextSelection.collapsed(offset: -1);
      }
    }
  }

  void _setByTouch(bool value) {
    _byTouch.value = value;
    widget.touchRange?.value = value;
  }

  // --- Following the finger

  @override
  void _onTouchInNote(PointerDownEvent event) {
    if (_touch != null) return;
    final at = event.position;
    if (_range.active) {
      _touch = _Touch(event.pointer, _TouchFrom.tap, at);
    } else {
      final block = _rowAt(at);
      if (block == null || !_inField(block, at)) return;
      _touch = _Touch(event.pointer, _TouchFrom.word, at, block: block);
    }
    _touchHold = Timer(kLongPressTimeout, _onTouchHeld);
  }

  /// The finger stayed where it is long enough for the field to select the
  /// word under it: the field, which is asked first, has done so.
  void _onTouchHeld() {
    final touch = _touch;
    if (touch == null || !mounted) return;
    if (touch.from == _TouchFrom.tap) {
      _touch = null;
      _clearRange();
      return;
    }
    final block = touch.block!, word = block.selection;
    if (!block.focusNode.hasFocus || !word.isValid || word.isCollapsed) {
      // On iOS, a long press in the field being typed in moves its caret.
      _touch = null;
      return;
    }
    touch.word = TextRange(start: word.start, end: word.end);
  }

  /// The finger scrolls: it selects nothing.
  void _onTouchScroll() {
    if (_touch?.taken ?? true) return;
    _dropTouch();
  }

  void _dropTouch() {
    _touchHold?.cancel();
    _touch = null;
  }

  void _onAnyPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      if (event.kind == PointerDeviceKind.mouse || _range.active) return;
      // A handle may lie over the text: it then comes before the text.
      if (_touch != null && _touch!.pointer != event.pointer) return;
      final touch = _fieldHandleAt(event);
      if (touch == null) return;
      _touchHold?.cancel();
      _touch = touch;
      return;
    }
    final touch = _touch;
    if (touch == null || event.pointer != touch.pointer || !mounted) return;
    if (event is PointerMoveEvent) {
      _onTouchMove(touch, event.position);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _onTouchEnd(touch, cancelled: event is PointerCancelEvent);
    }
  }

  void _onTouchMove(_Touch touch, Offset position) {
    final still = (position - touch.start).distance <= kTouchSlop;
    if (touch.from == _TouchFrom.tap ||
        (touch.from == _TouchFrom.word && touch.word == null)) {
      if (!still) _dropTouch();
      return;
    }
    _dragAt = position + touch.shift;
    if (!touch.taken) {
      if (identical(_rowAt(_dragAt), touch.block)) return;
      touch.taken = true;
    }
    _dragFrom = touch.block;
    _dragOffset = touch.fixed;
    _dragWord = touch.word;
    _dragRange();
    _dragScroll ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _scrollWithDrag(),
    );
  }

  void _onTouchEnd(_Touch touch, {required bool cancelled}) {
    _dropTouch();
    if (touch.from == _TouchFrom.tap) {
      // Once the field has had this tap: it ends the selection, and does not
      // follow the link it is on.
      if (!cancelled) scheduleMicrotask(_clearRange);
      return;
    }
    if (!touch.taken) return;
    _endRangeDrag();
    _dragWord = null;
    if (_range.active) {
      _hideFieldMenu(handles: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_range.active) return;
        _focusRange();
        _hideFieldMenu(handles: true);
        _showMovedEnd();
      });
      WidgetsBinding.instance.scheduleFrame();
    } else if (touch.from == _TouchFrom.rangeHandle) {
      _giveBackToField(touch.block!);
    }
  }

  /// The keyboard hidden to see more of the note stays hidden: the selection
  /// does without the focus, and its bar gives it back when it needs it.
  @override
  void _focusRange() {
    if (_byTouch.value && !editorBlocks.any((b) => b.focusNode.hasFocus)) {
      return;
    }
    super._focusRange();
  }

  // --- What the drag does, over what it does with the mouse

  @override
  void _syncDragField() {
    if (_touch == null) return super._syncDragField();
    _setByTouch(true);
    // The field with the focus draws its own selection: only its part.
    for (final b in editorBlocks) {
      if (!b.focusNode.hasFocus || _isRangeAtom(b)) continue;
      final part = b.rangePart.value;
      final wanted =
          part == null
              ? TextSelection.collapsed(
                offset: b.selection.extentOffset.clamp(0, b.text.length),
              )
              : TextSelection(baseOffset: part.start, extentOffset: part.end);
      if (b.selection != wanted) {
        b.selection = wanted;
        _closeOverlays();
      }
    }
    _hideFieldMenu(handles: _touch!.from == _TouchFrom.rangeHandle);
  }

  @override
  void _onDragBackInField(EditorBlock from, Offset at) {
    final touch = _touch;
    // The field follows a long press to its end by itself.
    if (touch == null || touch.from == _TouchFrom.word) {
      return super._onDragBackInField(from, at);
    }
    // One block with no text to select in: it stays selected.
    if (_isRangeAtom(from)) return;
    final to = _offsetIn(from, at);
    // The handles never meet: something stays selected.
    if (to == touch.fixed) return;
    super._onDragBackInField(from, at);
    if (!from.focusNode.hasFocus) from.focusNode.requestFocus();
    from.selection = TextSelection(baseOffset: touch.fixed, extentOffset: to);
    _closeOverlays();
  }

  // --- The handles of a field

  /// The handle of the field being typed in that a finger is put on.
  _Touch? _fieldHandleAt(PointerDownEvent event) {
    if (!mounted) return null;
    final block = _shown.where((b) => b.focusNode.hasFocus).firstOrNull;
    if (block == null || _isRangeAtom(block)) return null;
    final controls = fieldHandlesOf(block, context);
    if (controls == null) return null;
    final selection = block.selection;
    if (!selection.isValid || selection.isCollapsed) return null;

    _Touch? found;
    var closest = double.infinity;
    for (final start in [true, false]) {
      final line = _lineEnd(
        block,
        TextRange(start: selection.start, end: selection.end),
        start: start,
      );
      if (line == null) return null;
      final type =
          start ? TextSelectionHandleType.left : TextSelectionHandleType.right;
      final height = line.bottom.dy - line.top.dy;
      final handle =
          line.bottom - controls.getHandleAnchor(type, height) &
          controls.getHandleSize(height);
      final distance = (event.position - handle.center).distance;
      final reach = handle.expandToInclude(
        Rect.fromCircle(
          center: handle.center,
          radius: kMinInteractiveDimension / 2,
        ),
      );
      if (!reach.contains(event.position) || distance >= closest) continue;
      closest = distance;
      found = _Touch(
        event.pointer,
        _TouchFrom.fieldHandle,
        event.position,
        block: block,
        fixed: start ? selection.end : selection.start,
        shift: Offset.lerp(line.top, line.bottom, 0.5)! - event.position,
      );
    }
    return found;
  }

  /// Hides the menu and the magnifier of the field with the focus, and its
  /// handles too once no finger is on them.
  void _hideFieldMenu({bool handles = false}) {
    for (final b in editorBlocks) {
      if (!b.focusNode.hasFocus) continue;
      b.fieldState
        ?..hideToolbar(handles)
        ..hideMagnifier();
    }
  }

  /// The selection is in one block again: the field shows its own handles and
  /// its menu, as if it had never left it.
  void _giveBackToField(EditorBlock block) {
    final selection = block.selection;
    final field = block.fieldState;
    if (field == null || !selection.isValid || selection.isCollapsed) return;
    // A field shows its handles when what it has selected changes.
    block.selection = TextSelection.collapsed(offset: selection.extentOffset);
    field.userUpdateTextEditingValue(
      field.textEditingValue.copyWith(selection: selection),
      SelectionChangedCause.drag,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (field.mounted && !_range.active) field.showToolbar();
    });
  }

  // --- The handles of the selection over several blocks

  /// The line at an end of [part] of [block], on screen.
  ({Offset top, Offset bottom})? _lineEnd(
    EditorBlock block,
    TextRange part, {
    required bool start,
  }) {
    final render = block.renderEditable;
    if (render == null) return null;
    final points = render.getEndpointsForSelection(
      TextSelection(baseOffset: part.start, extentOffset: part.end),
    );
    final bottom = render.localToGlobal(
      (start ? points.first : points.last).point,
    );
    return (
      top: bottom - Offset(0, render.preferredLineHeight),
      bottom: bottom,
    );
  }

  /// Where an end of the selection is on screen, null while it is scrolled
  /// away.
  ({Offset top, Offset bottom})? _rangeEnd({required bool start}) {
    final parts = _range.parts.where((p) => !p.hidden);
    if (parts.isEmpty) return null;
    final part = start ? parts.first : parts.last;
    if (!part.atom) {
      return _lineEnd(
        part.block,
        TextRange(start: part.start, end: part.end),
        start: start,
      );
    }
    final row = part.block.row;
    if (row == null) return null;
    final rect = row.localToGlobal(Offset.zero) & row.size;
    return start
        ? (top: rect.topLeft, bottom: rect.bottomLeft)
        : (top: rect.topRight, bottom: rect.bottomRight);
  }

  /// A finger is put on a handle of the selection: the other end stays.
  void _grabRangeEnd(PointerDownEvent event, {required bool start}) {
    final anchor = _range.anchor, extent = _range.extent;
    final line = _rangeEnd(start: start);
    if (_touch != null || anchor == null || extent == null || line == null) {
      return;
    }
    final anchorFirst =
        editorBlocks.indexOf(anchor) < editorBlocks.indexOf(extent);
    final keepAnchor = anchorFirst != start;
    // Of an image, the handle is at the bottom: so is what it points at.
    final at =
        line.bottom.dy - line.top.dy > kMinInteractiveDimension * 2
            ? line.bottom - const Offset(0, 8)
            : Offset.lerp(line.top, line.bottom, 0.5)!;
    _touch = _Touch(
      event.pointer,
      _TouchFrom.rangeHandle,
      event.position,
      block: keepAnchor ? anchor : extent,
      fixed: keepAnchor ? _range.anchorOffset : _range.extentOffset,
      shift: at - event.position,
    );
  }

  /// Scrolls so that the handle just let go is all in the note, not under
  /// what is below it.
  void _showMovedEnd() {
    final anchor = _range.anchor, extent = _range.extent;
    if (anchor == null || extent == null || !_scroll.hasClients) return;
    final start = editorBlocks.indexOf(extent) < editorBlocks.indexOf(anchor);
    final line = _rangeEnd(start: start), view = _listRect;
    if (line == null || view == null) return;
    final under = line.bottom.dy + RangeHandles.reach - view.bottom;
    if (under <= 0) return;
    final position = _scroll.position;
    _scroll.jumpTo(
      math.min(position.pixels + under, position.maxScrollExtent),
    );
  }

  Widget _rangeHandles() => ValueListenableBuilder(
    valueListenable: _byTouch,
    builder:
        (context, touched, _) =>
            touched
                ? RangeHandles(
                  repaint: Listenable.merge([_range, _scroll]),
                  end: _rangeEnd,
                  onGrab: _grabRangeEnd,
                )
                : const SizedBox.shrink(),
  );
}
