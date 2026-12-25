part of '../rich_text_editor.dart';

const _stillWriting = Duration(seconds: 10);

bool _isTodoList(EditorBlock b) => b.node.type == BlockType.todoList;

/// What every part of the editor shares: the blocks, in one flat list.
abstract class _EditorBase extends State<RichTextEditor> {
  late HeaderState headerState;
  int focusedBlockIndex = 0;
  late List<EditorBlock> editorBlocks;

  /// Media inserted from the `/` menu whose text (OCR, PDF) is still to be
  /// indexed once the note holding them has been saved.
  final List<(String, BlockType, String)> _pendingIndex = [];

  /// Every block of the note is selected (Ctrl/Cmd+A on an already fully
  /// selected block). Ctrl/Cmd+C then copies the note as Markdown.
  bool _allSelected = false;

  /// How many blocks reference each block of this note (FR-5.13).
  Map<String, int> _refCounts = {};

  /// The preview of the link under the pointer (FR-5.16).
  LinkPreviewPopup? _preview;

  /// Scrolls the blocks; used to bring a found occurrence into view.
  final ScrollController _scroll = ScrollController();

  /// Files of images and PDFs added or taken out while the note was open.
  /// One that no block uses any more is deleted when the editor closes, not
  /// at once: an undo can still bring its block back.
  final Set<String> _filesToCheck = {};

  void _notifyEdited() => widget.onEdited?.call();

  /// The text of every block that holds words, the title left out (FR-3.27).
  List<String> get bodyTexts => [
    for (final b in editorBlocks.skip(1))
      if (_holdsWords(b.node.type)) b.text,
  ];

  static bool _holdsWords(BlockType type) => switch (type) {
    BlockType.image ||
    BlockType.document ||
    BlockType.file ||
    BlockType.audio ||
    BlockType.webbookmark ||
    BlockType.vaultRef ||
    BlockType.note ||
    BlockType.folder ||
    // A table's words are its cells' (FR-3.24).
    BlockType.table ||
    BlockType.tableColumn ||
    BlockType.tableRow => false,
    _ => true,
  };

  /// The text selected in the block being edited, or null without a
  /// selection.
  String? get selectionText {
    for (final b in editorBlocks) {
      if (!b.focusNode.hasFocus) continue;
      final selection = b.selection;
      if (!selection.isValid || selection.isCollapsed) return null;
      return selection.textInside(b.text);
    }
    return null;
  }

  /// When the text of a block last changed, to tell a user who is writing
  /// from a caret that only stands there (a phone puts it at the note's end).
  DateTime? _lastTyped;

  void _clearAllSelected() {
    if (_allSelected && mounted) setState(() => _allSelected = false);
  }

  EditorBlock? _findEditorBlock(String blockId) {
    for (final block in editorBlocks) {
      if (block.node.id == blockId) return block;
    }
    return null;
  }

  /// The block the caret was last in: the one a refactoring acts on (FR-10.x).
  /// Null when the note has no block.
  BlockNode? get focusedNode =>
      editorBlocks.isEmpty
          ? null
          : editorBlocks[focusedBlockIndex.clamp(0, editorBlocks.length - 1)]
              .node;

  /// True when [node] is the first block, which holds the note's title.
  bool isTitleBlock(BlockNode node) =>
      editorBlocks.isNotEmpty && editorBlocks.first.node.id == node.id;

  void _setText(EditorBlock block, String text) {
    final offset = block.selection.baseOffset.clamp(0, text.length);
    block.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  /// Blocks that hold no text field: the cursor cannot go into them.
  bool _isProtectedBlock(EditorBlock block) =>
      block.node.type.isCard ||
      _isTodoList(block) ||
      block.referenceId != null;

  // What the parts of the editor ask of one that comes after them.

  /// The view of [node], with everything it tells the editor.
  EditorBlock _makeEditorBlock(BlockNode node);

  /// Notes the change just made, once this turn is over (`undo.dart`).
  void _observeSoon();

  /// Closes the lists that open while typing (`completion.dart`).
  void _closeOverlays();

  /// The blocks folded, by their id (`folding.dart`).
  Set<String> get _folded;

  /// The blocks the list does not show (`folding.dart`).
  Set<String> get _hidden;

  /// Ends the selection over several blocks (`ranges.dart`).
  void _clearRange();

  /// Marks the `[[links]]` that point to no note (`links.dart`).
  Future<void> refreshLinkStatus();

  /// Inserts [node] after [after], or in its place (`media.dart`).
  EditorBlock? _insertBlock(
    EditorBlock after,
    BlockNode node, {
    List<BlockNode> subtree = const [],
  });

  /// Inserts a voice recording after [after] (`voice.dart`).
  Future<({String audioId, String reference})?> insertVoiceRecording(
    String wavPath, {
    EditorBlock? after,
  });
}
