import 'package:client/editor/editor_block.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/models/block.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:flutter/material.dart';

class RichTextEditor extends StatefulWidget {
  final List<Block> blocks;
  const RichTextEditor({super.key, required this.blocks});

  @override
  RichTextEditorState createState() => RichTextEditorState();
}

class RichTextEditorState extends State<RichTextEditor> {
  Color cursorColor = Colors.black;
  TextStyle style = TextStyle(color: Colors.black);
  Color backgroundCursorColor = Colors.blue;

  late HeaderState headerState;

  int focusedBlockIndex = 0;

  late List<EditorBlock> editorBlocks;

  @override
  void initState() {
    super.initState();

    /// Build EditorBlocks from domain blocks
    editorBlocks =
        widget.blocks.map((block) {
          return EditorBlock(
            block,
            onEnter: _addBlockAfter,
            onBackSpaceOrDelete: _deleteBlock,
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
        FocusScope.of(
          context,
        ).requestFocus(editorBlocks[focusedBlockIndex].focusNode);
      }
    });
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
            focusedBlockIndex = index;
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
      },
    );
  }
}
