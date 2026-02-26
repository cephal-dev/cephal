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
    editorBlocks = widget.blocks.map((block) {
      if (block.isImage) {
        return _createImageBlockEditor(block);
      } else {
        return EditorBlock(
          block,
          onEnter: _addBlockAfter,
          onBackSpaceOrDelete: _deleteBlock,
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
      noteId: domainBlock.noteId,
      order: domainBlock.order + 1,
    );

    widget.blocks.insert(index + 1, newBlock);

    /// Create UI projection
    final newEditorBlock = EditorBlock(
      newBlock,
      onEnter: _addBlockAfter,
      onBackSpaceOrDelete: _deleteBlock,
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
          FocusScope.of(context).requestFocus((editorBlocks[focusedBlockIndex] as EditorBlock).focusNode);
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
        noteId: widget.blocks.first.noteId,
        order: newOrder,
      );
      
      setState(() {
        widget.blocks.insert(newOrder, newBlock);
        editorBlocks.insert(newOrder, EditorBlock(
          newBlock,
          onEnter: _addBlockAfter,
          onBackSpaceOrDelete: _deleteBlock,
        ));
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
            FocusScope.of(context).requestFocus((editorBlocks[index] as EditorBlock).focusNode);
          }
        });
      }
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
              style: TextStyle(color: Colors.black, fontSize: 16, height: 1.4),
              cursorColor: Colors.black,
              maxLines: null,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
              ),
              // TODO the cursor is always very high but it must not
              strutStyle: const StrutStyle(
                forceStrutHeight: true,
                height: 1.6,
                fontSize: 20, // must be >= largest header font
              ),
            ),
          );
        }
        
        return const SizedBox.shrink();
      },
    );
  }

  /// Add a new image block after the specified block
  void addImageBlockAfter(EditorBlock editorBlock) {
    final index = editorBlocks.indexOf(editorBlock);
    
    if (index == -1) return;

    final newOrder = index + 1;
    final newBlock = BlockFactory.createImage(
      noteId: widget.blocks.first.noteId,
      imageUrl: '', // Empty URL, user will pick an image
      altText: '',
      order: newOrder,
    );
    
    setState(() {
      widget.blocks.insert(newOrder, newBlock);
      editorBlocks.insert(newOrder, _createImageBlockEditor(newBlock));
      focusedBlockIndex = newOrder;
    });
    
    if (widget.onBlocksUpdated != null) {
      widget.onBlocksUpdated!(List.from(widget.blocks));
    }
  }

  /// Add a new image block at the end
  void addImageBlock() {
    final newBlock = BlockFactory.createImage(
      noteId: widget.blocks.first.noteId,
      imageUrl: '', // Empty URL, user will pick an image
      altText: '',
      order: widget.blocks.length,
    );
    
    setState(() {
      widget.blocks.add(newBlock);
      editorBlocks.add(_createImageBlockEditor(newBlock));
      focusedBlockIndex = widget.blocks.length - 1;
    });
    
    if (widget.onBlocksUpdated != null) {
      widget.onBlocksUpdated!(List.from(widget.blocks));
    }
  }
}
