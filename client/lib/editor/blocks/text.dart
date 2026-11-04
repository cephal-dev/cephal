import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';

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

TextStyle _resolveTextStyle(EditorBlock editorBlock, BuildContext context) {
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

Widget buildTextField(EditorBlock editorBlock, BuildContext context) {
  final hintText = _textFieldHintText(editorBlock);
  return TextField(
    controller: editorBlock.controller,
    focusNode: editorBlock.focusNode,
    inputFormatters: [
      editorBlock.atomFormatter,
      editorBlock.hformatter,
      editorBlock.lformatter,
      editorBlock.formatter,
    ],
    maxLines: null,
    decoration: InputDecoration(
      border: InputBorder.none,
      isCollapsed: true,
      contentPadding: EdgeInsets.zero,
      hintText: hintText,
    ),
    style: _resolveTextStyle(editorBlock, context),
    strutStyle: StrutStyle.fromTextStyle(
      _resolveTextStyle(editorBlock, context),
    ),
    onTap: () {
      // After a tap the controller selection is already updated.
      final offset = editorBlock.controller.selection.baseOffset;
      if (offset < 0) return;
      final title = editorBlock.controller.linkTitleAtOffset(offset);
      if (title != null) editorBlock.onLinkTapped?.call(title);
    },
  );
}
