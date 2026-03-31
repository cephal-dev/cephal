import 'package:client/editor/editor_block.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';

Widget buildDocument(EditorBlock editorBlock, BuildContext context) {

  return PDFView(
    filePath: editorBlock.node.blockContent.content,
  ); 
}