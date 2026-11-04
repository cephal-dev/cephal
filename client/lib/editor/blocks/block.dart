import 'package:Cephal/editor/blocks/bookmark.dart';
import 'package:Cephal/editor/blocks/document.dart';
import 'package:Cephal/editor/blocks/image.dart';
import 'package:Cephal/editor/blocks/text.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/widgets/transclusion_card.dart';
import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';

Widget buildBlock(EditorBlock editorBlock, BuildContext context) {
  final body = _buildBody(editorBlock, context);
  if (editorBlock.referenceCount == 0) return body;

  // FR-5.13: how many blocks reference this one, tap to see them.
  final count = editorBlock.referenceCount;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: body),
      Tooltip(
        message: 'Referenced in $count ${count == 1 ? 'block' : 'blocks'}',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => editorBlock.onShowReferences?.call(editorBlock),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.link,
                  size: 14,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                const SizedBox(width: 2),
                Text('$count', style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

Widget _buildBody(EditorBlock editorBlock, BuildContext context) {
  if (editorBlock.referenceId != null) {
    return TransclusionCard(
      key: ValueKey('transclusion-${editorBlock.node.id}'),
      host: editorBlock,
    );
  }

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
