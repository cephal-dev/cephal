import 'package:Cephal/editor/blocks/bookmark.dart';
import 'package:Cephal/editor/blocks/document.dart';
import 'package:Cephal/editor/blocks/image.dart';
import 'package:Cephal/editor/blocks/text.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';

Widget buildBlock(EditorBlock editorBlock, BuildContext context) {
  if (editorBlock.node.type == BlockType.webbookmark) {
    return buildBookmark(editorBlock, context);
  }

  if (editorBlock.node.type == BlockType.document) {
    return buildDocument(editorBlock, context);
  }

  if (editorBlock.node.type == BlockType.image) {
    return buildImage(editorBlock, context);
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
      Expanded(child: buildTextField(editorBlock, context)),
    ],
  );
}
