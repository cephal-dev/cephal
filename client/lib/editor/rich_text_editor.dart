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

    /// Build EditorBlocks from domain blocks
    editorBlocks =
        widget.node.children!.map((node) {
          return EditorBlock(
            node,
            onEnter: _addBlockAfter,
            onBackSpaceOrDelete: _deleteBlock,
            onStyleChanged: () {
              //widget.onNodesUpdated?.call(widget.node.children!);
            },
          );
        }).toList();
  }

  @override
  void dispose() {
    super.dispose();
  }

  void focusFirstBlock() {
    if (editorBlocks.isEmpty) return;
    editorBlocks[0].focusNode.requestFocus();
  }

  void _addBlockAfter(EditorBlock editorBlock) {
    final index = editorBlocks.indexOf(editorBlock);

    if (index == -1) return;

    final newId = IdFactory.generate();

    final newNode = BlockNode(
      id: newId,
      type: BlockType.paragraph,
      order: editorBlock.node.order + 1,
      blockContent: BlockContentFactory.create(blockId: newId, content: ""),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // widget.blocks.insert(index + 1, newBlock);

    /// Create UI projection
    final newEditorBlock = EditorBlock(
      newNode,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
      onStyleChanged: () {
        widget.onNodesUpdated?.call(widget.node.children!);
      },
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

  void _deleteBlockById(String blockId) {
    final index = widget.node.children!.indexWhere((b) => b.id == blockId);

    if (index == -1 || widget.node.children!.length == 1) return;

    setState(() {
      widget.node.children!.removeAt(index);
      editorBlocks.removeAt(index);

      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });

    if (widget.onNodesUpdated != null) {
      widget.onNodesUpdated!(List.from(widget.node.children!));
    }
  }

  void _updateBlock(BlockNode updatedBlock) {
    final index = widget.node.children!.indexWhere(
      (b) => b.id == updatedBlock.id,
    );

    if (index != -1) {
      setState(() {
        widget.node.children![index] = updatedBlock;
      });

      if (widget.onNodesUpdated != null) {
        widget.onNodesUpdated!(List.from(widget.node.children!));
      }
    }
  }

  // void _addBlockAfterById(String blockId, int newOrder) {
  //   final index = widget.node.children.indexWhere((b) => b.id == blockId);

  //   if (index != -1) {
  //     final newBlock = BlockFactory.create(
  //       parent: widget.node.children.first.parentId,
  //       order: newOrder as double,
  //     );

  //     setState(() {
  //       widget.blocks.insert(newOrder, newBlock);
  //       editorBlocks.insert(
  //         newOrder,
  //         EditorBlock(
  //           newBlock,
  //           onEnter: _addBlockAfter,
  //           onBackSpaceOrDelete: _deleteBlock,
  //           onStyleChanged: () => setState(() {}),
  //         ),
  //       );
  //       focusedBlockIndex = newOrder;
  //     });

  //     if (widget.onBlocksUpdated != null) {
  //       widget.onBlocksUpdated!(List.from(widget.blocks));
  //     }
  //   }
  // }

  void _focusBlockById(String blockId) {
    final index = widget.node.children!.indexWhere((b) => b.id == blockId);

    if (index != -1) {
      setState(() {
        focusedBlockIndex = index;
      });

      // Focus the block if it's a text block
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          FocusScope.of(context).requestFocus((editorBlocks[index]).focusNode);
        }
      });
    }
  }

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
  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: editorBlocks.length,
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
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: TextField(
            controller: editorBlock.controller,
            focusNode: editorBlock.focusNode,
            inputFormatters: [editorBlock.hformatter, editorBlock.formatter],
            cursorColor: Colors.black,
            maxLines: null,
            decoration: const InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
            ),
            style: _resolveTextStyle(editorBlock),
            strutStyle: StrutStyle.fromTextStyle(
              _resolveTextStyle(editorBlock),
            ),
          ),
        );
      },
    );
  }

  /// Add a new image block after the specified block
  // void addImageBlockAfter(EditorBlock editorBlock) {
  //   final index = editorBlocks.indexOf(editorBlock);

  //   if (index == -1) return;

  //   final newOrder = index + 1;
  //   final newBlock = BlockFactory.createImage(
  //     noteId: widget.blocks.first.noteId,
  //     imageUrl: '', // Empty URL, user will pick an image
  //     altText: '',
  //     order: newOrder,
  //   );

  //   setState(() {
  //     widget.blocks.insert(newOrder, newBlock);
  //     editorBlocks.insert(newOrder, _createImageBlockEditor(newBlock));
  //     focusedBlockIndex = newOrder;
  //   });

  //   if (widget.onBlocksUpdated != null) {
  //     widget.onBlocksUpdated!(List.from(widget.blocks));
  //   }
  // }

  /// Add a new image block at the end
  // void addImageBlock() {
  //   final newBlock = BlockFactory.createImage(
  //     noteId: widget.blocks.first.noteId,
  //     imageUrl: '', // Empty URL, user will pick an image
  //     altText: '',
  //     order: widget.blocks.length,
  //   );

  //   setState(() {
  //     widget.blocks.add(newBlock);
  //     editorBlocks.add(_createImageBlockEditor(newBlock));
  //     focusedBlockIndex = widget.blocks.length - 1;
  //   });

  //   if (widget.onBlocksUpdated != null) {
  //     widget.onBlocksUpdated!(List.from(widget.blocks));
  //   }
  // }
}
