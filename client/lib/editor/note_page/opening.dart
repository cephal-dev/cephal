part of '../editor.dart';

/// Going to a place of the note, and to other notes: in this page or beside
/// (FR-4.12).
mixin _Opening on _NoteBase, _Saving, _Reading {
  @override
  bool get isVisible => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  Future<void> saveNow() => _save();

  @override
  Future<bool> saveForLeaving() async {
    if (!await _ensureUniqueTitle()) return false;
    await _save();
    return true;
  }

  @override
  Future<void> reveal({String? heading, String? blockId}) async {
    final editor = _editorKey.currentState;
    if (editor == null) return;
    var id = blockId;
    if (id == null && heading != null) {
      id = NoteOutline.find(editor.headings, heading)?.blockId;
    }
    if (id != null) await editor.scrollToBlock(id);
  }

  @override
  Future<bool> addTranscript(String blockId, List<String> paragraphs) async {
    if (!mounted || _deleted || _newer) return false;
    final editor = _editorKey.currentState;
    if (editor == null || !editor.addTranscript(blockId, paragraphs)) {
      return false;
    }
    await _save();
    return true;
  }

  /// Ctrl (Cmd on macOS) is held: a click on a link opens it beside.
  static bool get _commandHeld {
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  @override
  Future<void> openBeside(
    String noteId, {
    String? heading,
    String? blockId,
  }) async {
    if (noteId == widget.node.id) {
      return reveal(heading: heading, blockId: blockId);
    }
    final pane = widget.pane;
    if (pane != null) {
      return pane.openBeside(this, noteId, heading: heading, blockId: blockId);
    }
    // A narrow window has one pane: the note opens over this one.
    if (!NotePanes.fits(context)) {
      return _onNavigateToNote(
        noteId,
        heading: heading,
        blockId: blockId,
        beside: false,
      );
    }
    if (!await saveForLeaving()) return;
    final self = await NotePanes.load(widget.node.id);
    final target = await NotePanes.load(noteId);
    if (target == null || !mounted) return;
    if (self == null) {
      // This note was never saved (nothing typed): only the other one.
      return _onNavigateToNote(noteId, heading: heading, blockId: blockId);
    }
    _setFocusMode(false);
    await Navigator.of(context).pushReplacement(
      NotePanes.route(
        left: self,
        right: target,
        rightHeading: heading,
        rightBlockId: blockId,
      ),
    );
  }

  /// Brings the block or heading the note was opened for into view. On a
  /// phone the caret goes to its end, to write there, as it goes to the
  /// note's end when the note is opened for itself (FR-3.31).
  Future<void> _scrollToTarget() async {
    final editor = _editorKey.currentState;
    if (editor == null) return;
    var id = widget.scrollToBlockId;
    final heading = widget.scrollToHeading;
    if (id == null && heading != null) {
      id = NoteOutline.find(editor.headings, heading)?.blockId;
    }
    if (id != null) {
      await editor.scrollToBlock(id, focus: _NoteBase._isPhone && widget.pane == null);
    }
  }

  /// A heading of the outline was chosen (FR-4.13).
  void _goToHeading(String blockId) {
    _editorKey.currentState?.scrollToBlock(blockId);
  }

  /// Saves the current note and opens [noteId] in a new Editor page, scrolled
  /// to [heading] (FR-5.15) or to [blockId] (FR-5.13) when given.
  Future<void> _onNavigateToNote(
    String noteId, {
    String? heading,
    String? blockId,
    bool? beside,
  }) async {
    // Ctrl/Cmd+click, or "Open beside" (FR-4.12).
    if (beside ?? _commandHeld) {
      return openBeside(noteId, heading: heading, blockId: blockId);
    }
    final pane = widget.pane;
    if (pane != null) {
      return pane.openHere(this, noteId, heading: heading, blockId: blockId);
    }
    if (!await _ensureUniqueTitle()) return;
    await _save();

    final noteNode = await _loadNote(noteId);
    if (noteNode == null || !mounted) return;

    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => Editor(
                node: noteNode,
                scrollToHeading: heading,
                scrollToBlockId: blockId,
              ),
        ),
      );
      if (mounted) setState(() => _backlinksVersion++);
    }
  }
}
