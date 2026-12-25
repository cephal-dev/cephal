part of '../rich_text_editor.dart';

/// Outline (FR-4.13) and scrolling to a block (FR-5.13, FR-5.15).
mixin _Outline on _EditorBase, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding {
  /// The headings of the note as they are on screen.
  List<OutlineHeading> get headings => NoteOutline.headingsOf([
    for (final b in editorBlocks) (b.node.id, b.node.type, b.text),
  ]);

  void _updateOutline() {
    final outline = widget.outline;
    if (outline == null || !mounted) return;
    outline.update(headings);
    _updateCurrentHeading();
  }

  bool _headingScheduled = false;

  /// [_updateCurrentHeading] once the list has moved: while it is told to
  /// scroll, its blocks are still where they were.
  void _updateHeadingSoon() {
    if (_headingScheduled) return;
    _headingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _headingScheduled = false;
      _updateCurrentHeading();
    });
  }

  /// Marks the heading the reader is under: the last one above a reading
  /// line a quarter down the editor.
  void _updateCurrentHeading() {
    final outline = widget.outline;
    if (outline == null || !mounted || !_scroll.hasClients) return;
    final list = context.findRenderObject();
    if (list is! RenderBox || !list.attached || !list.hasSize) return;
    final top = list.localToGlobal(Offset.zero).dy;
    final line = top + list.size.height / 4;
    // Blocks before the first one built are above the line.
    var firstBuilt = -1;
    String? current;
    for (var i = 0; i < editorBlocks.length; i++) {
      final box = _boxOf(editorBlocks[i]);
      if (box == null) {
        if (firstBuilt != -1) break;
        continue;
      }
      if (firstBuilt == -1) {
        firstBuilt = i;
        for (var j = 1; j < i; j++) {
          if (_isOutlineHeading(editorBlocks[j]))
            current = editorBlocks[j].node.id;
        }
      }
      if (box.localToGlobal(Offset.zero).dy > line) break;
      if (i > 0 && _isOutlineHeading(editorBlocks[i])) {
        current = editorBlocks[i].node.id;
      }
    }
    if (firstBuilt == -1) return;
    // At the very end, the last heading is the one being read even when it
    // could not reach the line.
    final position = _scroll.position;
    if (position.maxScrollExtent > 0 &&
        position.pixels >= position.maxScrollExtent - 1) {
      final last = outline.headings.lastOrNull;
      final block =
          last == null
              ? null
              : editorBlocks
                  .where((b) => b.node.id == last.blockId)
                  .firstOrNull;
      if (block != null && _boxOf(block) != null) current = last!.blockId;
    }
    outline.setCurrent(current);
  }

  bool _isOutlineHeading(EditorBlock block) =>
      NoteOutline.levelOf(block.node.type) != null &&
      InlineStyles.plain(block.text).trim().isNotEmpty;

  /// The box of [block] on screen; null while the list has not built it.
  RenderBox? _boxOf(EditorBlock block) {
    final context = block.focusNode.context;
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box;
  }

  /// Scrolls until the block [blockId] is at the top of the window, and puts
  /// the caret at its end when [focus] and the block takes text (not an
  /// image, a file, a bookmark or a transclusion). False when the note has
  /// no such block.
  Future<bool> scrollToBlock(String blockId, {bool focus = false}) async {
    final block = editorBlocks.where((b) => b.node.id == blockId).firstOrNull;
    if (block == null) return false;
    await _reveal(block, alignment: 0.05);
    if (focus && mounted && !_isProtectedBlock(block)) {
      block.selection = TextSelection.collapsed(offset: block.text.length);
      block.focusNode.requestFocus();
    }
    _updateCurrentHeading();
    return true;
  }
}
