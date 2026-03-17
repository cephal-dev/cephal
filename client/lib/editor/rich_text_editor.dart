import 'package:any_link_preview/any_link_preview.dart';
import 'package:client/editor/editor_block.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/editor/widgets/link_search_overlay.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/database/link_database.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/factories/id_factory.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class RichTextEditor extends StatefulWidget {
  final BlockNode node;
  final Function(List<BlockNode>)? onNodesUpdated;

  /// Called when the user taps a [[Note Title]] link. Receives the target note ID.
  final Future<void> Function(String noteId)? onNavigateToNote;

  const RichTextEditor({
    super.key,
    required this.node,
    this.onNodesUpdated,
    this.onNavigateToNote,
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

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    widget.node.children ??= [BlockNode.paragraphFromScratch(0)];
    editorBlocks = widget.node.children!.map(_makeEditorBlock).toList();
  }

  @override
  void dispose() {
    _closeLinkOverlay();
    super.dispose();
  }

  EditorBlock _makeEditorBlock(BlockNode node) {
    return EditorBlock(
      node,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
      onMerge: _mergeWithPreviousBlock,
      onStyleChanged: _onStyleChanged,
      onLinkSearchStarted: _onLinkSearchStarted,
      onLinkSearchEnded: _onLinkSearchEnded,
      onLinkTapped: _onLinkTapped,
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

  Future<void> _onLinkTapped(String noteTitle) async {
    final noteId = await LinkDatabase.instance.getNoteIdByTitle(noteTitle);
    if (noteId != null) {
      widget.onNavigateToNote?.call(noteId);
    }
  }

  // ---------------------------------------------------------------------------
  // Editor operations
  // ---------------------------------------------------------------------------

  void _onStyleChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void focusFirstBlock() {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].focusNode.requestFocus();
  }

  void _addBlockAfter(EditorBlock editorBlock) {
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
      blockContent: BlockContentFactory.create(blockId: newId, content: ''),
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
      }
    });
  }

  void _mergeWithPreviousBlock(EditorBlock editorBlock) {
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;

    setState(() {
      editorBlocks[index - 1].merge(editorBlock);
      print("merging");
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
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1 || editorBlocks.length == 1) return;

    setState(() {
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

  // ---------------------------------------------------------------------------
  // Rendering helpers
  // ---------------------------------------------------------------------------

  TextStyle _resolveTextStyle(EditorBlock editorBlock) {
    final textTheme = Theme.of(context).textTheme;
    switch (editorBlock.node.type) {
      case BlockType.heading1:
        return textTheme.headlineLarge ?? const TextStyle(fontSize: 32);
      case BlockType.heading2:
        return textTheme.headlineMedium ?? const TextStyle(fontSize: 28);
      case BlockType.heading3:
        return textTheme.headlineSmall ?? const TextStyle(fontSize: 24);
      default:
        return textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    }
  }

  String? _textFieldHintText(EditorBlock editorBlock) {
    switch (editorBlock.node.type) {
      case BlockType.heading1:
        return "Heading 1";
      case BlockType.heading2:
        return "Heading 2";
      case BlockType.heading3:
        return "Heading 3";
      default:
        return null;
    }
  }

  Widget _buildTextField(EditorBlock editorBlock) {
    final hintText = _textFieldHintText(editorBlock);
    return TextField(
      controller: editorBlock.controller,
      focusNode: editorBlock.focusNode,
      inputFormatters: [
        editorBlock.hformatter,
        editorBlock.lformatter,
        editorBlock.formatter,
      ],
      cursorColor: Colors.black,
      maxLines: null,
      decoration: InputDecoration(
        border: InputBorder.none,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
        hintText: hintText,
      ),
      style: _resolveTextStyle(editorBlock),
      strutStyle: StrutStyle.fromTextStyle(_resolveTextStyle(editorBlock)),
      onTap: () {
        // After a tap the controller selection is already updated.
        final offset = editorBlock.controller.selection.baseOffset;
        if (offset < 0) return;
        final title = editorBlock.controller.linkTitleAtOffset(offset);
        if (title != null) editorBlock.onLinkTapped?.call(title);
      },
    );
  }

  Widget _buildBookmark(EditorBlock editorBlock) {
    final url = editorBlock.node.blockContent.content;
    if (url == null || url.isEmpty) return _buildTextField(editorBlock);

    return AnyLinkPreview(
      link: url,
      displayDirection: UIDirection.uiDirectionHorizontal,
      showMultimedia: true,
      bodyMaxLines: 10,
      bodyTextOverflow: TextOverflow.ellipsis,
      titleStyle: const TextStyle(
        color: Colors.black,
        fontWeight: FontWeight.bold,
        fontSize: 15,
      ),
      bodyStyle: const TextStyle(color: Colors.grey, fontSize: 12),
      errorWidget: Container(
        color: Colors.grey[300],
        padding: const EdgeInsets.all(8),
        child: const Text('Preview unavailable'),
      ),
      cache: const Duration(days: 7),
      borderRadius: 12,
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.grey)],
      onTap: () {
        final uri = Uri.tryParse(url);
        if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
      },
    );
  }

  Widget _buildBlock(EditorBlock editorBlock) {
    if (editorBlock.node.type == BlockType.webbookmark) {
      return _buildBookmark(editorBlock);
    }

    final isList = editorBlock.node.type == BlockType.listItem;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child:
              isList
                  ? const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text('•', style: TextStyle(fontSize: 16)),
                  )
                  : const SizedBox.shrink(),
        ),
        Expanded(child: _buildTextField(editorBlock)),
      ],
    );
  }

  void _onReorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;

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
      onReorder: _onReorder,
      itemBuilder: (context, index) {
        final editorBlock = editorBlocks[index];

        editorBlock.focusNode.addListener(() {
          if (editorBlock.focusNode.hasFocus) {
            setState(() => focusedBlockIndex = index);
          }
        });

        return Padding(
          key: ValueKey(editorBlock.node.id),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: CompositedTransformTarget(
            link: editorBlock.layerLink,
            child: _buildBlock(editorBlock),
          ),
        );
      },
    );
  }
}
