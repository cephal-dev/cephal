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
import 'package:Cephal/editor/widgets/field_handles.dart';
import 'package:Cephal/editor/widgets/range_handles.dart';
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

part 'rich_text/base.dart';
part 'rich_text/commands.dart';
part 'rich_text/completion.dart';
part 'rich_text/editing.dart';
part 'rich_text/find.dart';
part 'rich_text/focus.dart';
part 'rich_text/folding.dart';
part 'rich_text/images.dart';
part 'rich_text/links.dart';
part 'rich_text/markdown.dart';
part 'rich_text/media.dart';
part 'rich_text/moving.dart';
part 'rich_text/nesting.dart';
part 'rich_text/outline.dart';
part 'rich_text/range_edits.dart';
part 'rich_text/ranges.dart';
part 'rich_text/references.dart';
part 'rich_text/spelling.dart';
part 'rich_text/tables.dart';
part 'rich_text/todos.dart';
part 'rich_text/touch_ranges.dart';
part 'rich_text/undo.dart';
part 'rich_text/voice.dart';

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

  /// Set to true while a selection over several blocks made with a finger is
  /// there (FR-3.34), so that the page shows what can be done with it.
  final ValueNotifier<bool>? touchRange;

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
    this.touchRange,
    this.outline,
    this.onEdited,
  });

  @override
  RichTextEditorState createState() => RichTextEditorState();
}

/// The state of the editor, in parts by what they are about: each file of
/// `rich_text/` holds one, with the data only it needs.
class RichTextEditorState extends _EditorBase with _Images, _Nesting, _Markdown, _Spelling, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Moving, _Outline, _References, _Editing, _Undo, _Focus, _Links, _Ranges, _TouchRanges, _RangeEdits, _Commands {
  StreamSubscription<BlockTextChanged>? _textEvents;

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

  @override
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

  /// Replaces the text of the first block (the note title).
  void setFirstBlockText(String text) {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].controller.text = text;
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
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Listener(
            key: _listKey,
            onPointerDown: _onRangePointerDown,
            onPointerMove: _onRangePointerMove,
            onPointerUp: _onRangePointerUp,
            onPointerCancel: _onRangePointerUp,
            child: _blockList(shown),
          ),
          Positioned.fill(child: _rangeHandles()),
        ],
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
    if (notification case ScrollStartNotification(dragDetails: _?)) {
      _onTouchScroll();
    }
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
