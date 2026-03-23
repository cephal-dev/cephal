import 'package:client/editor/editor_block.dart';
import 'package:flutter/material.dart';

Widget buildImageBlock(EditorBlock editorBlock) {
  return Image.network(editorBlock.node.blockContent.content!);
}