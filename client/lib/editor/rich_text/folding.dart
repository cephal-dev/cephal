part of '../rich_text_editor.dart';

/// Folding (FR-3.29, nesting design §2.3, §4.4).
mixin _Folding on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice {
  Future<void> _reveal(EditorBlock block, {required double alignment}) async {
    // What has to be shown is unfolded first (FR-3.29).
    if (_unfoldToShow(block)) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    for (var attempt = 0; attempt < 6; attempt++) {
      final context = block.focusNode.context;
      if (context != null && context.mounted) {
        await Scrollable.ensureVisible(
          context,
          alignment: alignment,
          duration: const Duration(milliseconds: 150),
        );
        return;
      }
      final shown = _visibleBlocks;
      if (!_scroll.hasClients || shown.length < 2) return;
      final index = shown.indexOf(block);
      if (index == -1) return;
      final position = _scroll.position;
      _scroll.jumpTo(
        (position.maxScrollExtent * index / (shown.length - 1)).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
  }

  /// The blocks folded now, and as the database has them.
  @override
  final Set<String> _folded = {};
  Set<String> _foldsSaved = {};

  /// The blocks a fold hides, worked out at each build.
  @override
  Set<String> _hidden = {};

  /// The blocks drawn: those no fold hides.
  /// The folds read when the note opened; the caret waits for them.
  Future<void>? _foldsLoaded;

  List<EditorBlock> get _visibleBlocks => [
    for (final b in editorBlocks)
      if (!_hidden.contains(b.node.id)) b,
  ];

  Future<void> _loadFolds() async {
    // A note with nothing that can fold has no fold to read.
    _computeDepths();
    var foldable = false;
    for (var i = 0; i < editorBlocks.length && !foldable; i++) {
      foldable = !isTitleBlock(editorBlocks[i].node) && _foldEnd(i) > i + 1;
    }
    if (!foldable) return;
    try {
      final db = await BlockDatabase.instance.database;
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT p.block_id AS id FROM note_blocks nb
        CROSS JOIN block_property p ON p.block_id = nb.id
        WHERE p.key = ?
        ''',
        [widget.node.id, BlockPropertyDatabase.keyCollapsed],
      );
      final ids = {for (final r in rows) r['id'] as String};
      if (!mounted || ids.isEmpty) return;
      setState(() {
        _foldsSaved = ids;
        _folded.addAll(ids);
      });
    } catch (e) {
      debugPrint('Folds not read: $e');
    }
  }

  /// The blocks to mark folded and to unmark in the database, for the
  /// save: only blocks still in the note.
  ({Set<String> fold, Set<String> unfold}) get foldChanges {
    final ids = {for (final b in editorBlocks) b.node.id};
    final now = _folded.intersection(ids);
    return (
      fold: now.difference(_foldsSaved),
      unfold: _foldsSaved.intersection(ids).difference(now),
    );
  }

  /// The save wrote [foldChanges].
  void foldsSaved() => _foldsSaved = {..._folded};

  /// The index after what the block at [index] hides when folded: its
  /// children, or for a heading its section (up to the next heading of the
  /// same or a higher level, at its depth).
  int _foldEnd(int index) {
    final block = editorBlocks[index];
    final level = _headingLevel(block.node.type);
    if (level == null) return _subtreeEnd(index);
    var end = index + 1;
    while (end < editorBlocks.length) {
      final b = editorBlocks[end];
      if (b.depth < block.depth) break;
      if (b.depth == block.depth) {
        final other = _headingLevel(b.node.type);
        if (other != null && other <= level) break;
      }
      end++;
    }
    return end;
  }

  static int? _headingLevel(BlockType type) => switch (type) {
    BlockType.heading1 => 1,
    BlockType.heading2 => 2,
    BlockType.heading3 => 3,
    _ => null,
  };

  /// Works out what can fold, what is folded and what that hides.
  void _computeFolds() {
    final hidden = <String>{};
    // Dictations (FR-9.7) are hidden unless their block shows them, and do
    // not make it foldable.
    final byId = {for (final b in editorBlocks) b.node.id: b};
    final dictations = <String>{};
    for (final b in editorBlocks) {
      b.recordings = 0;
    }
    for (final b in editorBlocks) {
      if (!_isDictation(b, byId)) continue;
      final parent = byId[_parentOf(b)]!;
      parent.recordings++;
      // One with no text yet shows, with its "Transcribe".
      if (!_recordingsShown.contains(parent.node.id) &&
          parent.text.trim().isNotEmpty) {
        dictations.add(b.node.id);
      }
    }
    for (final b in editorBlocks) {
      b.recordingsShown = _recordingsShown.contains(b.node.id);
      b.onToggleRecordings = () => toggleRecordings(b);
    }
    var hideUntil = -1;
    for (var i = 0; i < editorBlocks.length; i++) {
      final b = editorBlocks[i];
      if (i < hideUntil) {
        hidden.add(b.node.id);
        b.foldable = false;
        b.folded = false;
        continue;
      }
      if (dictations.contains(b.node.id) || b.isTablePart) {
        // A table's parts are drawn by the table (FR-3.24).
        hidden.add(b.node.id);
        b.foldable = false;
        b.folded = false;
        continue;
      }
      final end = _foldEnd(i);
      final folds = editorBlocks
          .sublist(i + 1, end)
          .any((c) => !dictations.contains(c.node.id));
      // A list of to-dos does not fold: its items do (FR-3.32).
      b.foldable =
          folds &&
          !isTitleBlock(b.node) &&
          !_isTodoList(b) &&
          b.node.type != BlockType.table;
      b.folded = b.foldable && _folded.contains(b.node.id);
      b.hiddenCount =
          b.folded
              ? editorBlocks
                  .sublist(i + 1, end)
                  .where(
                    (c) => !_isTodoList(c) && !dictations.contains(c.node.id),
                  )
                  .length
              : 0;
      b.onToggleFold = () => toggleFold(b);
      b.onToggledDone = () => _onToggledDone(b);
      if (b.folded) hideUntil = end;
    }
    _hideDone(hidden);
    _hidden = hidden;
  }

  /// Folds or unfolds [block]. The caret leaves what gets hidden.
  void toggleFold(EditorBlock block) {
    if (!block.foldable) return;
    setState(() {
      if (!_folded.remove(block.node.id)) _folded.add(block.node.id);
    });
    if (_folded.contains(block.node.id)) {
      final index = editorBlocks.indexOf(block);
      final end = _foldEnd(index);
      final focused = editorBlocks.indexWhere((b) => b.focusNode.hasFocus);
      if (focused > index && focused < end) block.focusNode.requestFocus();
    }
    // Saved with the note, after the usual pause.
    widget.onContentChanged?.call();
  }

  /// Shows [block]: unfolds what hides it, and draws it again if it is a
  /// ticked to-do (or under one) that is hidden. True when something changed.
  bool _unfoldToShow(EditorBlock block) {
    final index = editorBlocks.indexOf(block);
    if (index < 0) return false;
    final revealed = _revealDone(index);
    final unfold = <String>{};
    for (var i = 0; i < index; i++) {
      final b = editorBlocks[i];
      if (_folded.contains(b.node.id) && _foldEnd(i) > index) {
        unfold.add(b.node.id);
      }
    }
    if (unfold.isEmpty) return revealed;
    setState(() => _folded.removeAll(unfold));
    widget.onContentChanged?.call();
    return true;
  }
}
