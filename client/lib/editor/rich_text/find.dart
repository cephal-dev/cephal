part of '../rich_text_editor.dart';

/// Find and replace (FR-3.23).
mixin _Find on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding {
  /// The blocks searched by the last [find], in its order (FR-3.23).
  List<EditorBlock> _findTargets = const [];

  /// Whether the text of [block] is searched: not an image, a PDF or a
  /// bookmark (their text is a file or a URL), not a transcluded block (its
  /// text is only an id). Code blocks are searched.
  bool _isSearchable(EditorBlock block) {
    final type = block.node.type;
    return !type.isCard &&
        // Cells are searched; a table, a column or a row has no text.
        type != BlockType.table &&
        type != BlockType.tableColumn &&
        type != BlockType.tableRow &&
        block.referenceId == null;
  }

  /// Every occurrence of [query] in the searchable blocks. The [FindMatch]
  /// indexes are good until the next call.
  List<FindMatch> find(String query, {bool caseSensitive = false}) {
    _findTargets = [
      for (final b in editorBlocks)
        if (_isSearchable(b)) b,
    ];
    return FindReplace.find(
      [for (final b in _findTargets) b.text],
      query,
      caseSensitive: caseSensitive,
    );
  }

  /// Draws [matches] in their blocks, [current] (an index in [matches], or
  /// -1) apart from the others.
  void showFound(List<FindMatch> matches, int current) {
    final byBlock = <EditorBlock, List<(int, int)>>{};
    final currentOf = <EditorBlock, int>{};
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      if (m.block >= _findTargets.length) continue;
      final block = _findTargets[m.block];
      final ranges = byBlock.putIfAbsent(block, () => []);
      if (i == current) currentOf[block] = ranges.length;
      ranges.add((m.start, m.end));
    }
    for (final b in editorBlocks) {
      b.controller.setHighlights(byBlock[b] ?? const [], currentOf[b] ?? -1);
    }
  }

  /// The text selected in the block the caret is in, when it is on one line:
  /// what Ctrl/Cmd+F searches first.
  String? get selectedText {
    if (editorBlocks.isEmpty) return null;
    final block =
        editorBlocks[focusedBlockIndex.clamp(0, editorBlocks.length - 1)];
    if (!block.focusNode.hasFocus) return null;
    final selection = block.selection;
    if (!selection.isValid || selection.isCollapsed) return null;
    final text = selection.textInside(block.text);
    return text.contains('\n') ? null : text;
  }

  /// Removes every highlight.
  void clearFound() => showFound(const [], -1);

  EditorBlock? _targetOf(FindMatch match) =>
      match.block < _findTargets.length ? _findTargets[match.block] : null;

  /// Scrolls until the block holding [match] is on screen. A block far away
  /// is not built yet: jump close to where it should be first.
  Future<void> revealFound(FindMatch match) async {
    final block = _targetOf(match);
    if (block == null) return;
    await _reveal(block, alignment: 0.3);
  }

  /// Puts the caret on [match] (selected) in its block, when the find bar
  /// closes.
  void focusFound(FindMatch match) {
    final block = _targetOf(match);
    if (block == null) return;
    final length = block.text.length;
    block.selection = TextSelection(
      baseOffset: match.start.clamp(0, length),
      extentOffset: match.end.clamp(0, length),
    );
    block.focusNode.requestFocus();
  }

  /// Replaces the occurrence [match] by [replacement].
  void replaceFound(FindMatch match, String replacement) {
    final block = _targetOf(match);
    if (block == null) return;
    final text = block.text;
    if (match.end > text.length) return;
    _setText(block, FindReplace.replaceOne(text, match, replacement));
  }

  /// Replaces every occurrence of [query] in the note in one step. Returns
  /// what [undoReplaceAll] needs: for each changed block, its text before and
  /// after.
  Map<String, (String, String)> replaceAllFound(
    String query,
    String replacement, {
    bool caseSensitive = false,
  }) {
    final changed = <String, (String, String)>{};
    for (final block in [
      for (final b in editorBlocks)
        if (_isSearchable(b)) b,
    ]) {
      final before = block.text;
      final after = FindReplace.replaceAll(
        before,
        query,
        replacement,
        caseSensitive: caseSensitive,
      );
      if (after == before) continue;
      changed[block.node.id] = (before, after);
      _setText(block, after);
    }
    return changed;
  }

  /// Puts back the text of the blocks [replaceAllFound] changed, leaving
  /// alone a block typed in since. Returns how many came back.
  int undoReplaceAll(Map<String, (String, String)> changed) {
    var restored = 0;
    for (final MapEntry(key: id, value: (before, after)) in changed.entries) {
      final block = _findEditorBlock(id);
      if (block == null || block.text != after) continue;
      _setText(block, before);
      restored++;
    }
    return restored;
  }
}
