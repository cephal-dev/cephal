import 'package:client/editor/editor_block.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/editor/image_block_editor.dart';
import 'package:client/models/block.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:flutter/material.dart';

class RichTextEditor extends StatefulWidget {
  final List<Block> blocks;
  final Function(List<Block>)? onBlocksUpdated;

  const RichTextEditor({super.key, required this.blocks, this.onBlocksUpdated});

  @override
  RichTextEditorState createState() => RichTextEditorState();
}

class RichTextEditorState extends State<RichTextEditor> {
  Color cursorColor = Colors.black;
  TextStyle style = TextStyle(color: Colors.black);
  Color backgroundCursorColor = Colors.blue;

  late HeaderState headerState;

  int focusedBlockIndex = 0;

  late List<dynamic> editorBlocks; // Can be EditorBlock or other block types

  @override
  void initState() {
    super.initState();

    /// Build EditorBlocks from domain blocks
    editorBlocks =
        widget.blocks.map((block) {
          if (block.isImage) {
            return _createImageBlockEditor(block);
          } else {
            return EditorBlock(
              block,
              onEnter: _addBlockAfter,
              onBackSpaceOrDelete: _deleteBlock,
              onStyleChanged: () => setState(() {}),
            );
          }
        }).toList();
  }

  ImageBlockEditor _createImageBlockEditor(Block block) {
    return ImageBlockEditor(
      block: block,
      onBlockUpdated: (updatedBlock) => _updateBlock(updatedBlock),
      onBlockDeleted: (blockToDelete) => _deleteBlockById(blockToDelete.id),
      onAddBlockAfter: (block) => _addBlockAfterById(block.id, block.order + 1),
      onFocus: () => _focusBlockById(block.id),
    );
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

    final domainBlock = editorBlock.block;

    final newBlock = BlockFactory.create(
      parent: domainBlock.parentId,
      order: domainBlock.order + 1,
    );

    widget.blocks.insert(index + 1, newBlock);

    /// Create UI projection
    final newEditorBlock = EditorBlock(
      newBlock,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
      onStyleChanged: () => setState(() {}),
    );

    setState(() {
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
      widget.blocks.removeAt(index);

      editorBlocks.removeAt(index);

      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (editorBlocks[focusedBlockIndex] is EditorBlock) {
          FocusScope.of(context).requestFocus(
            (editorBlocks[focusedBlockIndex] as EditorBlock).focusNode,
          );
        }
      }
    });

    if (widget.onBlocksUpdated != null) {
      widget.onBlocksUpdated!(List.from(widget.blocks));
    }
  }

  void _deleteBlockById(String blockId) {
    final index = widget.blocks.indexWhere((b) => b.id == blockId);

    if (index == -1 || widget.blocks.length == 1) return;

    setState(() {
      widget.blocks.removeAt(index);
      editorBlocks.removeAt(index);

      focusedBlockIndex = (index - 1).clamp(0, editorBlocks.length - 1);
    });

    if (widget.onBlocksUpdated != null) {
      widget.onBlocksUpdated!(List.from(widget.blocks));
    }
  }

  void _updateBlock(Block updatedBlock) {
    final index = widget.blocks.indexWhere((b) => b.id == updatedBlock.id);

    if (index != -1) {
      setState(() {
        widget.blocks[index] = updatedBlock;

        // Update the editor block if it's an image block
        if (updatedBlock.isImage) {
          editorBlocks[index] = _createImageBlockEditor(updatedBlock);
        }
      });

      if (widget.onBlocksUpdated != null) {
        widget.onBlocksUpdated!(List.from(widget.blocks));
      }
    }
  }

  void _addBlockAfterById(String blockId, int newOrder) {
    final index = widget.blocks.indexWhere((b) => b.id == blockId);

    if (index != -1) {
      final newBlock = BlockFactory.create(
        parent: widget.blocks.first.parentId,
        order: newOrder,
      );

      setState(() {
        widget.blocks.insert(newOrder, newBlock);
        editorBlocks.insert(
          newOrder,
          EditorBlock(
            newBlock,
            onEnter: _addBlockAfter,
            onBackSpaceOrDelete: _deleteBlock,
            onStyleChanged: () => setState(() {}),
          ),
        );
        focusedBlockIndex = newOrder;
      });

      if (widget.onBlocksUpdated != null) {
        widget.onBlocksUpdated!(List.from(widget.blocks));
      }
    }
  }

  void _focusBlockById(String blockId) {
    final index = widget.blocks.indexWhere((b) => b.id == blockId);

    if (index != -1) {
      setState(() {
        focusedBlockIndex = index;
      });

      // Focus the block if it's a text block
      if (editorBlocks[index] is EditorBlock) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            FocusScope.of(
              context,
            ).requestFocus((editorBlocks[index] as EditorBlock).focusNode);
          }
        });
      }
    }
  }

  TextStyle _resolveTextStyle(EditorBlock editorBlock) {
    final textTheme = Theme.of(context).textTheme;
    switch (editorBlock.block.type) {
      case BlockType.heading1:
        return textTheme.headlineLarge!;
      case BlockType.heading2:
        return textTheme.headlineMedium!;
      case BlockType.heading3:
        return textTheme.headlineSmall!;
      default:
        return textTheme.bodyLarge!;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: editorBlocks.length,
      itemBuilder: (context, index) {
        final editorBlock = editorBlocks[index];

        if (editorBlock is ImageBlockEditor) {
          return editorBlock;
        } else if (editorBlock is EditorBlock) {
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
        }
        return const SizedBox.shrink();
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
