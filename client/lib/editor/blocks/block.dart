import 'package:Cephal/l10n/app_localizations.dart';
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
        message: AppLocalizations.of(context).referencedInBlocks(count),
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
    return _withRemoveButton(
      editorBlock,
      buildDocument(editorBlock, context),
      context,
    );
  }

  if (editorBlock.node.type == BlockType.image) {
    return _withRemoveButton(
      editorBlock,
      buildImage(editorBlock, context),
      context,
    );
  }

  final type = editorBlock.node.type;
  if (type == BlockType.listItem || type == BlockType.numberedItem) {
    return _listItem(editorBlock, context);
  }
  final Widget marker;
  if (type == BlockType.todoItem || type == BlockType.todoDone) {
    marker = SizedBox(
      width: 24,
      height: 24,
      child: Checkbox(
        key: ValueKey('todo-${editorBlock.node.id}'),
        value: type == BlockType.todoDone,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onChanged: (_) => editorBlock.toggleDone(),
      ),
    );
  } else {
    marker = const SizedBox.shrink();
  }

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: _gutter, child: marker),
      Expanded(child: buildTextField(editorBlock, context)),
    ],
  );
}

/// The left margin of every text block: paragraph text starts after it.
const _gutter = 24.0;

/// How far the text of a list item is indented after its bullet or number:
/// the same for both, so a numbered list lines up with a bulleted one.
const _listIndent = 30.0;

/// A bulleted or numbered item: the bullet or number starts where the text
/// of a paragraph starts, and the item's text is indented after it. The
/// marker has the text's style and line height, so it sits on the first
/// line of the text.
Widget _listItem(EditorBlock editorBlock, BuildContext context) {
  final numbered = editorBlock.node.type == BlockType.numberedItem;
  final style = textStyleOf(editorBlock, context);
  final marker = Text(
    numbered ? '${editorBlock.listNumber}.' : '•',
    key: ValueKey('list-marker-${editorBlock.node.id}'),
    style: style.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    softWrap: false,
    overflow: TextOverflow.visible,
  );
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(width: _gutter),
      SizedBox(width: _listIndent, child: marker),
      Expanded(child: buildTextField(editorBlock, context)),
    ],
  );
}

/// An image or a PDF cannot be selected like text, so it gets a cross to be
/// removed from the note.
Widget _withRemoveButton(
  EditorBlock editorBlock,
  Widget media,
  BuildContext context,
) {
  if (editorBlock.onRemove == null) return media;
  return Stack(
    children: [
      media,
      Positioned(
        top: 2,
        right: 2,
        child: IconButton(
          icon: const Icon(Icons.close, size: 16),
          tooltip: AppLocalizations.of(context).remove,
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(
            backgroundColor: Colors.black45,
            foregroundColor: Colors.white,
          ),
          onPressed: () => editorBlock.onRemove!(editorBlock),
        ),
      ),
    ],
  );
}
