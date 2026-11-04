import 'package:Cephal/editor/widgets/tag_search_overlay.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/editor/blocks/block.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/widgets/link_search_overlay.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'dart:async';

import 'package:flutter/material.dart';

class RichTextEditor extends StatefulWidget {
  final BlockNode node;
  final Function(List<BlockNode>)? onNodesUpdated;

  /// Called whenever the text of any block changes.
  final VoidCallback? onContentChanged;

  /// Called when the user taps a [[Note Title]] link. Receives the target note ID.
  final Future<void> Function(String noteId)? onNavigateToNote;
  final bool autofocus;

  const RichTextEditor({
    super.key,
    required this.node,
    this.onNodesUpdated,
    this.onContentChanged,
    this.onNavigateToNote,
    this.autofocus = false,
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

  /// Re-checks which `[[links]]` point to no note, shortly after typing stops.
  Timer? _linkStatusTimer;

  StreamSubscription<BlockTextChanged>? _textEvents;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    widget.node.children ??= [BlockNode.paragraphFromScratch(0)];
    editorBlocks = widget.node.children!.map(_makeEditorBlock).toList();

    _textEvents = BlockTextEvents.stream.listen(_onBlockTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refreshLinkStatus();
    });

    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusFirstBlock();
      });
    }
  }

  @override
  void dispose() {
    _linkStatusTimer?.cancel();
    _textEvents?.cancel();
    _closeLinkOverlay();
    _closeTagOverlay();
    super.dispose();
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
      onTagSearchStarted: _onTagSearchStarted,
      onTagSearchEnded: _onTagSearchEnded,
      isTitle:
          () => editorBlocks.isNotEmpty && identical(editorBlocks.first, block),
      onLinkSearchStarted: _onLinkSearchStarted,
      onLinkSearchEnded: _onLinkSearchEnded,
      onLinkTapped: _onLinkTapped,
      onArrowChange: _onArrowChanged,
    );
    block.focusNode.addListener(() {
      if (block.focusNode.hasFocus) {
        final index = editorBlocks.indexOf(block);
        if (index != -1) setState(() => focusedBlockIndex = index);
      }
    });
    return block;
  }

  void _onContentChanged() {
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
    final titles = {
      for (final b in editorBlocks)
        ...BlockParser.extractLinkTitles(b.controller.text),
    };
    var unresolved = <String>{};
    if (titles.isNotEmpty) {
      final resolved = await LinkDatabase.instance.getNoteIdsByTitles(
        titles.toList(),
      );
      if (!mounted) return;
      final known = {
        for (final t in resolved.keys) NoteTitles.normalize(t),
        if (editorBlocks.isNotEmpty)
          NoteTitles.normalize(editorBlocks.first.controller.text),
      };
      unresolved = {
        for (final t in titles)
          if (!known.contains(NoteTitles.normalize(t))) NoteTitles.normalize(t),
      };
    }
    for (final b in editorBlocks) {
      b.controller.unresolvedLinks = unresolved;
    }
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

    return CompositedTransformFollower(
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

    return CompositedTransformFollower(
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
    );
  }

  Future<void> _onLinkTapped(String noteTitle) async {
    final noteId = await LinkDatabase.instance.getNoteIdByTitle(noteTitle);
    if (noteId != null) {
      widget.onNavigateToNote?.call(noteId);
      return;
    }
    await _offerToCreateNote(noteTitle);
  }

  /// FR-5.7: activating an unresolved link offers to create the note, in the
  /// folder of the current note (the Inbox at the root), and opens it.
  Future<void> _offerToCreateNote(String title) async {
    final ownTitle =
        editorBlocks.isEmpty ? '' : editorBlocks.first.controller.text;
    if (NoteTitles.normalize(title) == NoteTitles.normalize(ownTitle)) return;
    if (!mounted) return;

    final create = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Note not found'),
            content: Text('No note is titled "$title". Create it?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create'),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void focusFirstBlock() {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].focusNode.requestFocus();
  }

  /// Rewrites `[[oldTitle]]` to `[[newTitle]]` in the blocks held in memory
  /// (FR-5.5), keeping the cursor where it was.
  void renameLinkInBlocks(String oldTitle, String newTitle) {
    for (final block in editorBlocks) {
      final value = block.controller.value;
      final text = BlockParser.renameLink(value.text, oldTitle, newTitle);
      if (text == value.text) continue;
      final offset = value.selection.baseOffset.clamp(0, text.length);
      block.controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: offset),
      );
    }
    refreshLinkStatus();
  }

  /// A block of this note was rewritten in the database (linked mention,
  /// edit of a transcluded block): mirror it so a later save keeps it.
  void _onBlockTextChanged(BlockTextChanged event) {
    for (final block in editorBlocks) {
      if (block.node.id != event.blockId) continue;
      if (block.controller.text == event.text) return;
      final offset = block.controller.selection.baseOffset.clamp(
        0,
        event.text.length,
      );
      block.controller.value = TextEditingValue(
        text: event.text,
        selection: TextSelection.collapsed(offset: offset),
      );
      return;
    }
  }

  /// Replaces the text of the first block (the note title).
  void setFirstBlockText(String text) {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].controller.text = text;
  }

  void _addBlockAfter(EditorBlock editorBlock, String textAfterCursor) {
    _closeOverlays();
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1) return;

    if (editorBlock.node.type == BlockType.listItem &&
        editorBlock.controller.text.isEmpty) {
      editorBlock.listState.isList = 0;
      setState(() {
        editorBlock.node.type = BlockType.paragraph;
        editorBlock.node.updatedAt = DateTime.now();
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editorBlock.focusNode.requestFocus();
      });
      return;
    }

    final newType =
        editorBlock.node.type == BlockType.listItem
            ? BlockType.listItem
            : BlockType.paragraph;

    final newId = IdFactory.generate();
    final newNode = BlockNode(
      id: newId,
      parentId: editorBlock.node.parentId,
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

    setState(() {
      widget.node.children!.insert(index + 1, newNode);
      editorBlocks.insert(index + 1, newEditorBlock);
      focusedBlockIndex = index + 1;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(context).requestFocus(newEditorBlock.focusNode);
        newEditorBlock.controller.selection = TextSelection.collapsed(
          offset: 0,
        );
      }
    });
  }

  bool _isPrecededByProtectedBlock(int index) {
    if (index <= 0) return false;
    final prevType = editorBlocks[index - 1].node.type;
    return prevType == BlockType.webbookmark || prevType == BlockType.image;
  }

  bool _isProtectedBlock(BlockType type) =>
      type == BlockType.webbookmark ||
      type == BlockType.image ||
      type == BlockType.document;

  void _focusClosestNonProtectedAbove(int index) {
    for (int i = index - 1; i >= 0; i--) {
      if (!_isProtectedBlock(editorBlocks[i].node.type)) {
        final target = editorBlocks[i];
        setState(() => focusedBlockIndex = i);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            FocusScope.of(context).requestFocus(target.focusNode);
            target.controller.selection = TextSelection.collapsed(
              offset: target.controller.text.length,
            );
          }
        });
        return;
      }
    }
  }

  void _focusClosestNonProtectedBelow(int index) {
    for (int i = index + 1; i >= 0; i++) {
      if (!_isProtectedBlock(editorBlocks[i].node.type)) {
        final target = editorBlocks[i];
        setState(() {
          focusedBlockIndex = i;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            FocusScope.of(context).requestFocus(target.focusNode);
            target.controller.selection = TextSelection.collapsed(
              offset: target.controller.text.length,
            );
          }
        });
        return;
      }
    }
  }

  void _mergeWithPreviousBlock(EditorBlock editorBlock) {
    _closeOverlays();
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;
    if (_isPrecededByProtectedBlock(index)) {
      _focusClosestNonProtectedAbove(index);
      return;
    }

    setState(() {
      editorBlocks[index - 1].merge(editorBlock);
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);
      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });

    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  void _deleteBlock(EditorBlock editorBlock) {
    _closeOverlays();
    // Getting the index of the block
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) {
      return;
    }

    // if the block is not yet a paragraph, turn
    // it into one before deleting it
    if (editorBlock.node.type != BlockType.paragraph) {
      setState(() {
        editorBlock.node.type = BlockType.paragraph;
      });
      return;
    }

    if (index == editorBlocks.length - 1) {
      // In case the focused block is the last one
      if (_isPrecededByProtectedBlock(index)) {
        // Do not delete the last non protected block
        _focusClosestNonProtectedAbove(index);
        return;
      } else {
        setState(() {
          widget.node.children!.remove(index);
          editorBlocks.removeAt(index);
          focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
        });
        _focusClosestNonProtectedAbove(index);
      }
    } else {
      setState(() {
        widget.node.children!.removeAt(index);
        editorBlocks.removeAt(index);
        focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
      });
      _focusClosestNonProtectedAbove(index);
    }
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

  /// [newIndex] is already adjusted for the removal of the dragged item
  /// (`onReorderItem` semantics), so it can be used as is.
  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      final editorBlock = editorBlocks.removeAt(oldIndex);
      editorBlocks.insert(newIndex, editorBlock);

      final node = widget.node.children!.removeAt(oldIndex);
      widget.node.children!.insert(newIndex, node);

      for (int i = 0; i < widget.node.children!.length; i++) {
        widget.node.children![i].order = i.toDouble();
      }
    });

    widget.onNodesUpdated?.call(widget.node.children!);
  }

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      itemCount: editorBlocks.length,
      onReorderItem: _onReorder,
      itemBuilder: (context, index) {
        final editorBlock = editorBlocks[index];

        return Padding(
          key: ValueKey(editorBlock.node.id),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: CompositedTransformTarget(
            link: editorBlock.layerLink,
            child: buildBlock(editorBlock, context),
          ),
        );
      },
    );
  }
}
