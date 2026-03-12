import 'package:any_link_preview/any_link_preview.dart';
import 'package:client/editor/editor_block.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/factories/id_factory.dart';
import 'package:flutter/material.dart';

class RichTextEditor extends StatefulWidget {
  final BlockNode node;
  final Function(List<BlockNode>)? onNodesUpdated;

  const RichTextEditor({super.key, required this.node, this.onNodesUpdated});

  @override
  RichTextEditorState createState() => RichTextEditorState();
}

class RichTextEditorState extends State<RichTextEditor> {
  Color cursorColor = Colors.black;
  TextStyle style = TextStyle(color: Colors.black);
  Color backgroundCursorColor = Colors.blue;

  late HeaderState headerState;

  int focusedBlockIndex = 0;

  late List<EditorBlock> editorBlocks; // Can be EditorBlock or other block types

  @override
  void initState() {
    super.initState();

    widget.node.children ??= [BlockNode.paragraphFromScratch(0)];

    /// Build EditorBlocks from domain blocks
    editorBlocks =
        widget.node.children!.map((node) {
          return EditorBlock(
            node,
            onEnter: _addBlockAfter,
            onBackSpaceOrDelete: _deleteBlock,
            onStyleChanged: _onStyleChanged,
          );
        }).toList();
  }

  @override
  void dispose() {
    super.dispose();
  }

  /// Called when a block's type changes (heading, list, bookmark…).
  /// Deferred to avoid calling setState during text input processing.
  void _onStyleChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  /// Set to focus on the first editable block
  void focusFirstBlock() {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].focusNode.requestFocus();
  }

  /// Add a new block directly after [editorBlock].
  /// If [editorBlock] is an empty listItem, converts it to paragraph instead.
  /// If [editorBlock] is a non-empty listItem, the new block inherits the listItem type.
  void _addBlockAfter(EditorBlock editorBlock) {
    final index = editorBlocks.indexOf(editorBlock);
    if (index == -1) return;

    // Empty listItem + Enter → exit list mode
    if (editorBlock.node.type == BlockType.listItem &&
        editorBlock.controller.text.isEmpty) {
      editorBlock.listState.isList = 0; // bypass notifyListeners to avoid mid-frame setState
      setState(() {
        editorBlock.node.type = BlockType.paragraph;
        editorBlock.node.updatedAt = DateTime.now();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editorBlock.focusNode.requestFocus();
      });
      return;
    }

    final newType = editorBlock.node.type == BlockType.listItem
        ? BlockType.listItem
        : BlockType.paragraph;

    final newId = IdFactory.generate();
    final newNode = BlockNode(
      id: newId,
      parentId: editorBlock.node.parentId,
      type: newType,
      order: editorBlock.node.order + 1,
      blockContent: BlockContentFactory.create(blockId: newId, content: ""),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final newEditorBlock = EditorBlock(
      newNode,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
      onStyleChanged: _onStyleChanged,
    );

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

  /// Delete the editable block [editorBlock]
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
        ).requestFocus((editorBlocks[focusedBlockIndex]).focusNode);
      }
    });

    if (widget.onNodesUpdated != null) {
      widget.onNodesUpdated!(List.from(widget.node.children!));
    }
  }

  /// Return the theme to use for [editorBlock] depending of its type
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

  Widget _buildTextField(EditorBlock editorBlock) {
    return TextField(
      controller: editorBlock.controller,
      focusNode: editorBlock.focusNode,
      inputFormatters: [editorBlock.hformatter, editorBlock.lformatter, editorBlock.formatter],
      cursorColor: Colors.black,
      maxLines: null,
      decoration: const InputDecoration(
        border: InputBorder.none,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
      ),
      style: _resolveTextStyle(editorBlock),
      strutStyle: StrutStyle.fromTextStyle(_resolveTextStyle(editorBlock)),
    );
  }

  Widget _buildBookmark(EditorBlock editorBlock) {
    final url = editorBlock.node.blockContent.content;

    if (url == null || url.isEmpty) {
      return _buildTextField(editorBlock);
    }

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
        child: const Text("Preview unavailable"),
      ),
      cache: const Duration(days: 7),
      borderRadius: 12,
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.grey)],
      onTap: () {},
    );
  }

  Widget _buildBlock(EditorBlock editorBlock) {
    if (editorBlock.node.type == BlockType.webbookmark) {
      return _buildBookmark(editorBlock);
    }

    // Always use a Row so the TextField is never unmounted when toggling
    // between listItem and paragraph — keeps focus intact.
    final isList = editorBlock.node.type == BlockType.listItem;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child: isList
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
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }

    setState(() {
      final editorBlock = editorBlocks.removeAt(oldIndex);
      editorBlocks.insert(newIndex, editorBlock);

      final node = widget.node.children!.removeAt(oldIndex);
      widget.node.children!.insert(newIndex, node);

      // update order field if you rely on it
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
        // Track focus
        editorBlock.focusNode.addListener(() {
          if (editorBlock.focusNode.hasFocus) {
            setState(() {
              focusedBlockIndex = index;
            });
          }
        });

        return Padding(
          key: ValueKey(editorBlock.node.id),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: _buildBlock(editorBlock),
        );
      },
    );
  }
}
