import 'package:client/editor/editor_block.dart';
import 'package:flutter/material.dart';

Widget buildImage(EditorBlock editorBlock, BuildContext context) {
  return Image.network(editorBlock.node.blockContent.content!);
}