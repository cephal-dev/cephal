import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/gestures.dart';
import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/components/vault/vault_pick_page.dart';
import 'package:Cephal/components/voice_note_sheet.dart';
import 'package:Cephal/components/voice_settings.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcription_queue.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/web/page_text.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/slash_commands.dart';
import 'package:Cephal/editor/widgets/block_drop_targets.dart';
import 'package:Cephal/editor/widgets/block_search_overlay.dart';
import 'package:Cephal/editor/widgets/slash_menu_overlay.dart';
import 'package:Cephal/editor/widgets/tag_search_overlay.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:Cephal/editor/blocks/block.dart';
import 'package:Cephal/editor/block_range.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/refactor_action.dart';
import 'package:Cephal/editor/find_replace.dart';
import 'package:Cephal/editor/note_history.dart';
import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/editor/todo_view.dart';
import 'package:Cephal/editor/widgets/range_highlight.dart';
import 'package:Cephal/editor/widgets/resizable_image.dart';
import 'package:Cephal/services/note_sections.dart';
import 'package:Cephal/utils/task_due.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/paste.dart';
import 'package:Cephal/editor/widgets/link_search_overlay.dart';
import 'package:Cephal/editor/widgets/link_preview.dart';
import 'package:Cephal/spell/spell_checker.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/utils/block_orders.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';

import 'dart:async';

import 'package:Cephal/editor/note_panes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class RichTextEditor extends StatefulWidget {
  final BlockNode node;
  final Function(List<BlockNode>)? onNodesUpdated;

  /// Called whenever the text of any block changes.
  final VoidCallback? onContentChanged;

  /// Called when the user taps a [[Note Title]] link. Receives the target note
  /// ID, and the heading of a `[[Note#Heading]]` link (FR-5.15) or the block
  /// to scroll to (FR-5.13).
  /// With [beside], the note opens next to this one (FR-4.12); null lets
  /// the editor decide from the keys held (Ctrl/Cmd).
  final Future<void> Function(
    String noteId, {
    String? heading,
    String? blockId,
    bool? beside,
  })?
  onNavigateToNote;

  /// The headings of the note and the one being read (FR-4.13), kept up to
  /// date for the outline panel.
  final NoteOutline? outline;

  /// Called on every change of text or selection in any block, for the counts
  /// of the focus mode (FR-3.27).
  final VoidCallback? onEdited;
  final bool autofocus;

  /// Puts the caret at the end of the note once it is shown (FR-3.31).
  final bool focusEnd;

  /// Puts the caret in the first line under the title once the note is open
  /// (the daily note, FR-4.11).
  final bool focusBody;

  /// Called when a block's context menu asks to move, promote or split at it.
  final void Function(BlockNode node, RefactorAction action)? onRefactor;

  /// Undo and redo of this note (FR-3.6). The page passes its own to show the
  /// buttons; without one the editor keeps its own.
  final NoteHistory? history;

  /// Told when a block is dragged by its handle, so that the page can offer
  /// other notes to drop it on (FR-3.4).
  final BlockDragController? drag;

  const RichTextEditor({
    super.key,
    required this.node,
    this.onNodesUpdated,
    this.onContentChanged,
    this.onNavigateToNote,
    this.autofocus = false,
    this.focusEnd = false,
    this.focusBody = false,
    this.onRefactor,
    this.history,
    this.drag,
    this.outline,
    this.onEdited,
  });

  @override
  RichTextEditorState createState() => RichTextEditorState();
}

class RichTextEditorState extends State<RichTextEditor> {
  late HeaderState headerState;
  int focusedBlockIndex = 0;
  late List<EditorBlock> editorBlocks;

  // ---------------------------------------------------------------------------
  // [[ autocomplete overlay state
  // ---------------------------------------------------------------------------

  OverlayEntry? _overlayEntry;
  EditorBlock? _activeLinkBlock;
  int _activeLinkBracketOffset = -1;
  String _linkSearchQuery = '';

  // `#` tag autocomplete overlay state
  OverlayEntry? _tagOverlayEntry;
  EditorBlock? _activeTagBlock;
  int _activeTagOffset = -1;
  String _tagQuery = '';

  // `((` block search overlay state (FR-5.10)
  OverlayEntry? _refOverlayEntry;
  EditorBlock? _activeRefBlock;
  int _activeRefOffset = -1;
  String _refQuery = '';

  // `/` menu state (FR-3.16)
  OverlayEntry? _slashEntry;
  EditorBlock? _slashBlock;
  int _slashOffset = -1;
  String _slashQuery = '';
  int _slashIndex = 0;

  /// Media inserted from the `/` menu whose text (OCR, PDF) is still to be
  /// indexed once the note holding them has been saved.
  final List<(String, BlockType, String)> _pendingIndex = [];

  /// Every block of the note is selected (Ctrl/Cmd+A on an already fully
  /// selected block). Ctrl/Cmd+C then copies the note as Markdown.
  bool _allSelected = false;

  /// How many blocks reference each block of this note (FR-5.13).
  Map<String, int> _refCounts = {};

  /// Re-checks which `[[links]]` point to no note, shortly after typing stops.
  Timer? _linkStatusTimer;

  StreamSubscription<BlockTextChanged>? _textEvents;

  /// The preview of the link under the pointer (FR-5.16).
  LinkPreviewPopup? _preview;

  /// Spell checking (FR-3.25): the text last checked of each block, the
  /// blocks waiting to be checked, and the corrections found so far.
  final Map<String, String> _spellChecked = {};
  final Set<EditorBlock> _spellPending = {};
  Timer? _spellTimer;
  final Map<String, List<String>> _corrections = {};

  /// Scrolls the blocks; used to bring a found occurrence into view.
  final ScrollController _scroll = ScrollController();

  /// The blocks searched by the last [find], in its order (FR-3.23).
  List<EditorBlock> _findTargets = const [];

  /// Undo and redo (FR-3.6).
  late final NoteHistory _history;
  late final bool _ownsHistory;

  /// True while the blocks are changed by an undo / redo or from elsewhere:
  /// such a change is not a step of its own.
  bool _quiet = false;

  /// A look at the note is due once the current change is over.
  bool _observeScheduled = false;

  /// Files of images and PDFs added or taken out while the note was open.
  /// One that no block uses any more is deleted when the editor closes, not
  /// at once: an undo can still bring its block back.
  final Set<String> _filesToCheck = {};

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    widget.node.children ??= [BlockNode.paragraphFromScratch(0)];
    editorBlocks = widget.node.children!.map(_makeEditorBlock).toList();
    // A note written before lists of to-dos, or imported, gets them now:
    // saved with the next save, not a step to undo (FR-3.32).
    final grouped = _groupTodoLists() | _ensureTableCells();
    if (grouped) _structureChanged();
    _ownsHistory = widget.history == null;
    _history = widget.history ?? NoteHistory();
    _history.reset(_snapshot());

    _textEvents = BlockTextEvents.stream.listen(_onBlockTextChanged);
    _scroll.addListener(_updateHeadingSoon);
    SpellChecker.instance.addListener(_recheckSpelling);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (grouped) {
        widget.onContentChanged?.call();
        widget.onNodesUpdated?.call(List.from(widget.node.children!));
      }
      refreshLinkStatus();
      refreshReferenceCounts();
      // Last: the reads above come first, as before folding (FR-3.29).
      _foldsLoaded = _loadFolds()
          .then((_) => _loadTodoViews())
          .then((_) => _loadImageWidths());
      _updateCurrentHeading();
      _recheckSpelling();
    });

    if (widget.focusBody) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusBodyStart();
      });
    } else if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusFirstBlock();
      });
    } else if (widget.focusEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusBodyEnd();
      });
    }
  }

  @override
  void dispose() {
    _hoveredList.dispose();
    _caretList.dispose();
    _linkStatusTimer?.cancel();
    _textEvents?.cancel();
    _dragScroll?.cancel();
    _preview?.dispose();
    _spellTimer?.cancel();
    SpellChecker.instance.removeListener(_recheckSpelling);
    _scroll.removeListener(_updateHeadingSoon);
    _scroll.dispose();
    _closeLinkOverlay();
    _closeTagOverlay();
    _closeRefOverlay();
    _closeSlashOverlay();
    _releaseUnusedFiles();
    if (_ownsHistory) _history.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Undo and redo (FR-3.6)
  // ---------------------------------------------------------------------------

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

  // ---------------------------------------------------------------------------
  // Outline (FR-4.13) and scrolling to a block (FR-5.13, FR-5.15)
  // ---------------------------------------------------------------------------

  /// The headings of the note as they are on screen.
  List<OutlineHeading> get headings => NoteOutline.headingsOf([
    for (final b in editorBlocks) (b.node.id, b.node.type, b.text),
  ]);

  void _notifyEdited() => widget.onEdited?.call();

  // ---------------------------------------------------------------------------
  // Spell check (FR-3.25)
  // ---------------------------------------------------------------------------

  /// Checks [block] again once the typing pauses, if its text changed.
  void _spellSoon(EditorBlock block) {
    if (_spellChecked[block.node.id] == block.text) return;
    _spellPending.add(block);
    _spellTimer?.cancel();
    _spellTimer = Timer(const Duration(milliseconds: 400), _runSpellCheck);
  }

  /// Checks every block again: the settings or the dictionary changed.
  void _recheckSpelling() {
    if (!mounted) return;
    _spellChecked.clear();
    _corrections.clear();
    _spellPending.addAll(editorBlocks);
    _spellTimer?.cancel();
    _spellTimer = Timer(Duration.zero, _runSpellCheck);
  }

  Future<void> _runSpellCheck() async {
    final blocks = _spellPending.toList();
    _spellPending.clear();
    final checker = SpellChecker.instance;
    for (final block in blocks) {
      if (!mounted) return;
      if (!editorBlocks.contains(block)) continue;
      final text = block.text;
      if (block.isCode || block.referenceId != null) {
        block.controller.misspelled = const [];
        _spellChecked[block.node.id] = text;
        continue;
      }
      final found = await checker.check(text);
      if (!mounted) return;
      _spellChecked[block.node.id] = text;
      block.controller.misspelled = found;
      // Ready for the menu of a right click or a long press.
      for (final (_, _, word) in found) {
        if (_corrections.containsKey(word)) continue;
        _corrections[word] = const [];
        checker.suggestions(word, context: text).then((list) {
          _corrections[word] = list;
        });
      }
    }
  }

  /// The corrections offered for the misspelled word at the caret of
  /// [block], and the action that adds it to the dictionary.
  List<ContextMenuButtonItem> _spellingItems(
    EditorBlock block,
    ContextMenuButtonItem Function(String label, VoidCallback action) item,
  ) {
    final offset = block.selection.baseOffset;
    if (offset < 0) return const [];
    final found = block.controller.misspelledAt(offset);
    if (found == null) return const [];
    final (start, end, word) = found;
    final l10n = AppLocalizations.of(context);
    void replace(String by) {
      final text = block.text;
      if (end > text.length || text.substring(start, end) != word) return;
      block.controller.value = TextEditingValue(
        text: text.replaceRange(start, end, by),
        selection: TextSelection.collapsed(offset: start + by.length),
      );
    }

    return [
      for (final s in (_corrections[word] ?? const <String>[]).take(4))
        item(s, () => replace(s)),
      item(
        l10n.spellAddToDictionary,
        () => SpellChecker.instance.addToDictionary(word),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Link preview (FR-5.16)
  // ---------------------------------------------------------------------------

  /// The inside of the `[[link]]` drawn under [global] in [block], or null.
  String? linkAtPoint(EditorBlock block, Offset global) {
    if (block.isCode) return null;
    final editable =
        block.focusNode.context?.findAncestorStateOfType<EditableTextState>();
    if (editable == null || !editable.mounted) return null;
    final render = editable.renderEditable;
    if (!render.attached || !render.hasSize) return null;
    final text = block.text;
    final links = BlockParser.parseLinks(text);
    if (links.isEmpty) return null;
    final local = render.globalToLocal(global);
    final offset = render.getPositionForPoint(global).offset;
    for (final link in links) {
      if (offset < link.start || offset > link.end) continue;
      final boxes = render.getBoxesForSelection(
        TextSelection(baseOffset: link.start, extentOffset: link.end),
      );
      if (boxes.any((b) => b.toRect().inflate(1).contains(local))) {
        return link.value.trim();
      }
    }
    return null;
  }

  void _onPointerHover(EditorBlock block, Offset global) {
    if (!previewOnHover) return;
    final link = linkAtPoint(block, global);
    final popup = _preview ??= LinkPreviewPopup(context: context);
    if (link == null || link.isEmpty) {
      popup.leave();
      return;
    }
    popup.hover(
      LinkPreviewTarget.link(link),
      global,
      onOpen: (_) => () => _onLinkTapped(link, beside: false),
      onOpenBeside:
          NotePanes.fits(context)
              ? (_) => () => _onLinkTapped(link, beside: true)
              : null,
    );
  }

  /// The `[[link]]` the caret or selection of [block] is in, or null.
  String? _linkAtCaret(EditorBlock block) {
    if (block.isCode) return null;
    final offset = block.selection.baseOffset;
    if (offset < 0) return null;
    return block.controller.linkTitleAtOffset(offset);
  }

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

  /// Deletes the files added or taken out during this session that no block
  /// uses any more, once the note has been saved for the last time.
  void _releaseUnusedFiles() {
    if (_filesToCheck.isEmpty) return;
    final used = {
      for (final b in editorBlocks)
        if (b.node.type.isAttachment) b.text,
    };
    final unused = _filesToCheck.difference(used);
    _filesToCheck.clear();
    if (unused.isEmpty) return;
    unawaited(() async {
      try {
        final db = await BlockDatabase.instance.database;
        for (final reference in unused) {
          await AttachmentStore.instance.deleteIfUnreferenced(db, reference);
        }
      } catch (e) {
        debugPrint('Could not release files: $e');
      }
    }());
  }

  /// The entries added to a block's context menu: a due date for a to-do item
  /// (FR-3.22), and the reorganising ones (FR-10.x). The first block is the
  /// title of the note: it has no reorganising entries.
  List<ContextMenuButtonItem> _contextMenuItems(EditorBlock block) {
    final l10n = AppLocalizations.of(context);
    ContextMenuButtonItem item(String label, VoidCallback action) =>
        ContextMenuButtonItem(
          type: ContextMenuButtonType.custom,
          label: label,
          onPressed: () {
            ContextMenuController.removeAny();
            action();
          },
        );
    final onRefactor = widget.onRefactor;
    final link = _linkAtCaret(block);
    // A cell's own menu is its table's (FR-3.24); these come first.
    if (block.isTablePart) {
      return [
        ..._spellingItems(block, item),
        if (link != null && link.isNotEmpty)
          item(
            l10n.linkPreviewAction,
            () => showLinkPreviewSheet(
              context,
              LinkPreviewTarget.link(link),
              onOpen: () => _onLinkTapped(link, beside: false),
            ),
          ),
      ];
    }
    return [
      ..._spellingItems(block, item),
      if (link != null && link.isNotEmpty)
        item(
          l10n.linkPreviewAction,
          () => showLinkPreviewSheet(
            context,
            LinkPreviewTarget.link(link),
            onOpen: () => _onLinkTapped(link, beside: false),
          ),
        ),
      if (link != null && link.isNotEmpty && NotePanes.fits(context))
        item(l10n.openBeside, () => _onLinkTapped(link, beside: true)),
      // Mostly for touch screens, which have no Tab key (FR-3.28).
      if (canIndent(block)) item(l10n.blockIndent, () => indent(block)),
      if (canOutdent(block)) item(l10n.blockOutdent, () => outdent(block)),
      if (block.isTodo) ...[
        item(l10n.dueSet, () => _pickDue(block)),
        if (TaskDue.parse(block.text) != null)
          item(l10n.dueRemove, () => _setDue(block, null)),
      ],
      if (onRefactor != null && !isTitleBlock(block.node)) ...[
        if (RefactoringService.canLeaveNote(block.node.type))
          item(
            l10n.takeOutOfNote,
            () => onRefactor(block.node, RefactorAction.takeOutOfNote),
          ),
        item(
          l10n.promoteBlockAction,
          () => onRefactor(block.node, RefactorAction.promoteBlock),
        ),
        item(
          l10n.moveBlockAction,
          () => onRefactor(block.node, RefactorAction.moveBlock),
        ),
        item(
          l10n.splitNoteAction,
          () => onRefactor(block.node, RefactorAction.splitNote),
        ),
      ],
    ];
  }

  /// Asks for a date, then for a time (cancelling the time keeps the date
  /// alone), and writes it into the text of the to-do item.
  Future<void> _pickDue(EditorBlock block) async {
    final current = TaskDue.parse(block.text);
    final now = DateTime.now();
    final l10n = AppLocalizations.of(context);
    final date = await showDatePicker(
      context: context,
      initialDate: current?.date ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 20),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: l10n.dueTimeHelp,
      initialTime:
          current != null && current.hasTime
              ? TimeOfDay.fromDateTime(current.date)
              : const TimeOfDay(hour: 9, minute: 0),
    );
    _setDue(
      block,
      time == null
          ? date
          : DateTime(date.year, date.month, date.day, time.hour, time.minute),
      withTime: time != null,
    );
  }

  void _setDue(EditorBlock block, DateTime? due, {bool withTime = false}) {
    final text = block.text;
    final next = TaskDue.withDue(text, due, withTime: withTime);
    if (next == text) return;
    block.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  EditorBlock _makeEditorBlock(BlockNode node) {
    late final EditorBlock block;
    block = EditorBlock(
      node,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
      onMerge: _mergeWithPreviousBlock,
      onStyleChanged: _onStyleChanged,
      onBecameBookmark: _onBecameBookmark,
      onContentChanged: _onContentChanged,
      onContextMenuItems: _contextMenuItems,
      onCapturePage: capturePage,
      onTranscribe: transcribe,
      lacksText: _lacksText,
      onTagSearchStarted: _onTagSearchStarted,
      onTagSearchEnded: _onTagSearchEnded,
      isTitle:
          () => editorBlocks.isNotEmpty && identical(editorBlocks.first, block),
      onLinkSearchStarted: _onLinkSearchStarted,
      onLinkSearchEnded: _onLinkSearchEnded,
      onLinkTapped: _onLinkTapped,
      onPointerHover: _onPointerHover,
      onPointerExit: (_) => _preview?.leave(),
      onCommandKey: _onCommandKey,
      onSlashSearchStarted: _onSlashSearchStarted,
      onSlashSearchEnded: _onSlashSearchEnded,
      onRemove: _removeBlock,
      imageWidthOf: (block) => _imageWidths[block.node.id],
      onImageWidth: setImageWidth,
      onInsertText:
          const {
                BlockType.image,
                BlockType.document,
                BlockType.file,
              }.contains(node.type)
              ? insertTextOf
              : null,
      onMarkdownPaste: _pasteMarkdown,
      onRefSearchStarted: _onRefSearchStarted,
      onRefSearchEnded: _onRefSearchEnded,
      findBlock: _findEditorBlock,
      onReferenceTapped: (noteId) => widget.onNavigateToNote?.call(noteId),
      onShowReferences: _showReferences,
      onArrowChange: _onArrowChanged,
    );
    block.referenceCount = _refCounts[node.id] ?? 0;
    block.hostNoteId = widget.node.id;
    block.onOpenNote =
        (noteId, {blockId}) =>
            widget.onNavigateToNote?.call(noteId, blockId: blockId);
    block.inRange = () => _range.active;
    block.rangeMenu = _rangeMenuItems;
    block.onRangeInput = (text) => unawaited(replaceRange(text));
    // Clicking or typing anywhere ends the selection of the whole note.
    block.controller.addListener(_clearAllSelected);
    block.controller.addListener(() => _observeBlockSoon(block));
    block.controller.addListener(_notifyEdited);
    block.controller.addListener(() => _spellSoon(block));
    block.focusNode.addListener(() {
      if (block.focusNode.hasFocus) {
        final index = editorBlocks.indexOf(block);
        if (index != -1) setState(() => focusedBlockIndex = index);
      } else {
        _rangeFocusLost();
        // A click elsewhere: the menus belong to the block being typed in.
        _closeOverlaysOf(block);
      }
    });
    return block;
  }

  /// When the text of a block last changed, to tell a user who is writing
  /// from a caret that only stands there (a phone puts it at the note's end).
  DateTime? _lastTyped;

  static const _stillWriting = Duration(seconds: 10);

  void _onContentChanged() {
    _lastTyped = DateTime.now();
    _rangeTextChanged();
    widget.onContentChanged?.call();
    _linkStatusTimer?.cancel();
    _linkStatusTimer = Timer(
      const Duration(milliseconds: 500),
      refreshLinkStatus,
    );
  }

  /// Marks the `[[links]]` that point to no note (FR-5.7). The note's own title
  /// counts as known: it may not be saved yet.
  Future<void> refreshLinkStatus() async {
    final links = {
      for (final b in editorBlocks)
        if (!b.isCode)
          for (final t in BlockParser.parseLinks(b.text))
            if (t.value.trim().isNotEmpty) t.value.trim(),
    };
    final ownTitle =
        editorBlocks.isEmpty
            ? ''
            : NoteTitles.normalize(editorBlocks.first.text);
    final unresolved = <String>{};
    final brokenHeadings = <String>{};
    if (links.isNotEmpty) {
      final titles = {for (final l in links) BlockParser.splitLink(l).title};
      final resolved = await LinkDatabase.instance.getNoteIdsByTitles(
        titles.toList(),
      );
      if (!mounted) return;
      final idOf = {
        for (final e in resolved.entries) NoteTitles.normalize(e.key): e.value,
      };
      final headingsOf = <String, List<OutlineHeading>>{};
      final db = await BlockDatabase.instance.database;
      for (final link in links) {
        final (:title, :heading) = BlockParser.splitLink(link);
        final key = NoteTitles.normalize(title);
        final own = key == ownTitle;
        if (!own && !idOf.containsKey(key)) {
          unresolved.add(NoteTitles.normalize(link));
          continue;
        }
        if (heading == null) continue;
        final List<OutlineHeading> list;
        if (own) {
          list = headings;
        } else {
          final id = idOf[key]!;
          list = headingsOf[id] ??= await NoteSections.headingsOf(db, id);
          if (!mounted) return;
        }
        if (NoteOutline.find(list, heading) == null) {
          brokenHeadings.add(NoteTitles.normalize(link));
        }
      }
    }
    for (final b in editorBlocks) {
      b.controller.unresolvedLinks = unresolved;
      b.controller.brokenHeadingLinks = brokenHeadings;
    }
  }

  // ---------------------------------------------------------------------------
  // Selection over several blocks (FR-3.34)
  // ---------------------------------------------------------------------------
  //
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
  Timer? _dragScroll;

  /// The column the up and down arrows keep to.
  double? _rangeX;

  final GlobalKey _listKey = GlobalKey();

  bool _isRangeAtom(EditorBlock block) =>
      _isProtectedBlock(block) ||
      block.node.type == BlockType.table ||
      block.node.type == BlockType.query;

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

  void _onRangePointerDown(PointerDownEvent event) {
    _endRangeDrag();
    if (event.kind != PointerDeviceKind.mouse) return _clearRange();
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
      // Back in the block it started in: the field's own selection.
      if (_range.active) _clearRange();
      return;
    }
    if (!_range.active) _closeOverlays();
    _setRange(from, _dragOffset, to, _offsetIn(to, at));
    _syncDragField();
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

    if (_arrows.contains(key)) {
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
        _styleRange(marker);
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
  void _styleRange(String marker) {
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

  // ---------------------------------------------------------------------------
  // Select all blocks and copy as Markdown
  // ---------------------------------------------------------------------------

  void _clearAllSelected() {
    if (_allSelected && mounted) setState(() => _allSelected = false);
  }

  bool _onCommandKey(EditorBlock block, LogicalKeyboardKey key, bool command) {
    if (_range.active) {
      final handled = _onRangeKey(block, key, command);
      if (handled != null) return handled;
    }
    // Undo and redo the note, not only the text field (FR-3.6).
    if (command && key == LogicalKeyboardKey.keyZ) {
      HardwareKeyboard.instance.isShiftPressed ? redo() : undo();
      return true;
    }
    if (command && key == LogicalKeyboardKey.keyY) {
      redo();
      return true;
    }

    // Move the block up or down (FR-3.19): Ctrl/Cmd+Shift or Alt+Shift with
    // an arrow.
    final keyboard = HardwareKeyboard.instance;
    if ((command || keyboard.isAltPressed) &&
        keyboard.isShiftPressed &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      final table = tableOf(block);
      moveBlock(table ?? block, key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      if (table != null && block.focusNode.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) block.focusNode.requestFocus();
        });
      }
      return true;
    }

    // The `/` menu takes the arrows, Enter, Tab and Escape while it is open.
    if (_slashBlock == block && !command) {
      final commands = SlashCommand.filter(
        _slashQuery,
        AppLocalizations.of(context),
      );
      if (commands.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowDown) {
          _slashIndex = (_slashIndex + 1) % commands.length;
          _slashEntry?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _slashIndex = (_slashIndex - 1 + commands.length) % commands.length;
          _slashEntry?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) {
          _applySlash(commands[_slashIndex.clamp(0, commands.length - 1)]);
          return true;
        }
      }
      if (key == LogicalKeyboardKey.escape) {
        _closeSlashOverlay();
        return true;
      }
    }

    // Shift with an arrow selects on into the next block (FR-3.34).
    if (keyboard.isShiftPressed &&
        _arrows.contains(key) &&
        !_allSelected &&
        _extendRange(block, key, command || keyboard.isAltPressed)) {
      return true;
    }

    // Ctrl/Cmd+. folds or unfolds the block (FR-3.29).
    if (command && key == LogicalKeyboardKey.period) {
      if (block.foldable) toggleFold(block);
      return true;
    }

    // Tab and Shift+Tab nest a block and take it out (FR-3.28).
    if (key == LogicalKeyboardKey.tab &&
        !command &&
        !_allSelected &&
        !block.isTablePart) {
      if (keyboard.isShiftPressed) {
        outdent(block);
      } else {
        indent(block);
      }
      return true;
    }

    // Bold, italic and inline code around the selection (FR-3.13),
    // strikethrough and highlight with Shift (FR-3.26). Not in code blocks,
    // shown as typed, nor in the title, which links point to.
    final shift = keyboard.isShiftPressed;
    final marker =
        command
            ? switch (key) {
              LogicalKeyboardKey.keyB => InlineStyles.bold,
              LogicalKeyboardKey.keyI => InlineStyles.italic,
              LogicalKeyboardKey.keyE => InlineStyles.code,
              LogicalKeyboardKey.keyX when shift => InlineStyles.strike,
              LogicalKeyboardKey.keyH when shift => InlineStyles.highlight,
              _ => null,
            }
            : null;
    if (marker != null && !_allSelected) {
      if (block.isCode || isTitleBlock(block.node)) return false;
      block.controller.value = InlineStyles.toggle(block.value, marker);
      return true;
    }

    if (command && key == LogicalKeyboardKey.keyA) {
      // First press: the text field selects its own text. Once that is
      // selected (or the block is empty), the next press selects every block.
      final text = block.text;
      final selection = block.selection;
      final textAllSelected =
          text.isEmpty ||
          (selection.isValid &&
              selection.start == 0 &&
              selection.end == text.length);
      if (!textAllSelected && !_allSelected) return false;
      if (!_allSelected) setState(() => _allSelected = true);
      return true;
    }

    if (!_allSelected) return false;

    if (command && key == LogicalKeyboardKey.keyC) {
      _copyAsMarkdown();
      return true;
    }

    // Deleting the whole note by accident is too easy: these keys only end
    // the selection.
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.escape) {
      setState(() => _allSelected = false);
      return true;
    }
    return false;
  }

  /// The note as Markdown, with references replaced by the text they point to.
  Future<String> markdown() =>
      _exportNodes([for (final b in editorBlocks) b.node]);

  Future<String> _exportNodes(
    List<BlockNode> nodes, {
    bool titled = true,
  }) async {
    final refs = <String, String?>{};
    for (final node in nodes) {
      for (final id in BlockParser.extractBlockRefIds(
        node.blockContent.content ?? '',
      )) {
        if (refs.containsKey(id)) continue;
        final local = _findEditorBlock(id);
        refs[id] =
            local != null
                ? local.text
                : (await BlockReferenceDatabase.instance.lookup(id))?.text;
      }
    }
    return MarkdownExporter.note(nodes, titled: titled, refs: refs);
  }

  Future<void> _copyAsMarkdown() async {
    final text = await markdown();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).noteCopiedAsMarkdown),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  EditorBlock? _findEditorBlock(String blockId) {
    for (final block in editorBlocks) {
      if (block.node.id == blockId) return block;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // `/` menu (FR-3.16) and media inside a note (FR-3.15)
  // ---------------------------------------------------------------------------

  void _onSlashSearchStarted(EditorBlock block, String query, int offset) {
    if (_slashBlock != block || _slashQuery != query) _slashIndex = 0;
    _slashBlock = block;
    _slashOffset = offset;
    _slashQuery = query;

    if (_slashEntry == null) {
      _slashEntry = OverlayEntry(builder: (_) => _buildSlashOverlay());
      Overlay.of(context).insert(_slashEntry!);
    } else {
      _slashEntry!.markNeedsBuild();
    }
  }

  void _onSlashSearchEnded(EditorBlock block) {
    if (_slashBlock == block) _closeSlashOverlay();
  }

  void _closeSlashOverlay() {
    _slashEntry?.remove();
    _slashEntry = null;
    _slashBlock = null;
    _slashOffset = -1;
    _slashQuery = '';
    _slashIndex = 0;
  }

  Widget _buildSlashOverlay() {
    final block = _slashBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: SlashMenuOverlay(
            commands: SlashCommand.filter(
              _slashQuery,
              AppLocalizations.of(context),
            ),
            selected: _slashIndex,
            onSelect: _applySlash,
          ),
        ),
      ),
    );
  }

  /// Runs a command of the menu: removes the `/query` that was typed, then
  /// changes the block's type, or inserts a picked image / PDF after it.
  Future<void> _applySlash(SlashCommand command) async {
    final block = _slashBlock;
    if (block == null) return;
    final start = _slashOffset;
    final text = block.text;
    final cursor = block.selection.baseOffset.clamp(0, text.length);
    _closeSlashOverlay();

    final kept = text.replaceRange(start.clamp(0, text.length), cursor, '');
    block.controller.value = TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: start.clamp(0, kept.length)),
    );

    if (command.isMedia) {
      await _insertMedia(block, command.type);
    } else if (command.type == BlockType.table) {
      insertTable(block);
    } else {
      block.setType(command.type);
      block.focusNode.requestFocus();
    }
  }

  Future<void> _insertMedia(EditorBlock after, BlockType type) async {
    if (type.isSecret) return _insertSecret(after);
    if (type == BlockType.audio) {
      await VoiceNoteSheet.recordBlock(
        context,
        (wav) => insertVoiceRecording(wav, after: after),
      );
      return;
    }
    final path = await MediaPickerService().pickMedia(type);
    if (path == null || !mounted) return;
    // "File" takes anything: an image or a PDF picked there is shown as one.
    await insertFiles(
      [path],
      after: after,
      type: type == BlockType.file ? null : type,
    );
  }

  /// Puts an item of the vault, chosen or made now, in the note (FR-11.17):
  /// the block holds its id only.
  Future<void> _insertSecret(EditorBlock after) async {
    final item = await VaultPickPage.pick(context);
    if (item == null || !mounted) return;
    final id = IdFactory.generate();
    final now = DateTime.now();
    _insertBlock(
      after,
      BlockNode(
        id: id,
        parentId: widget.node.id,
        type: BlockType.vaultRef,
        order: 0,
        blockContent: BlockContentFactory.create(blockId: id, content: item),
        children: [],
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Copies the files at [paths] into the app and inserts a block for each
  /// after [after] (the block in use, else the last one): an image, a PDF or
  /// a file block (FR-9.12), unless [type] says which. A big file asks first.
  /// Used by the `/` menu and by files dropped on the note.
  Future<void> insertFiles(
    List<String> paths, {
    EditorBlock? after,
    BlockType? type,
  }) async {
    final kept = await FileAttachment.confirmLarge(context, paths);
    var anchor = after ?? _lastFocusedOrLast();
    for (final path in kept) {
      if (!mounted || anchor == null) return;
      final inserted = await _insertFile(
        anchor,
        path,
        type ?? FileKinds.blockTypeFor(path),
      );
      if (inserted != null) anchor = inserted;
    }
  }

  /// Puts the photo at [path] in the note (FR-3.15), after the block that
  /// has, or last had, the caret, and goes on writing after it; or after the
  /// photo [previous], chosen with it. Returns its block id, null when it
  /// could not be added.
  Future<String?> insertPhoto(String path, {String? previous}) async {
    final before = previous == null ? null : _findEditorBlock(previous);
    final after = before ?? _lastFocusedOrLast();
    if (after == null) return null;
    final photo = await _insertFile(after, path, BlockType.image);
    if (photo == null || !mounted) return null;
    final next = editorBlocks.indexOf(photo) + 1;
    final here =
        next < editorBlocks.length &&
                editorBlocks[next].node.type == BlockType.paragraph &&
                editorBlocks[next].text.isEmpty
            ? editorBlocks[next]
            : before == null
            ? after
            : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editorBlocks.contains(here)) {
        here!.focusNode.requestFocus();
      }
    });
    return photo.node.id;
  }

  /// Dictation (the editor's microphone button, FR-9.7): opens the recorder,
  /// then writes the transcript at the caret of the block that has, or last
  /// had, it, and keeps the recording as an audio block nested under that
  /// block, hidden (a voice recording that shows is `/` "Voice recording").
  Future<void> recordVoiceHere() async {
    if (editorBlocks.isEmpty) return;
    final at =
        editorBlocks[focusedBlockIndex.clamp(0, editorBlocks.length - 1)];
    if (tableOf(at) case final table?) {
      // Nothing nests under a cell: a recording after the table (FR-3.24).
      await VoiceNoteSheet.recordBlock(
        context,
        (wav) => insertVoiceRecording(wav, after: table),
      );
      return;
    }
    final caret = at.selection;
    await VoiceNoteSheet.recordInto(
      context,
      (wav, paragraphs) =>
          insertDictation(wav, paragraphs, into: at, at: caret),
    );
  }

  /// The block types a dictation writes into and nests its recording under.
  static const dictationHosts = VoiceNoteService.dictationHosts;

  /// Whether [block] is a dictation: an audio block nested under a text
  /// block (FR-9.7).
  bool _isDictation(EditorBlock block, Map<String, EditorBlock> byId) {
    if (block.node.type != BlockType.audio) return false;
    final parent = byId[_parentOf(block)];
    return parent != null &&
        !isTitleBlock(parent.node) &&
        dictationHosts.contains(parent.node.type);
  }

  /// The blocks whose dictations are shown, until the note closes.
  final Set<String> _recordingsShown = {};

  void toggleRecordings(EditorBlock block) {
    setState(() {
      if (!_recordingsShown.remove(block.node.id)) {
        _recordingsShown.add(block.node.id);
      }
    });
  }

  /// Writes [paragraphs], the transcript of the WAV at [wavPath], into
  /// [into] at [at] (its end when the selection is not in it), and nests the
  /// recording under it as an audio block, hidden (FR-9.7). Into the title,
  /// or a block that holds no text, it goes into a new paragraph below.
  Future<void> insertDictation(
    String wavPath,
    List<String> paragraphs, {
    EditorBlock? into,
    TextSelection? at,
  }) async {
    final start = into ?? _lastFocusedOrLast();
    if (start == null) return;
    var host = start;
    var caretAt = at;
    final String reference;
    try {
      reference = await AttachmentStore.instance.import(wavPath);
    } catch (e) {
      debugPrint('Adding $wavPath failed: $e');
      return;
    }
    if (!mounted || !editorBlocks.contains(host)) return;
    final spoken = paragraphs.map((p) => p.trim()).where((p) => p.isNotEmpty);
    final words = spoken.join(' ');

    setState(() {
      var index = editorBlocks.indexOf(host);
      if (isTitleBlock(host.node) || !dictationHosts.contains(host.node.type)) {
        final id = IdFactory.generate();
        final node = BlockNode(
          id: id,
          parentId: _newBlockParent(index),
          type: BlockType.paragraph,
          order: host.node.order + 1,
          blockContent: BlockContentFactory.create(blockId: id, content: ''),
          children: [],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        final end = isTitleBlock(host.node) ? index + 1 : _subtreeEnd(index);
        widget.node.children!.insert(end, node);
        editorBlocks.insert(end, _makeEditorBlock(node));
        host = editorBlocks[end];
        index = end;
        caretAt = null;
      }
      final block = host;
      if (words.isNotEmpty) {
        final text = block.text;
        final sel = caretAt;
        final caret =
            sel != null && sel.isValid
                ? sel.baseOffset.clamp(0, text.length)
                : text.length;
        final end =
            sel != null && sel.isValid
                ? sel.extentOffset.clamp(0, text.length)
                : caret;
        final from = caret < end ? caret : end;
        final to = caret < end ? end : caret;
        final before = text.substring(0, from);
        final after = text.substring(to);
        final lead = before.isEmpty || before.endsWith(' ') ? '' : ' ';
        var said = words;
        // Inside a sentence, the capital the transcript starts with goes
        // (not that of a word in capitals); before a full stop, its own.
        final sentenceStart =
            before.trim().isEmpty ||
            RegExp(r'[.!?…:]\s*$').hasMatch(before.trimRight());
        if (!sentenceStart &&
            said.length > 1 &&
            said[1] == said[1].toLowerCase()) {
          said = said[0].toLowerCase() + said.substring(1);
        }
        if (RegExp(r'^\s*[.!?…]').hasMatch(after)) {
          said = said.replaceFirst(RegExp(r'[.!?…]+$'), '');
        }
        final trail =
            after.isEmpty || after.startsWith(RegExp(r'[\s.,;:!?)]'))
                ? ''
                : ' ';
        final inserted = '$lead$said$trail';
        block.controller.value = TextEditingValue(
          text: '$before$inserted$after',
          selection: TextSelection.collapsed(
            offset: before.length + inserted.length - trail.length,
          ),
        );
      }
      final id = IdFactory.generate();
      final audio = BlockNode(
        id: id,
        parentId: block.node.id,
        type: BlockType.audio,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: reference,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      // The first of its children: the place does not show.
      widget.node.children!.insert(index + 1, audio);
      editorBlocks.insert(index + 1, _makeEditorBlock(audio));
      _structureChanged();
    });
    host.focusNode.requestFocus();
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Inserts a voice recording after [after] (the block in use, else the
  /// last one), as a voice note holds it (FR-9.7): an audio block for the
  /// WAV at [wavPath], copied into the app. Its text comes later, through
  /// [addTranscript].
  Future<({String audioId, String reference})?> insertVoiceRecording(
    String wavPath, {
    EditorBlock? after,
  }) async {
    final anchor = after ?? _lastFocusedOrLast();
    if (anchor == null) return null;
    final audio = await _insertFile(anchor, wavPath, BlockType.audio);
    if (audio == null) return null;
    return (
      audioId: audio.node.id,
      reference: audio.node.blockContent.content!,
    );
  }

  /// The text block the recording [audio] was dictated in, if it was.
  EditorBlock? _dictationHost(EditorBlock audio) {
    final byId = {for (final b in editorBlocks) b.node.id: b};
    return _isDictation(audio, byId) ? byId[_parentOf(audio)] : null;
  }

  bool _hasChildren(EditorBlock block) =>
      editorBlocks.any((b) => _parentOf(b) == block.node.id);

  /// Whether the text of the recording [audio] can still be written: nothing
  /// is under it, and it was not dictated in a block that holds text.
  bool _lacksText(EditorBlock audio) =>
      !_hasChildren(audio) &&
      (_dictationHost(audio)?.text.trim().isEmpty ?? true);

  /// "Transcribe" under a recording: its text is written in the background
  /// (FR-9.7), once the speech model is there, asked first.
  Future<void> transcribe(EditorBlock audio) async {
    var download = false;
    if (!await Transcriber.current.isReady()) {
      if (!mounted || !await VoiceSettings.confirmDownload(context)) return;
      download = true;
    }
    TranscriptionQueue.instance.add(
      audio.node.id,
      reference: audio.node.blockContent.content,
      download: download,
    );
  }

  /// Puts [paragraphs], the text of the recording [blockId], under it
  /// (derived text design §1), or in the empty block it was dictated in. One
  /// undo step. Folded when the user is writing below, so that the line they
  /// are on does not move away. False when the note has no such recording.
  bool addTranscript(String blockId, List<String> paragraphs) {
    final index = editorBlocks.indexWhere(
      (b) => b.node.id == blockId && b.node.type == BlockType.audio,
    );
    if (index == -1) return false;
    final audio = editorBlocks[index];
    // The text came from elsewhere meanwhile.
    if (!_lacksText(audio)) return true;
    if (_dictationHost(audio) case final host?) {
      final text = paragraphs.join(' ');
      setState(
        () =>
            host.controller.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
      );
      return true;
    }
    final typed = _lastTyped;
    if (typed != null &&
        DateTime.now().difference(typed) < _stillWriting &&
        editorBlocks.skip(index + 1).any((b) => b.focusNode.hasFocus)) {
      _folded.add(blockId);
    }
    _insertParagraphsAfter(audio, paragraphs, under: true);
    return true;
  }

  /// Puts the text of the image, PDF or text file [media] in the note, as
  /// paragraphs after it, or under it for an image (derived text design §1):
  /// to read it, copy it or correct it. Asks first when
  /// it makes many paragraphs. One undo step.
  Future<void> insertTextOf(EditorBlock media) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final text = await MediaIndexer.textToInsert(
      media.node.id,
      media.node.type,
      media.node.blockContent.content ?? '',
    );
    final paragraphs =
        text == null ? const <String>[] : MediaIndexer.paragraphsOf(text);
    if (!mounted) return;
    if (paragraphs.isEmpty) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.mediaTextNone)));
      return;
    }
    if (paragraphs.length > manyParagraphs) {
      final go = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              content: Text(l10n.mediaInsertTextMany(paragraphs.length)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey('media-insert-text-confirm'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l10n.mediaInsertText),
                ),
              ],
            ),
      );
      if (go != true || !mounted) return;
    }
    final under = media.node.type.holdsDerivedText;
    // It came from elsewhere meanwhile.
    if (under && _hasChildren(media)) return;
    if (under) _folded.remove(media.node.id);
    _insertParagraphsAfter(media, paragraphs, under: under);
  }

  /// Reads the page of the link [bookmark] and puts its text under it
  /// (FR-9.8, derived text design §3), unfolded: the user asked for it.
  Future<void> capturePage(EditorBlock bookmark, {PageFetcher? fetcher}) async {
    final url = bookmark.node.blockContent.content?.trim() ?? '';
    if (url.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(l10n.webCaptureReading),
        duration: const Duration(minutes: 1),
      ),
    );
    final String text;
    try {
      text = PageText.markdownOf(await PageText(fetcher: fetcher).read(url));
    } catch (e) {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.webCaptureFailed(WebCaptureActions.reason(l10n, e)),
          ),
        ),
      );
      return;
    }
    messenger?.hideCurrentSnackBar();
    if (!mounted) return;
    final index = editorBlocks.indexOf(bookmark);
    if (index == -1) return;
    final nodes = PageText.nodesUnder(bookmark.node.id, text);
    if (nodes.isEmpty) {
      messenger?.showSnackBar(SnackBar(content: Text(l10n.mediaTextNone)));
      return;
    }
    final at = _subtreeEnd(index);
    setState(() {
      _folded.remove(bookmark.node.id);
      for (var k = 0; k < nodes.length; k++) {
        widget.node.children!.insert(at + k, nodes[k]);
        editorBlocks.insert(at + k, _makeEditorBlock(nodes[k]));
      }
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Beyond this many paragraphs, [insertTextOf] asks first.
  static const manyParagraphs = 100;

  /// [paragraphs] as new paragraph blocks right after [anchor], at its
  /// level, or with [under] as its last children.
  void _insertParagraphsAfter(
    EditorBlock anchor,
    List<String> paragraphs, {
    bool under = false,
  }) {
    var index = editorBlocks.indexOf(anchor);
    if (index == -1) return;
    final parent = under ? anchor.node.id : _parentOf(anchor);
    if (under) index = _subtreeEnd(index) - 1;
    final fresh = [
      for (final text in paragraphs)
        () {
          final id = IdFactory.generate();
          return BlockNode(
            id: id,
            parentId: parent,
            type: BlockType.paragraph,
            order: 0,
            blockContent: BlockContentFactory.create(
              blockId: id,
              content: text,
            ),
            children: [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
        }(),
    ];
    setState(() {
      for (var k = 0; k < fresh.length; k++) {
        widget.node.children!.insert(index + 1 + k, fresh[k]);
        editorBlocks.insert(index + 1 + k, _makeEditorBlock(fresh[k]));
      }
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  EditorBlock? _lastFocusedOrLast() {
    for (final b in editorBlocks) {
      if (b.focusNode.hasFocus) return tableOf(b) ?? b;
    }
    return editorBlocks.isEmpty ? null : editorBlocks.last;
  }

  Future<EditorBlock?> _insertFile(
    EditorBlock after,
    String path,
    BlockType type,
  ) async {
    final String reference;
    try {
      reference = await AttachmentStore.instance.import(path);
    } catch (e) {
      debugPrint('Adding $path failed: $e');
      return null;
    }
    if (!mounted) return null;

    final id = IdFactory.generate();
    final mediaBlock = _insertBlock(
      after,
      BlockNode(
        id: id,
        parentId: widget.node.id,
        type: type,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: reference,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    if (mediaBlock == null) return null;
    _pendingIndex.add((mediaBlock.node.id, type, reference));
    _filesToCheck.add(reference);
    return mediaBlock;
  }

  /// Inserts a table (FR-3.24) after [after], or in its place when it is an
  /// empty paragraph, and puts the caret in its first cell.
  EditorBlock? insertTable(EditorBlock after) {
    final nodes = TableTree.nodesFor(TableModel.empty(), parentId: '');
    final table = _insertBlock(after, nodes.first, subtree: nodes.sublist(1));
    if (table == null) return null;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => table.onEnterView?.call(fromBelow: false),
    );
    return table;
  }

  /// Inserts [node] (with the blocks of its [subtree], in document order)
  /// after [after], or in its place when it is an empty paragraph; a
  /// paragraph follows it when it ends the note, to carry on writing. For
  /// blocks without a field of their own: media, tables. [node] gets its
  /// parent and order here.
  EditorBlock? _insertBlock(
    EditorBlock after,
    BlockNode node, {
    List<BlockNode> subtree = const [],
  }) {
    // Never inside a table: after it (FR-3.24).
    after = tableOf(after) ?? after;
    final index = editorBlocks.indexOf(after);
    if (index == -1) return null;

    // An emptied text block is replaced by the media rather than left behind.
    final replace =
        index > 0 &&
        after.node.type == BlockType.paragraph &&
        after.text.trim().isEmpty;
    final at =
        replace
            ? index
            : after.node.type == BlockType.table
            ? _partsEnd(index)
            : index + 1;

    // Where the block after which it goes would put a new block (FR-3.28).
    node.parentId = replace ? _parentOf(after) : _newBlockParent(index);
    node.order = after.node.order + 1;
    final mediaBlock = _makeEditorBlock(node);

    setState(() {
      var to = at;
      if (replace) {
        // A media block holds no children: the replaced block's go up.
        _handChildrenTo(after, _parentOf(after));
        widget.node.children!.removeAt(index);
        editorBlocks.removeAt(index);
      }
      widget.node.children!.insert(to, node);
      editorBlocks.insert(to, mediaBlock);
      for (final part in subtree) {
        to++;
        widget.node.children!.insert(to, part);
        editorBlocks.insert(to, _makeEditorBlock(part));
      }
      // Keep a text block after the media to carry on writing.
      if (to == editorBlocks.length - 1) {
        final nextId = IdFactory.generate();
        final next = BlockNode(
          id: nextId,
          parentId: widget.node.id,
          type: BlockType.paragraph,
          order: node.order + 1,
          blockContent: BlockContentFactory.create(
            blockId: nextId,
            content: '',
          ),
          children: [],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        widget.node.children!.add(next);
        editorBlocks.add(_makeEditorBlock(next));
      }
      if (subtree.isNotEmpty) _structureChanged();
    });

    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    return mediaBlock;
  }

  // ---------------------------------------------------------------------------
  // Tables (FR-3.24, docs/TABLE_DESIGN.md)
  // ---------------------------------------------------------------------------
  //
  // A table's columns, rows and cells are blocks of the list, right after
  // their table, hidden from the list's rows: the table's view draws them.

  /// The table [block] is or belongs to; null for any other block.
  EditorBlock? tableOf(EditorBlock block) {
    if (block.node.type == BlockType.table) return block;
    if (!block.isTablePart) return null;
    var id = block.node.parentId;
    for (var hops = 0; hops < 2 && id != null; hops++) {
      final up = editorBlocks.where((b) => b.node.id == id).firstOrNull;
      if (up == null) return null;
      if (up.node.type == BlockType.table) return up;
      id = up.node.parentId;
    }
    return null;
  }

  /// [table] as a grid of its blocks.
  TableGrid<EditorBlock> tableGrid(EditorBlock table) =>
      TableGrid.of(table, editorBlocks, (b) => b.node);

  /// The index after the parts of the table at [index]: they follow it.
  int _partsEnd(int index) {
    var end = index + 1;
    while (end < editorBlocks.length && editorBlocks[end].isTablePart) {
      end++;
    }
    return end;
  }

  /// The index after the cells of the row at [index].
  int _cellsEnd(int index) {
    var end = index + 1;
    while (end < editorBlocks.length &&
        editorBlocks[end].node.type == BlockType.tableCell) {
      end++;
    }
    return end;
  }

  void _insertNode(int index, BlockNode node) {
    widget.node.children!.insert(index, node);
    editorBlocks.insert(index, _makeEditorBlock(node));
  }

  void _removeAt(int index) {
    widget.node.children!.removeAt(index);
    editorBlocks.removeAt(index);
  }

  /// Runs a change of [table]'s blocks as one step.
  void _tableChange(void Function() change) {
    _closeOverlays();
    setState(() {
      change();
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Adds a row at [at] (1 = first under the header), a cell per column.
  void insertTableRow(EditorBlock table, int at) => _tableChange(() {
    final grid = tableGrid(table);
    final row = TableTree.row(table.node.id);
    final index =
        at < grid.rowCount
            ? editorBlocks.indexOf(grid.rows[at.clamp(1, grid.rowCount)])
            : _partsEnd(editorBlocks.indexOf(table));
    _insertNode(index, row);
    for (var c = 0; c < grid.columnCount; c++) {
      _insertNode(
        index + 1 + c,
        TableTree.cell(row.id, grid.columns[c].node.id),
      );
    }
  });

  /// Removes the row at [row] and its cells; never the header nor the last
  /// row under it.
  void deleteTableRow(EditorBlock table, int row) {
    final grid = tableGrid(table);
    if (row < 1 || row >= grid.rowCount || grid.rowCount <= 2) return;
    _tableChange(() {
      final index = editorBlocks.indexOf(grid.rows[row]);
      final end = _cellsEnd(index);
      for (var i = end - 1; i >= index; i--) {
        _removeAt(i);
      }
    });
  }

  /// Moves the row at [from] to [to], both under the header.
  void moveTableRow(EditorBlock table, int from, int to) {
    final grid = tableGrid(table);
    if (from < 1 || to < 1 || from >= grid.rowCount || to >= grid.rowCount) {
      return;
    }
    if (from == to) return;
    _tableChange(() {
      final start = editorBlocks.indexOf(grid.rows[from]);
      final end = _cellsEnd(start);
      final target = editorBlocks.indexOf(grid.rows[to]);
      final targetEnd = _cellsEnd(target);
      // Where the row goes in the list without it.
      final dest = to > from ? targetEnd - (end - start) : target;
      _moveRange(start, end, dest);
    });
  }

  /// Adds a column at [at], a cell in each row.
  void insertTableColumn(EditorBlock table, int at) => _tableChange(() {
    final grid = tableGrid(table);
    final column = TableTree.column(table.node.id);
    final index =
        at < grid.columnCount
            ? editorBlocks.indexOf(grid.columns[at.clamp(0, grid.columnCount)])
            : grid.columns.isEmpty
            ? editorBlocks.indexOf(table) + 1
            : editorBlocks.indexOf(grid.columns.last) + 1;
    _insertNode(index, column);
    for (final row in grid.rows) {
      final rowIndex = editorBlocks.indexOf(row);
      _insertNode(_cellsEnd(rowIndex), TableTree.cell(row.node.id, column.id));
    }
  });

  /// Removes the column at [column] and its cells; never the last column.
  void deleteTableColumn(EditorBlock table, int column) {
    final grid = tableGrid(table);
    if (column < 0 || column >= grid.columnCount || grid.columnCount <= 1) {
      return;
    }
    _tableChange(() {
      final gone = {
        grid.columns[column],
        for (var r = 0; r < grid.rowCount; r++)
          if (grid.cell(r, column) case final cell?) cell,
      };
      for (var i = editorBlocks.length - 1; i >= 0; i--) {
        if (gone.contains(editorBlocks[i])) _removeAt(i);
      }
    });
  }

  /// Moves the column at [from] to [to].
  void moveTableColumn(EditorBlock table, int from, int to) {
    final grid = tableGrid(table);
    if (from < 0 ||
        to < 0 ||
        from >= grid.columnCount ||
        to >= grid.columnCount ||
        from == to) {
      return;
    }
    _tableChange(() {
      final start = editorBlocks.indexOf(grid.columns[from]);
      final target = editorBlocks.indexOf(grid.columns[to]);
      _moveRange(start, start + 1, to > from ? target : target);
    });
  }

  /// Sets how the column at [column] is aligned.
  void setTableAlign(EditorBlock table, int column, TableAlign align) {
    final grid = tableGrid(table);
    if (column < 0 || column >= grid.columnCount) return;
    final block = grid.columns[column];
    final settings = ColumnSettings.decode(block.text).withAlign(align);
    _tableChange(() {
      block.controller.value = TextEditingValue(
        text: settings.encode(),
        selection: const TextSelection.collapsed(offset: -1),
      );
    });
  }

  /// Removes [table] and all its blocks.
  void removeTable(EditorBlock table) {
    final index = editorBlocks.indexOf(table);
    if (index < 0) return;
    _tableChange(() {
      final end = _partsEnd(index);
      for (var i = end - 1; i >= index; i--) {
        _removeAt(i);
      }
    });
  }

  /// Makes the cells missing from tables' rows, with the ids they would
  /// have on any device (`docs/TABLE_DESIGN.md` §4.3): a row added on one
  /// device and a column on another leave one. True when it made any.
  bool _ensureTableCells() {
    var made = false;
    for (final table in [
      for (final b in editorBlocks)
        if (b.node.type == BlockType.table) b,
    ]) {
      final grid = tableGrid(table);
      for (var r = 0; r < grid.rowCount; r++) {
        for (var c = 0; c < grid.columnCount; c++) {
          if (grid.cell(r, c) != null) continue;
          final row = grid.rows[r];
          _insertNode(
            _cellsEnd(editorBlocks.indexOf(row)),
            TableTree.cell(row.node.id, grid.columns[c].node.id),
          );
          made = true;
        }
      }
    }
    return made;
  }

  /// Extracts the text of the media inserted since the last save. Call it once
  /// the note is saved: the blocks must exist in the database first.
  /// Media taken out, then brought back by an undo, waits for a save that
  /// holds it.
  void indexPendingMedia() {
    final present = {for (final b in editorBlocks) b.node.id};
    final pending = [
      for (final p in _pendingIndex)
        if (present.contains(p.$1)) p,
    ];
    _pendingIndex.removeWhere(pending.contains);
    for (final (id, type, reference) in pending) {
      unawaited(MediaIndexer.index(id, type, reference));
    }
  }

  /// Removes a block that has no text field to delete it from (image, PDF).
  Future<void> _removeBlock(EditorBlock block) async {
    if (editorBlocks.length <= 1 || block.isTablePart) return;
    if (block.node.type == BlockType.table) return removeTable(block);
    if (!await _confirmDeleteReferenced(block)) return;
    final index = editorBlocks.indexOf(block);
    if (!mounted || index == -1) return;

    final reference = block.node.blockContent.content;
    setState(() {
      // A recording's transcript, a link's page, an image's text stay, where
      // they were.
      _handChildrenTo(block, _parentOf(block));
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      _structureChanged();
    });
    // A file added and removed before any save has no block in the database:
    // it goes when the editor closes, unless an undo brings the block back.
    if (block.node.type.isSecret) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).secretRemoved)),
      );
    } else if (reference != null) {
      _filesToCheck.add(reference);
    }
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  // ---------------------------------------------------------------------------
  // Block references (FR-5.13)
  // ---------------------------------------------------------------------------

  /// Reloads how many blocks reference each block of this note.
  Future<void> refreshReferenceCounts() async {
    final counts = await BlockReferenceDatabase.instance.countsFor([
      for (final b in editorBlocks) b.node.id,
    ]);
    if (!mounted) return;
    setState(() {
      _refCounts = counts;
      for (final b in editorBlocks) {
        b.referenceCount = counts[b.node.id] ?? 0;
      }
    });
  }

  /// Lists the blocks that reference [block]; tapping one opens its note.
  Future<void> _showReferences(EditorBlock block) async {
    final references = await BlockReferenceDatabase.instance.referencesTo(
      block.node.id,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder:
          (sheet) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(
                    AppLocalizations.of(
                      context,
                    ).referencedInBlocks(references.length),
                  ),
                ),
                for (final ref in references)
                  ListTile(
                    dense: true,
                    title: Text(
                      ref.sourceNoteTitle.isEmpty
                          ? AppLocalizations.of(context).untitled
                          : ref.sourceNoteTitle,
                    ),
                    subtitle: Text(
                      ref.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.pop(sheet);
                      if (ref.sourceNoteId != widget.node.id) {
                        widget.onNavigateToNote?.call(
                          ref.sourceNoteId,
                          blockId: ref.sourceBlockId,
                        );
                      } else {
                        scrollToBlock(ref.sourceBlockId);
                      }
                    },
                  ),
              ],
            ),
          ),
    );
  }

  /// FR-5.14: deleting a referenced block asks first and says how many
  /// references will break. Returns false when the user keeps the block.
  Future<bool> _confirmDeleteReferenced(EditorBlock block) async {
    final count = await BlockReferenceDatabase.instance.countTo(block.node.id);
    if (count == 0 || !mounted) return true;
    return _askDeleteReferenced(count);
  }

  Future<bool> _askDeleteReferenced(int count) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(
              AppLocalizations.of(context).deleteReferencedBlockTitle,
            ),
            content: Text(
              AppLocalizations.of(context).deleteReferencedBlockBody(count),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).delete),
              ),
            ],
          ),
    );
    return ok == true;
  }

  // ---------------------------------------------------------------------------
  // `((` overlay (FR-5.10)
  // ---------------------------------------------------------------------------

  void _onRefSearchStarted(EditorBlock block, String partial, int openOffset) {
    _activeRefBlock = block;
    _activeRefOffset = openOffset;
    _refQuery = partial;

    if (_refOverlayEntry == null) {
      _refOverlayEntry = OverlayEntry(builder: (_) => _buildRefOverlay());
      Overlay.of(context).insert(_refOverlayEntry!);
    } else {
      _refOverlayEntry!.markNeedsBuild();
    }
  }

  void _onRefSearchEnded(EditorBlock block) {
    if (_activeRefBlock == block) _closeRefOverlay();
  }

  void _closeRefOverlay() {
    _refOverlayEntry?.remove();
    _refOverlayEntry = null;
    _activeRefBlock = null;
    _activeRefOffset = -1;
  }

  Widget _buildRefOverlay() {
    final block = _activeRefBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: BlockSearchOverlay(
            query: _refQuery,
            excludeBlockId: block.node.id,
            onSelect: (blockId) {
              block.insertBlockRef(blockId, _activeRefOffset);
              _closeRefOverlay();
            },
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Overlay management
  // ---------------------------------------------------------------------------

  void _onLinkSearchStarted(
    EditorBlock block,
    String partialQuery,
    int bracketOffset,
  ) {
    _activeLinkBlock = block;
    _activeLinkBracketOffset = bracketOffset;
    _linkSearchQuery = partialQuery;

    if (_overlayEntry == null) {
      _overlayEntry = OverlayEntry(builder: (_) => _buildOverlayContent());
      Overlay.of(context).insert(_overlayEntry!);
    } else {
      _overlayEntry!.markNeedsBuild();
    }
  }

  void _onLinkSearchEnded(EditorBlock block) {
    if (_activeLinkBlock == block) _closeLinkOverlay();
  }

  void _closeLinkOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _activeLinkBlock = null;
    _activeLinkBracketOffset = -1;
  }

  Widget _buildOverlayContent() {
    final block = _activeLinkBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: LinkSearchOverlay(
            query: _linkSearchQuery,
            excludeNoteId: widget.node.id,
            onSelect: (noteTitle) {
              block.insertLink(noteTitle, _activeLinkBracketOffset);
              _closeLinkOverlay();
            },
            onDismiss: _closeLinkOverlay,
          ),
        ),
      ),
    );
  }

  void _onTagSearchStarted(EditorBlock block, String partial, int hashOffset) {
    _activeTagBlock = block;
    _activeTagOffset = hashOffset;
    _tagQuery = partial;

    if (_tagOverlayEntry == null) {
      _tagOverlayEntry = OverlayEntry(builder: (_) => _buildTagOverlay());
      Overlay.of(context).insert(_tagOverlayEntry!);
    } else {
      _tagOverlayEntry!.markNeedsBuild();
    }
  }

  void _onTagSearchEnded(EditorBlock block) {
    if (_activeTagBlock == block) _closeTagOverlay();
  }

  /// Closes every autocomplete overlay. Called whenever the focus is about to
  /// move to another block (Enter, arrows, merge, delete): the overlay belongs
  /// to the block that was being typed in.
  void _closeOverlays() {
    _closeLinkOverlay();
    _closeTagOverlay();
    _closeRefOverlay();
    _closeSlashOverlay();
  }

  /// Closes the autocomplete overlays opened from [block], once it has lost
  /// the focus. The overlays sit inside a [TextFieldTapRegion], so clicking
  /// one of their entries does not take the focus away first.
  void _closeOverlaysOf(EditorBlock block) {
    if (_activeLinkBlock == block) _closeLinkOverlay();
    if (_activeTagBlock == block) _closeTagOverlay();
    if (_activeRefBlock == block) _closeRefOverlay();
    if (_slashBlock == block) _closeSlashOverlay();
  }

  void _closeTagOverlay() {
    _tagOverlayEntry?.remove();
    _tagOverlayEntry = null;
    _activeTagBlock = null;
    _activeTagOffset = -1;
  }

  Widget _buildTagOverlay() {
    final block = _activeTagBlock;
    if (block == null) return const SizedBox.shrink();

    return TextFieldTapRegion(
      child: CompositedTransformFollower(
        link: block.layerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        child: Align(
          alignment: Alignment.topLeft,
          child: TagSearchOverlay(
            query: _tagQuery,
            onSelect: (tag) {
              block.insertTag(tag, _activeTagOffset);
              _closeTagOverlay();
            },
          ),
        ),
      ),
    );
  }

  /// [link] is the inside of the `[[...]]` tapped: a title, or a title and a
  /// heading (FR-5.15). A link to a heading of this very note scrolls to it.
  Future<void> _onLinkTapped(String link, {bool? beside}) async {
    // Read now: the key may be released before the note is found.
    final keyboard = HardwareKeyboard.instance;
    final openBeside =
        beside ?? (keyboard.isControlPressed || keyboard.isMetaPressed);
    final (:title, :heading) = BlockParser.splitLink(link);
    final ownTitle = editorBlocks.isEmpty ? '' : editorBlocks.first.text;
    if (heading != null &&
        NoteTitles.normalize(title) == NoteTitles.normalize(ownTitle)) {
      final target = NoteOutline.find(headings, heading);
      if (target != null) await scrollToBlock(target.blockId);
      return;
    }
    final noteId = await LinkDatabase.instance.getNoteIdByTitle(title);
    if (noteId != null) {
      widget.onNavigateToNote?.call(
        noteId,
        heading: heading,
        beside: openBeside,
      );
      return;
    }
    await _offerToCreateNote(title);
  }

  /// FR-5.7: activating an unresolved link offers to create the note, in the
  /// folder of the current note (the Inbox at the root), and opens it.
  Future<void> _offerToCreateNote(String title) async {
    final ownTitle = editorBlocks.isEmpty ? '' : editorBlocks.first.text;
    if (NoteTitles.normalize(title) == NoteTitles.normalize(ownTitle)) return;
    if (!mounted) return;

    final create = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(AppLocalizations.of(context).noteNotFound),
            content: Text(AppLocalizations.of(context).noteNotFoundBody(title)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).create),
              ),
            ],
          ),
    );
    if (create != true || !mounted) return;

    final id = await CaptureService().createNote(
      title,
      parentId: widget.node.parentId,
    );
    await refreshLinkStatus();
    widget.onNavigateToNote?.call(id);
  }

  // ---------------------------------------------------------------------------
  // Editor operations
  // ---------------------------------------------------------------------------

  void _onBecameBookmark(EditorBlock editorBlock) {
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1) return;
    // Only append if this is the last block or the next block is not already an empty paragraph
    final isLast = index == editorBlocks.length - 1;
    final nextIsEmptyParagraph =
        !isLast &&
        editorBlocks[index + 1].node.type == BlockType.paragraph &&
        (editorBlocks[index + 1].node.blockContent.content ?? '').isEmpty;
    if (!isLast && nextIsEmptyParagraph) return;

    _addBlockAfter(editorBlock, '');
  }

  void _onStyleChanged() {
    _observeSoon();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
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

  /// Rewrites `[[oldTitle]]` to `[[newTitle]]` in the blocks held in memory
  /// (FR-5.5), keeping the cursor where it was.
  /// The kept states are rewritten too: an undo must not bring back a link
  /// to a title that no longer exists.
  void renameLinkInBlocks(String oldTitle, String newTitle) {
    _changeQuietly(() {
      for (final block in editorBlocks) {
        final value = block.value;
        final text = BlockParser.renameLink(value.text, oldTitle, newTitle);
        if (text == value.text) continue;
        final offset = value.selection.baseOffset.clamp(0, text.length);
        block.controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: offset),
        );
      }
    });
    _history.rewrite(
      (text) => BlockParser.renameLink(text, oldTitle, newTitle),
    );
    refreshLinkStatus();
  }

  /// A block of this note was rewritten in the database (linked mention,
  /// edit of a transcluded block): mirror it so a later save keeps it.
  void _onBlockTextChanged(BlockTextChanged event) {
    for (final block in editorBlocks) {
      if (block.node.id != event.blockId) continue;
      if (block.text == event.text) return;
      final offset = block.selection.baseOffset.clamp(0, event.text.length);
      _changeQuietly(() {
        block.controller.value = TextEditingValue(
          text: event.text,
          selection: TextSelection.collapsed(offset: offset),
        );
      });
      return;
    }
  }

  // ---------------------------------------------------------------------------
  // Find and replace (FR-3.23)
  // ---------------------------------------------------------------------------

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

  void _setText(EditorBlock block, String text) {
    final offset = block.selection.baseOffset.clamp(0, text.length);
    block.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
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

  /// Replaces the text of the first block (the note title).
  void setFirstBlockText(String text) {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].controller.text = text;
  }

  /// Markdown pasted into [block] becomes blocks (FR-11.3).
  ///
  /// [before] and [after] are the text on each side of what the paste
  /// replaced. In the title, the first pasted line goes into the title. In
  /// another block, the text before stays where it is and the blocks follow it;
  /// when nothing but blanks came before, the blocks take the block's place.
  /// Text that came after the cursor goes into a last paragraph.
  void _pasteMarkdown(
    EditorBlock block,
    String before,
    String pasted,
    String after,
  ) {
    if (!mounted) return;
    final index = editorBlocks.indexOf(block);
    if (index == -1) return;
    final parsed = MarkdownParser.parse(pasted);
    // Copied over several blocks of a note: the blocks themselves (FR-3.34).
    final copy = RangeCopy.matching(pasted);
    final items = copy?.items ?? parsed.pasteBlocks;
    if (items.isEmpty) return;
    _closeOverlays();

    var inserted = <ParsedBlock>[...items];
    // Indented list items nest under the item above them (FR-3.28).
    var parents = copy?.parents ?? parsed.pasteParents;
    bool isLine(ParsedBlock b) =>
        !b.type.isVerbatim && !b.type.isCard && b.type != BlockType.table;
    // The two ends of the copy join the text they are pasted in.
    final joinFirst =
        copy != null &&
        copy.joinFirst &&
        index > 0 &&
        before.trim().isNotEmpty &&
        isLine(items.first);
    final joinLast = copy != null && copy.joinLast && isLine(items.last);
    final tail = joinLast || after.trim().isEmpty ? null : after;
    var at = index + 1;

    final children = widget.node.children!;
    BlockNode nodeFor(ParsedBlock item) {
      final id = IdFactory.generate();
      return BlockNode(
        id: id,
        parentId: widget.node.id,
        type: item.type,
        order: 0,
        blockContent: BlockContentFactory.create(
          blockId: id,
          content: item.text,
        ),
        children: [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }

    String oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

    EditorBlock? caretBlock;
    int? caretOffset;

    setState(() {
      if (index == 0 || joinFirst) {
        // The title is one line: the first pasted line goes in it, unless the
        // text opens with code, which cannot.
        final first = inserted.first;
        if (isLine(first)) {
          final title =
              joinFirst
                  ? '$before${first.text}'
                  : oneLine('$before${first.text}');
          block.controller.value = TextEditingValue(
            text: title,
            selection: TextSelection.collapsed(offset: title.length),
          );
          inserted = inserted.sublist(1);
          parents = [
            for (final p in parents.skip(1)) p == null || p == 0 ? null : p - 1,
          ];
        } else {
          block.controller.value = TextEditingValue(
            text: before,
            selection: TextSelection.collapsed(offset: before.length),
          );
        }
      } else if (before.trim().isEmpty) {
        // Its children take its place, after what is pasted.
        _handChildrenTo(block, _parentOf(block));
        children.removeAt(index);
        editorBlocks.removeAt(index);
        at = index;
      } else {
        block.controller.value = TextEditingValue(
          text: before,
          selection: TextSelection.collapsed(offset: before.length),
        );
      }

      if (joinLast) {
        // The caret stays at the end of what was pasted.
        if (inserted.isEmpty) {
          caretOffset = block.text.length;
          block.controller.value = TextEditingValue(
            text: block.text + after,
            selection: TextSelection.collapsed(offset: caretOffset!),
          );
        } else {
          final last = inserted.last;
          caretOffset = last.text.length;
          inserted.last = ParsedBlock(last.type, last.text + after);
        }
      }

      // Where the pasted blocks go: after the title, at the top level; in
      // place of an emptied block, where it was; after a block, as it would
      // put a new block (its first child when its children follow it).
      final base =
          index == 0
              ? widget.node.id
              : at == index
              ? _parentOf(block)
              : _newBlockParent(index);
      final fresh = [
        for (final item in inserted) nodeFor(item),
        if (tail != null) nodeFor(ParsedBlock(BlockType.paragraph, tail)),
      ];
      for (var k = 0; k < fresh.length; k++) {
        final p = k < parents.length ? parents[k] : null;
        fresh[k].parentId = p == null || p >= k ? base : fresh[p].id;
      }
      // A table pasted is a block per column, row and cell (FR-3.24).
      final placed = [
        for (final node in fresh)
          if (node.type == BlockType.table)
            ...TableTree.nodesFor(
              TableModel.parse(node.blockContent.content ?? ''),
              parentId: node.parentId!,
              tableId: node.id,
            )
          else
            node,
      ];
      for (var k = 0; k < placed.length; k++) {
        children.insert(at + k, placed[k]);
        editorBlocks.insert(at + k, _makeEditorBlock(placed[k]));
        final type = placed[k].type;
        if (type.isAttachment) {
          final reference = placed[k].blockContent.content ?? '';
          _pendingIndex.add((placed[k].id, type, reference));
          _filesToCheck.add(reference);
        }
      }

      // A note must not end on a bookmark or a table: keep a line to carry
      // on writing.
      if (editorBlocks.isNotEmpty &&
          (editorBlocks.last.node.type == BlockType.webbookmark ||
              editorBlocks.last.node.type == BlockType.table ||
              editorBlocks.last.isTablePart)) {
        final next = nodeFor(ParsedBlock(BlockType.paragraph, ''));
        children.add(next);
        editorBlocks.add(_makeEditorBlock(next));
      }
      _structureChanged();

      if (tail != null) {
        caretBlock = editorBlocks[at + placed.length - 1];
        caretOffset = 0;
      } else if (fresh.isNotEmpty) {
        caretBlock = editorBlocks.lastWhere(
          (b) => fresh.any((n) => n.id == b.node.id),
        );
      } else {
        caretBlock = block;
      }
      focusedBlockIndex = editorBlocks
          .indexOf(caretBlock!)
          .clamp(0, editorBlocks.length - 1);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = caretBlock;
      if (!mounted || target == null) return;
      // A table takes the caret in its last row (FR-3.24).
      if (target.onEnterView case final enter?) {
        enter(fromBelow: true);
        _closeOverlays();
        return;
      }
      target.focusNode.requestFocus();
      target.selection = TextSelection.collapsed(
        offset: caretOffset ?? target.text.length,
      );
      // A caret that lands right after a pasted `#tag` or `[[` must not open
      // the suggestions: nothing was typed.
      _closeOverlays();
    });

    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(children));
  }

  void _addBlockAfter(EditorBlock editorBlock, String textAfterCursor) {
    // A cell's Enter is its table's (FR-3.24).
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1) return;

    // Enter on an empty nested block outdents it, as an empty list item
    // ends the list (FR-3.28). A list of to-dos is not a level (FR-3.32).
    if (editorBlock.text.isEmpty &&
        textAfterCursor.isEmpty &&
        editorBlock.drawDepth > 0) {
      outdent(editorBlock);
      return;
    }

    final isListType =
        editorBlock.node.type == BlockType.listItem ||
        editorBlock.node.type == BlockType.numberedItem ||
        editorBlock.isTodo;
    if (isListType && editorBlock.text.isEmpty) {
      // Enter on an empty item ends the list.
      editorBlock.setType(BlockType.paragraph);
      setState(() {});

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editorBlock.focusNode.requestFocus();
      });
      return;
    }

    // A list carries on with the next item; anything else, including a quote
    // or a code block, goes back to a paragraph.
    // (a new to-do item after a checked one starts unchecked).
    final newType =
        editorBlock.node.type == BlockType.todoDone
            ? BlockType.todoItem
            : isListType
            ? editorBlock.node.type
            : BlockType.paragraph;

    final newId = IdFactory.generate();
    final newNode = BlockNode(
      id: newId,
      // A sibling right after it, or its first child when it has children
      // shown under it (FR-3.28).
      parentId: _newBlockParent(index),
      type: newType,
      order: editorBlock.node.order + 1,
      blockContent: BlockContentFactory.create(
        blockId: newId,
        content: textAfterCursor,
      ),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final newEditorBlock = _makeEditorBlock(newNode);
    // After a folded block, the new one comes after what it hides.
    final at = editorBlock.folded ? _foldEnd(index) : index + 1;

    setState(() {
      widget.node.children!.insert(at, newNode);
      editorBlocks.insert(at, newEditorBlock);
      focusedBlockIndex = at;
    });
    _observeSoon();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(newEditorBlock.focusNode);
        newEditorBlock.selection = TextSelection.collapsed(offset: 0);
      }
    });
  }

  bool _isPrecededByProtectedBlock(int index) {
    if (index <= 0) return false;
    final target = _mergeTarget(index);
    if (target < 0) return true;
    final prev = editorBlocks[target];
    final prevType = prev.node.type;
    return prevType == BlockType.webbookmark ||
        prevType == BlockType.image ||
        prevType.isSecret ||
        prevType == BlockType.table ||
        prevType.isTablePart ||
        prev.referenceId != null;
  }

  /// The block [index] merges into: the one above it, or above its list
  /// when it is the first item of a list of to-dos (FR-3.32).
  int _mergeTarget(int index) =>
      index > 0 && _isTodoList(editorBlocks[index - 1]) ? index - 2 : index - 1;

  /// Blocks that hold no text field: the cursor cannot go into them.
  bool _isProtectedBlock(EditorBlock block) =>
      block.node.type.isCard || _isTodoList(block) || block.referenceId != null;

  void _focusClosestNonProtectedAbove(int index) {
    for (int i = index - 1; i >= 0; i--) {
      if (!_isProtectedBlock(editorBlocks[i]) &&
          !_hidden.contains(editorBlocks[i].node.id)) {
        final target = editorBlocks[i];
        setState(() => focusedBlockIndex = i);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            // A table takes the caret into its cells (FR-3.24).
            if (target.onEnterView case final enter?) {
              enter(fromBelow: true);
              return;
            }
            FocusScope.of(context).requestFocus(target.focusNode);
            target.selection = TextSelection.collapsed(
              offset: target.text.length,
            );
          }
        });
        return;
      }
    }
  }

  void _focusClosestNonProtectedBelow(int index) {
    for (int i = index + 1; i < editorBlocks.length; i++) {
      if (!_isProtectedBlock(editorBlocks[i]) &&
          !_hidden.contains(editorBlocks[i].node.id)) {
        final target = editorBlocks[i];
        setState(() {
          focusedBlockIndex = i;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            // A table takes the caret into its cells (FR-3.24).
            if (target.onEnterView case final enter?) {
              enter(fromBelow: false);
              return;
            }
            FocusScope.of(context).requestFocus(target.focusNode);
            target.selection = TextSelection.collapsed(
              offset: target.text.length,
            );
          }
        });
        return;
      }
    }
  }

  Future<void> _mergeWithPreviousBlock(EditorBlock editorBlock) async {
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    var index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;
    if (_isPrecededByProtectedBlock(index)) {
      _focusClosestNonProtectedAbove(index);
      return;
    }

    // The merged block disappears: warn if others reference it (FR-5.14).
    if (!await _confirmDeleteReferenced(editorBlock)) return;
    index = editorBlocks.indexOf(editorBlock);
    if (!mounted || index < 1) return;
    // The block it merges into is shown first (FR-3.29).
    final target = _mergeTarget(index);
    if (target < 0) return;
    _unfoldToShow(editorBlocks[target]);

    setState(() {
      final into = editorBlocks[target];
      into.merge(editorBlock);
      // Its children follow its text (FR-3.28); the title holds none.
      _handChildrenTo(
        editorBlock,
        isTitleBlock(into.node) ? widget.node.id : into.node.id,
      );
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      focusedBlockIndex = target.clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  Future<void> _deleteBlock(EditorBlock editorBlock) async {
    if (editorBlock.isTablePart) return;
    _closeOverlays();
    var index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) {
      return;
    }

    // if the block is not yet a paragraph, turn
    // it into one before deleting it
    if (editorBlock.node.type != BlockType.paragraph) {
      setState(() => editorBlock.setType(BlockType.paragraph));
      return;
    }

    // Do not delete the last block when a protected one precedes it.
    if (index == editorBlocks.length - 1 &&
        _isPrecededByProtectedBlock(index)) {
      _focusClosestNonProtectedAbove(index);
      return;
    }

    // FR-5.14: warn before breaking references to this block.
    if (!await _confirmDeleteReferenced(editorBlock)) return;
    index = editorBlocks.indexOf(editorBlock);
    if (!mounted || index == -1) return;

    setState(() {
      // Its children take its place: deleting a block never deletes what
      // is under it (FR-3.28).
      _handChildrenTo(editorBlock, _parentOf(editorBlock));
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();
    _focusClosestNonProtectedAbove(index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  void _onArrowChanged(
    EditorBlock editorBlock,
    int direction,
    int cursorPosition,
  ) {
    _closeOverlays();
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;

    if (direction == -1) {
      _focusClosestNonProtectedAbove(index);
    } else {
      _focusClosestNonProtectedBelow(index);
    }

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  // ---------------------------------------------------------------------------
  // Rendering helpers
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Nesting (FR-3.28, nesting design §4)
  // ---------------------------------------------------------------------------
  //
  // The blocks stay one flat list in document order: a block's children
  // come right after it, deeper. A block's `parentId` is the note at the top
  // level and the block above it when nested; its depth follows from that.

  /// The parent a block is saved with: the note, or a block of this list.
  String _parentOf(EditorBlock block) {
    final parent = block.node.parentId;
    return parent == null || parent == block.node.id ? widget.node.id : parent;
  }

  /// Sets every block's depth from its parent; a parent that is not before
  /// it in the list (gone, or not loaded) makes it a top-level block.
  void _computeDepths() {
    final depths = <String, int>{};
    final byId = <String, EditorBlock>{};
    for (final b in editorBlocks) {
      final parent = _parentOf(b);
      final above = depths[parent];
      if (above == null) {
        b.node.parentId = widget.node.id;
        b.depth = 0;
        b.drawDepth = 0;
        b.listId = null;
      } else {
        b.depth = above + 1;
        // The items of a list of to-dos are drawn where the list is
        // (FR-3.32).
        final up = byId[parent]!;
        b.drawDepth = _isTodoList(up) ? up.drawDepth : up.drawDepth + 1;
        b.listId = _isTodoList(up) ? up.node.id : null;
      }
      if (_isTodoList(b)) b.listId = b.node.id;
      depths[b.node.id] = b.depth;
      byId[b.node.id] = b;
    }
  }

  /// The index after the last block nested under the block at [index].
  int _subtreeEnd(int index) {
    final depth = editorBlocks[index].depth;
    var end = index + 1;
    while (end < editorBlocks.length && editorBlocks[end].depth > depth) {
      end++;
    }
    return end;
  }

  /// The block before [index] with the same parent, or -1.
  int _previousSibling(int index) {
    final depth = editorBlocks[index].depth;
    for (var i = index - 1; i >= 0; i--) {
      final d = editorBlocks[i].depth;
      if (d < depth) return -1;
      if (d == depth) return i;
    }
    return -1;
  }

  /// The index of the block [index] is nested under, or -1 at top level.
  int _parentIndex(int index) {
    final depth = editorBlocks[index].depth;
    if (depth == 0) return -1;
    for (var i = index - 1; i >= 0; i--) {
      if (editorBlocks[i].depth < depth) return i;
    }
    return -1;
  }

  /// The parent of a block added right after the one at [index]: that block
  /// when its children follow it (the new one is its first child), else its
  /// own parent. Never the title, nor a media block other than a recording, a
  /// link or an image (nesting design I3, I4; derived text design §1).
  String _newBlockParent(int index) {
    final block = editorBlocks[index];
    final hasChildren =
        !block.folded &&
        index + 1 < editorBlocks.length &&
        editorBlocks[index + 1].depth > block.depth;
    return hasChildren && _canHoldChildren(block)
        ? block.node.id
        : _parentOf(block);
  }

  /// The title and media blocks hold no children (nesting design I3, I4),
  /// but a recording, a link or an image holds the text that comes from it
  /// (derived text design §1).
  bool _canHoldChildren(EditorBlock block) =>
      !isTitleBlock(block.node) &&
      (block.node.type.holdsDerivedText || !block.node.type.isCard) &&
      block.node.type != BlockType.table &&
      !block.isTablePart;

  /// Gives the direct children of [block] to [parentId], in place.
  void _handChildrenTo(EditorBlock block, String parentId) {
    for (final b in editorBlocks) {
      if (b.node.parentId == block.node.id) b.node.parentId = parentId;
    }
  }

  /// Moves the blocks `[start, end)` so that they begin at [to], an index of
  /// the list without them.
  void _moveRange(int start, int end, int to) {
    final moved = editorBlocks.sublist(start, end);
    editorBlocks.removeRange(start, end);
    editorBlocks.insertAll(to, moved);
  }

  /// After a change of structure: the note's children follow the list, the
  /// orders of each group of siblings follow it too (only the blocks that
  /// need one get a new order, sync design §5.7), depths are worked out.
  void _structureChanged() {
    final children =
        widget.node.children!
          ..clear()
          ..addAll([for (final b in editorBlocks) b.node]);
    final siblings = <String, List<BlockNode>>{};
    for (final node in children) {
      (siblings[node.parentId ?? widget.node.id] ??= []).add(node);
    }
    siblings.values.forEach(BlockOrders.normalize);
    _computeDepths();
  }

  /// Runs a change of structure as one step: redraws, keeps the caret in
  /// [block], tells the page.
  void _restructure(EditorBlock block, void Function() change) {
    _closeOverlays();
    final selection = block.selection;
    final hadFocus = block.focusNode.hasFocus;
    setState(() {
      change();
      _structureChanged();
      focusedBlockIndex = editorBlocks
          .indexOf(block)
          .clamp(0, editorBlocks.length - 1);
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
    if (hadFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        block.focusNode.requestFocus();
        if (selection.isValid) block.selection = selection;
      });
    }
  }

  /// Whether Tab would nest [block] (its previous sibling can hold it).
  bool canIndent(EditorBlock block) {
    final index = editorBlocks.indexOf(block);
    if (index < 1 || isTitleBlock(block.node) || block.isTablePart) {
      return false;
    }
    final sibling = _previousSibling(index);
    return sibling >= 0 && _canHoldChildren(editorBlocks[sibling]);
  }

  /// A list of to-dos is not a level of its own (FR-3.32).
  bool canOutdent(EditorBlock block) =>
      block.drawDepth > 0 && !block.isTablePart;

  /// Tab: [block] becomes the last child of its previous sibling, with its
  /// own children (FR-3.28).
  void indent(EditorBlock block) {
    if (!canIndent(block)) return;
    _restructure(block, () {
      final index = editorBlocks.indexOf(block);
      block.node.parentId = editorBlocks[_previousSibling(index)].node.id;
    });
  }

  /// Shift+Tab: [block] becomes the next sibling of its parent; its younger
  /// siblings stay with the old parent (nesting design §4.2).
  void outdent(EditorBlock block) {
    if (!canOutdent(block)) return;
    _restructure(block, () {
      final index = editorBlocks.indexOf(block);
      var parentIndex = _parentIndex(index);
      // Out of a list nested in a to-do: next to that to-do (FR-3.32).
      if (parentIndex >= 0 && _isTodoList(editorBlocks[parentIndex])) {
        parentIndex = _parentIndex(parentIndex);
      }
      if (parentIndex < 0) return;
      final parent = editorBlocks[parentIndex];
      final end = _subtreeEnd(index);
      final parentEnd = _subtreeEnd(parentIndex);
      block.node.parentId = _parentOf(parent);
      _moveRange(index, end, parentEnd - (end - index));
    });
  }

  /// At the first or last place of a list of to-dos, [block] moves past
  /// the block above or below the list, at the list's level: the list is
  /// not a level of its own (FR-3.32). False when it is not in a list.
  bool _moveOutOfList(EditorBlock block, int delta) {
    final index = editorBlocks.indexOf(block);
    final listIndex = _parentIndex(index);
    if (listIndex < 0 || !_isTodoList(editorBlocks[listIndex])) return false;
    final list = editorBlocks[listIndex];
    final end = _subtreeEnd(index);
    final size = end - index;
    if (delta < 0) {
      final before = _previousSibling(listIndex);
      if (before >= 0 && !isTitleBlock(editorBlocks[before].node)) {
        _restructure(block, () {
          block.node.parentId = _parentOf(list);
          _moveRange(index, end, before);
        });
      } else if (list.depth > 0) {
        final outer = _parentIndex(listIndex);
        _restructure(block, () {
          block.node.parentId = _parentOf(editorBlocks[outer]);
          _moveRange(index, end, outer);
        });
      }
    } else {
      final listEnd = _subtreeEnd(listIndex);
      if (listEnd < editorBlocks.length &&
          editorBlocks[listEnd].depth == list.depth) {
        final nextEnd = _subtreeEnd(listEnd);
        _restructure(block, () {
          block.node.parentId = _parentOf(list);
          _moveRange(index, end, nextEnd - size);
        });
      } else if (list.depth > 0) {
        final outer = _parentIndex(listIndex);
        final outerEnd = _subtreeEnd(outer);
        _restructure(block, () {
          block.node.parentId = _parentOf(editorBlocks[outer]);
          _moveRange(index, end, outerEnd - size);
        });
      }
    }
    return true;
  }

  /// Moves [block] with everything under it one place up ([delta] -1) or
  /// down (1) among its siblings; past the first or last one, it moves out
  /// to its parent's level (FR-3.19, FR-3.28). The title stays first.
  void moveBlock(EditorBlock block, int delta) {
    final index = editorBlocks.indexOf(block);
    if (index < 0 || isTitleBlock(block.node)) return;
    final end = _subtreeEnd(index);
    final size = end - index;
    if (delta < 0) {
      final sibling = _previousSibling(index);
      if (sibling >= 0 && !isTitleBlock(editorBlocks[sibling].node)) {
        _restructure(block, () => _moveRange(index, end, sibling));
      } else if (_moveOutOfList(block, delta)) {
        // Moved out of its list of to-dos (FR-3.32).
      } else if (block.depth > 0) {
        final parentIndex = _parentIndex(index);
        final parent = editorBlocks[parentIndex];
        _restructure(block, () {
          block.node.parentId = _parentOf(parent);
          _moveRange(index, end, parentIndex);
        });
      }
    } else {
      final hasNext =
          end < editorBlocks.length && editorBlocks[end].depth == block.depth;
      if (hasNext) {
        final nextEnd = _subtreeEnd(end);
        _restructure(block, () => _moveRange(index, end, nextEnd - size));
      } else if (_moveOutOfList(block, delta)) {
        // Moved out of its list of to-dos (FR-3.32).
      } else if (block.depth > 0) {
        final parentIndex = _parentIndex(index);
        final parent = editorBlocks[parentIndex];
        final parentEnd = _subtreeEnd(parentIndex);
        _restructure(block, () {
          block.node.parentId = _parentOf(parent);
          _moveRange(index, end, parentEnd - size);
        });
      }
    }
  }

  /// [newIndex] is already adjusted for the removal of the dragged item
  /// (`onReorderItem` semantics), so it can be used as is.
  void _onReorder(int oldIndex, int newIndex) {
    // Dropped on another note: the page moves it there (FR-3.4).
    if (widget.drag?.consumed ?? false) return;
    // The list shows the blocks that are not folded away (FR-3.29).
    final shown = _visibleBlocks;
    final dragged = shown[oldIndex];
    final rest = [...shown]..removeAt(oldIndex);
    final following = newIndex < rest.length ? rest[newIndex] : null;
    _reorder(
      editorBlocks.indexOf(dragged),
      following == null
          ? editorBlocks.length - 1
          : editorBlocks.indexOf(following) -
              (editorBlocks.indexOf(following) > editorBlocks.indexOf(dragged)
                  ? 1
                  : 0),
    );
  }

  /// A dragged block takes everything under it. It lands under the block
  /// above the drop point: as its first child when that block's children
  /// follow it, else as its sibling (nesting design §4.2).
  void _reorder(int oldIndex, int newIndex) {
    final block = editorBlocks[oldIndex];
    // A folded heading takes the section it hides (FR-3.29).
    final end = block.folded ? _foldEnd(oldIndex) : _subtreeEnd(oldIndex);
    // The block that would follow the dragged one, in the list without it.
    final rest = [...editorBlocks]..removeAt(oldIndex);
    final following = newIndex < rest.length ? rest[newIndex] : null;
    final moved = editorBlocks.sublist(oldIndex, end);
    if (following != null && moved.contains(following)) return;
    setState(() {
      editorBlocks.removeRange(oldIndex, end);
      var to =
          following == null
              ? editorBlocks.length
              : editorBlocks.indexOf(following);
      // The title stays first.
      if (to < 1) to = 1;
      editorBlocks.insertAll(to, moved);
      final above = editorBlocks[to - 1];
      final nextIsChild =
          following != null &&
          _parentOf(following) == above.node.id &&
          _canHoldChildren(above);
      final oldParent = _parentOf(block);
      final newParent =
          nextIsChild
              ? above.node.id
              : isTitleBlock(above.node)
              ? widget.node.id
              : _parentOf(above);
      // The blocks of a folded heading's section are its siblings: they
      // move to the same parent (FR-3.29).
      for (final b in moved) {
        if (b == block || _parentOf(b) == oldParent)
          b.node.parentId = newParent;
      }
      _structureChanged();
    });
    _observeSoon();

    widget.onNodesUpdated?.call(widget.node.children!);
  }

  // ---------------------------------------------------------------------------
  // Folding (FR-3.29, nesting design §2.3, §4.4)
  // ---------------------------------------------------------------------------

  /// The blocks folded now, and as the database has them.
  final Set<String> _folded = {};
  Set<String> _foldsSaved = {};

  /// The blocks a fold hides, worked out at each build.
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

  // ---------------------------------------------------------------------------
  // Lists of to-dos (FR-3.32)
  // ---------------------------------------------------------------------------
  //
  // The to-dos that follow each other under the same parent are the children
  // of a `todoList` block, which the editor makes and removes as the to-dos
  // come and go ([_groupTodoLists]). It has no text: it is drawn as a thin
  // bar with the list's filter, and its items are drawn as if it were not
  // there ([EditorBlock.drawDepth]).

  static bool _isTodoList(EditorBlock b) => b.node.type == BlockType.todoList;

  /// How each list shows its ticked to-dos now, and as the database has it.
  final Map<String, TodoView> _todoViews = {};
  Map<String, TodoView> _todoViewsSaved = {};

  /// Hidden ticked to-dos drawn all the same: a search or a link led to them.
  final Set<String> _doneShown = {};

  /// The list under the mouse, and the one holding the caret: their bar
  /// shows its button.
  final ValueNotifier<String?> _hoveredList = ValueNotifier(null);
  final ValueNotifier<String?> _caretList = ValueNotifier(null);

  /// How the list [listId] shows its ticked to-dos.
  TodoView todoViewOf(String listId) => _todoViews[listId] ?? const TodoView();

  /// The ids of the lists made in one pass of [_groupTodoLists].
  final _listIdsTaken = <String>{};

  /// The id of a list made around a run of to-dos that starts with [first]:
  /// the same on every device (`IdFactory.named`), so that two devices that
  /// group the same note on their own make the same list and sync converges
  /// (FR-3.32). The note is part of the name, so that a to-do moved to
  /// another note does not take the id of a list left behind; a random id
  /// when it is already used in the note.
  String _listIdFor(EditorBlock first) {
    final id = IdFactory.named('todo-list:${widget.node.id}:${first.node.id}');
    final taken =
        _listIdsTaken.contains(id) || editorBlocks.any((b) => b.node.id == id);
    final chosen = taken ? IdFactory.generate() : id;
    _listIdsTaken.add(chosen);
    return chosen;
  }

  /// Puts every run of to-dos in a list block, as [arrangeTodoLists] says.
  /// True when that changed the blocks; the caller then runs
  /// [_structureChanged].
  bool _groupTodoLists() {
    if (editorBlocks.isEmpty) return false;
    _computeDepths();
    final title = editorBlocks.first;
    final before = [...editorBlocks];
    final parents = {for (final b in before) b: _parentOf(b)};
    // The block the editor's index points at keeps it.
    final focused =
        focusedBlockIndex >= 0 && focusedBlockIndex < editorBlocks.length
            ? editorBlocks[focusedBlockIndex]
            : null;
    final after = arrangeTodoLists<EditorBlock>(
      editorBlocks,
      root: widget.node.id,
      id: (b) => b.node.id,
      parent: _parentOf,
      type: (b) => b.node.type,
      isTodo: (b) => b.isTodo && !identical(b, title),
      setParent: (b, parent) => b.node.parentId = parent,
      newList: (parent, first, from) {
        final id = _listIdFor(first);
        final now = DateTime.now();
        final list = _makeEditorBlock(
          BlockNode(
            id: id,
            parentId: parent,
            type: BlockType.todoList,
            order: 0,
            blockContent: BlockContentFactory.create(blockId: id, content: ''),
            children: [],
            createdAt: now,
            updatedAt: now,
          ),
        );
        // What is left of a list shows as it did.
        final view = from == null ? null : _todoViews[from.node.id];
        if (view != null) _todoViews[id] = view;
        return list;
      },
    );
    _listIdsTaken.clear();
    final changed =
        !listEquals(after, before) ||
        before.any((b) => _parentOf(b) != parents[b]);
    if (!changed) return false;
    editorBlocks
      ..clear()
      ..addAll(after);
    final at = focused == null ? -1 : editorBlocks.indexOf(focused);
    if (at >= 0) focusedBlockIndex = at;
    return true;
  }

  /// The size of each image that has one (FR-3.33), and what the database
  /// has.
  final _imageWidths = <String, int?>{};
  var _imageWidthsSaved = <String, int?>{};

  /// Reads the sizes of the images; one changed here meanwhile stays.
  Future<void> _loadImageWidths() async {
    if (!mounted || !editorBlocks.any((b) => b.node.type == BlockType.image)) {
      return;
    }
    try {
      final db = await BlockDatabase.instance.database;
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT p.block_id AS id, p.value AS value FROM note_blocks nb
        CROSS JOIN block_property p ON p.block_id = nb.id
        WHERE p.key = ?
        ''',
        [widget.node.id, BlockPropertyDatabase.keyImageWidth],
      );
      if (!mounted) return;
      final found = {
        for (final r in rows)
          r['id'] as String: ResizableImage.kept(
            int.tryParse(r['value'] as String) ?? 100,
          ),
      };
      final changed = imageWidthChanges.keys.toSet();
      if (mapEquals(found, _imageWidthsSaved)) return;
      setState(() {
        _imageWidthsSaved = found;
        _imageWidths
          ..removeWhere((id, _) => !changed.contains(id))
          ..addAll({
            for (final MapEntry(:key, :value) in found.entries)
              if (!changed.contains(key)) key: value,
          });
      });
    } catch (e) {
      debugPrint('Image sizes not read: $e');
    }
  }

  /// The sizes to write with the next save, by image; null to forget one.
  Map<String, int?> get imageWidthChanges => {
    for (final b in editorBlocks)
      if (b.node.type == BlockType.image &&
          _imageWidths[b.node.id] != _imageWidthsSaved[b.node.id])
        b.node.id: _imageWidths[b.node.id],
  };

  /// The save wrote [widths].
  void imageWidthsSaved(Map<String, int?> widths) =>
      _imageWidthsSaved = {..._imageWidthsSaved, ...widths};

  /// Draws the image [block] at [percent] of the text's width; null for all
  /// of it. Saved with the note.
  void setImageWidth(EditorBlock block, int? percent) {
    if (_imageWidths[block.node.id] == percent) return;
    setState(() => _imageWidths[block.node.id] = percent);
    widget.onContentChanged?.call();
  }

  Future<void> _loadTodoViews() async {
    if (!mounted || !editorBlocks.any(_isTodoList)) return;
    try {
      final db = await BlockDatabase.instance.database;
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT p.block_id AS id, p.value AS value FROM note_blocks nb
        CROSS JOIN block_property p ON p.block_id = nb.id
        WHERE p.key = ?
        ''',
        [widget.node.id, BlockPropertyDatabase.keyTodoView],
      );
      if (!mounted || rows.isEmpty) return;
      setState(() {
        for (final r in rows) {
          final id = r['id'] as String;
          final view = TodoView.decode(r['value'] as String?);
          _todoViewsSaved[id] = view;
          // A view chosen while this was read wins.
          _todoViews.putIfAbsent(id, () => view);
        }
      });
    } catch (e) {
      debugPrint('To-do views not read: $e');
    }
  }

  /// The views to write with the next save, by list: only lists still in
  /// the note whose view is not the one the database has.
  Map<String, TodoView> get todoViewChanges => {
    for (final b in editorBlocks)
      if (_isTodoList(b) &&
          todoViewOf(b.node.id) !=
              (_todoViewsSaved[b.node.id] ?? const TodoView()))
        b.node.id: todoViewOf(b.node.id),
  };

  /// The save wrote [views].
  void todoViewsSaved(Map<String, TodoView> views) =>
      _todoViewsSaved = {..._todoViewsSaved, ...views};

  /// Hides or shows the ticked to-dos of [list], or moves them down (which
  /// is a step that can be undone; turning it off moves nothing back).
  void setTodoView(EditorBlock list, TodoView view) {
    final id = list.node.id;
    final old = todoViewOf(id);
    if (view == old) return;
    setState(() {
      if (view.hideDone != old.hideDone) {
        _doneShown.removeAll([for (final b in _itemsOf(list)) b.node.id]);
      }
      _todoViews[id] = view;
    });
    if (view.doneLast && !old.doneLast) _sortList(list);
    _leaveHiddenBlock();
    // Saved with the note, after the usual pause.
    widget.onContentChanged?.call();
  }

  /// The blocks under [list], in order.
  List<EditorBlock> _itemsOf(EditorBlock list) {
    final index = editorBlocks.indexOf(list);
    if (index < 0) return const [];
    return editorBlocks.sublist(index + 1, _subtreeEnd(index));
  }

  /// The list [block] is an item of, or null.
  EditorBlock? _listOf(EditorBlock block) {
    final index = editorBlocks.indexOf(block);
    if (index < 0) return null;
    final parent = _parentIndex(index);
    if (parent < 0 || !_isTodoList(editorBlocks[parent])) return null;
    return editorBlocks[parent];
  }

  void _onToggledDone(EditorBlock block) {
    _doneShown.remove(block.node.id);
    final list = _listOf(block);
    if (list == null) return;
    final view = todoViewOf(list.node.id);
    if (view.doneLast) _sortList(list);
    if (view.hideDone) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _leaveHiddenBlock();
      });
    }
  }

  /// Puts the ticked items of [list] after the others.
  void _sortList(EditorBlock list) {
    _computeDepths();
    final index = editorBlocks.indexOf(list);
    if (index < 0) return;
    final end = _subtreeEnd(index);
    final items = editorBlocks.sublist(index + 1, end);
    final order = withDoneLast(
      items,
      depth: (b) => b.depth,
      type: (b) => b.node.type,
    );
    if (listEquals(order, items)) return;
    final focused = editorBlocks.where((b) => b.focusNode.hasFocus).firstOrNull;
    _restructure(focused ?? list, () {
      editorBlocks.replaceRange(index + 1, end, order);
    });
  }

  /// Adds to [hidden] every ticked item of a list that hides them, with
  /// what is under it, unless an unticked to-do is among that; and tells
  /// each list's bar what it shows.
  void _hideDone(Set<String> hidden) {
    for (var i = 1; i < editorBlocks.length; i++) {
      final list = editorBlocks[i];
      if (!_isTodoList(list)) continue;
      final view = todoViewOf(list.node.id);
      final end = _subtreeEnd(i);
      var done = 0;
      var hiddenHere = 0;
      var j = i + 1;
      while (j < end) {
        final item = editorBlocks[j];
        final itemEnd = _subtreeEnd(j);
        if (item.node.type == BlockType.todoDone) {
          done++;
          final under = editorBlocks.sublist(j, itemEnd);
          if (view.hideDone &&
              !_doneShown.contains(item.node.id) &&
              !under.any((c) => c.node.type == BlockType.todoItem)) {
            hidden.addAll([for (final c in under) c.node.id]);
            hiddenHere++;
          }
        }
        j = itemEnd;
      }
      list.listInfo = TodoListInfo(
        view: view,
        done: done,
        hidden: hiddenHere,
        onChanged: (v) => setTodoView(list, v),
        hovered: _hoveredList,
        caret: _caretList,
      );
    }
  }

  bool _revealDone(int index) {
    final reveal = <String>{
      for (var i = 1; i <= index; i++)
        if (editorBlocks[i].node.type == BlockType.todoDone &&
            _subtreeEnd(i) > index &&
            _hidden.contains(editorBlocks[i].node.id))
          editorBlocks[i].node.id,
    };
    if (reveal.isEmpty) return false;
    setState(() => _doneShown.addAll(reveal));
    return true;
  }

  /// The caret does not stay in a block that has just been hidden.
  void _leaveHiddenBlock() {
    final index = editorBlocks.indexWhere(
      (b) =>
          b.focusNode.hasFocus &&
          _hidden.contains(b.node.id) &&
          // A cell of a table shown is where the caret may be (FR-3.24).
          !(b.isTablePart &&
              !_hidden.contains(tableOf(b)?.node.id ?? b.node.id)),
    );
    if (index < 0) return;
    editorBlocks[index].focusNode.unfocus();
    _closeOverlays();
  }

  /// Gives every numbered item its position in the run of numbered items
  /// among its siblings: 1, 2, 3, then 1 again after anything else; nested
  /// items count apart from their parents (FR-3.28).
  void _numberListItems() {
    final last = <String, (bool, int)>{};
    for (final b in editorBlocks) {
      final parent = _parentOf(b);
      final previous = last[parent];
      if (b.node.type == BlockType.numberedItem) {
        b.listNumber = previous != null && previous.$1 ? previous.$2 + 1 : 1;
        last[parent] = (true, b.listNumber);
      } else {
        last[parent] = (false, 0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _computeDepths();
    _computeFolds();
    _numberListItems();
    final shown = _shown = _visibleBlocks;
    if (widget.outline != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateOutline());
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _hideKeyboardOnSwipeDown,
      child: Listener(
        key: _listKey,
        onPointerDown: _onRangePointerDown,
        onPointerMove: _onRangePointerMove,
        onPointerUp: _onRangePointerUp,
        onPointerCancel: _onRangePointerUp,
        child: _blockList(shown),
      ),
    );
  }

  /// How far a finger moves down over the note before the keyboard goes.
  static const keyboardSwipe = 24.0;
  double _swipedDown = 0;

  /// A swipe down over the note hides the keyboard, as in the phone's own
  /// notes; a swipe up, to read further, keeps it. The keyboard is read from
  /// the view: the page's `Scaffold` takes it out of the body's `MediaQuery`. A short note does not
  /// scroll: the list is always scrollable so that its overscroll counts too.
  bool _hideKeyboardOnSwipeDown(ScrollNotification notification) {
    final dy = switch (notification) {
      ScrollUpdateNotification(:final dragDetails?) => dragDetails.delta.dy,
      OverscrollNotification(:final dragDetails?) => dragDetails.delta.dy,
      _ => null,
    };
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      _swipedDown = 0;
    } else if (dy != null) {
      _swipedDown = dy > 0 ? _swipedDown + dy : 0;
      if (_swipedDown >= keyboardSwipe &&
          View.of(context).viewInsets.bottom > 0) {
        _swipedDown = 0;
        FocusManager.instance.primaryFocus?.unfocus();
      }
    }
    return false;
  }

  Widget _blockList(List<EditorBlock> shown) {
    return ReorderableListView.builder(
      scrollController: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: shown.length,
      onReorderItem: _onReorder,
      onReorderStart: (index) {
        if (index < shown.length) {
          widget.drag?.start(shown[index].node);
        }
      },
      onReorderEnd: (_) => widget.drag?.end(),
      itemBuilder: (context, index) {
        final editorBlock = shown[index];
        Widget row = DecoratedBox(
          decoration: BoxDecoration(
            color:
                _allSelected
                    ? Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.16)
                    : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: CompositedTransformTarget(
            link: editorBlock.layerLink,
            child: RangeRow(
              block: editorBlock,
              whole: _isRangeAtom(editorBlock) && !_isTodoList(editorBlock),
              child: buildBlock(editorBlock, context),
            ),
          ),
        );
        // A list of to-dos shows its filter while the mouse is over it or
        // the caret in it (FR-3.32). Every row has the same widgets, so that
        // a block put in a list as it is typed keeps its field and the
        // keyboard.
        row = MouseRegion(
          onEnter: (_) => _hoveredList.value = editorBlock.listId,
          onExit: (_) {
            if (_hoveredList.value == editorBlock.listId) {
              _hoveredList.value = null;
            }
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onFocusChange: (focused) {
              final list = editorBlock.listId;
              if (focused) {
                _caretList.value = list;
              } else if (_caretList.value == list) {
                _caretList.value = null;
              }
            },
            child: row,
          ),
        );
        return Padding(
          key: ValueKey(editorBlock.node.id),
          // The bar of a list of to-dos sits close to its first item.
          padding:
              _isTodoList(editorBlock)
                  ? const EdgeInsets.only(top: 2)
                  : const EdgeInsets.symmetric(vertical: 2),
          child: row,
        );
      },
    );
  }
}
