import 'package:Cephal/editor/blocks/audio.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/blocks/bookmark.dart';
import 'package:Cephal/editor/blocks/document.dart';
import 'package:Cephal/editor/blocks/file.dart';
import 'package:Cephal/editor/blocks/image.dart';
import 'package:Cephal/editor/blocks/query.dart';
import 'package:Cephal/editor/blocks/secret.dart';
import 'package:Cephal/editor/blocks/table.dart';
import 'package:Cephal/editor/blocks/text.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/todo_view.dart';
import 'package:Cephal/editor/widgets/transclusion_card.dart';
import 'package:Cephal/editor/widgets/image_text_row.dart';
import 'package:Cephal/editor/widgets/resizable_image.dart';
import 'package:Cephal/editor/widgets/transcribe_row.dart';
import 'package:Cephal/models/block.dart';

import 'package:material_ui/material_ui.dart';

/// How many levels of nesting are drawn: deeper blocks keep the indent of
/// this level, so text never gets too narrow on a phone (FR-3.28).
const maxDrawnDepth = 8;

Widget buildBlock(EditorBlock editorBlock, BuildContext context) {
  final block = _withFold(editorBlock, context);
  final depth = editorBlock.drawDepth.clamp(0, maxDrawnDepth);
  if (depth == 0) return block;
  // A nested block starts where the text of its parent starts (FR-3.28).
  return Padding(
    key: ValueKey('nested-${editorBlock.node.id}'),
    padding: EdgeInsetsDirectional.only(start: depth * _listIndent),
    child: block,
  );
}

/// The fold arrow in the gutter of a block that has something to fold, and
/// after a folded one how many blocks it hides (FR-3.29).
Widget _withFold(EditorBlock editorBlock, BuildContext context) {
  final block = _withReferenceCount(editorBlock, context);
  if (editorBlock.node.type.holdsDerivedText) {
    return _withDerivedText(editorBlock, block, context);
  }
  if (!editorBlock.foldable) return block;
  final scheme = Theme.of(context).colorScheme;
  final l10n = AppLocalizations.of(context);
  final folded = editorBlock.folded;
  final arrow = SizedBox(
    width: _gutter,
    height: _lineHeight(editorBlock, context),
    child: InkWell(
      key: ValueKey('fold-${editorBlock.node.id}'),
      borderRadius: BorderRadius.circular(4),
      onTap: editorBlock.onToggleFold,
      child: Tooltip(
        message: folded ? l10n.blockUnfold : l10n.blockFold,
        child: Icon(
          folded ? Icons.chevron_right : Icons.expand_more,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
      ),
    ),
  );
  return Stack(
    children: [
      if (folded && editorBlock.hiddenCount > 0)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: block),
            Padding(
              padding: const EdgeInsets.only(left: 6, top: 2),
              child: Container(
                key: ValueKey('fold-count-${editorBlock.node.id}'),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '+${editorBlock.hiddenCount}',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ],
        )
      else
        block,
      PositionedDirectional(start: 0, top: 0, child: arrow),
    ],
  );
}

/// Under a recording, a link or an image, the text that comes from it
/// (derived text design §3): a labeled row, easier to find and to tap than
/// the fold arrow, that shows or hides its transcript, its page's text or the
/// text read in it; when there is no text yet, a row that adds it.
Widget _withDerivedText(
  EditorBlock editorBlock,
  Widget block,
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);
  final scheme = Theme.of(context).colorScheme;
  final id = editorBlock.node.id;
  final type = editorBlock.node.type;
  final isLink = type == BlockType.webbookmark;
  final Widget row;
  if (editorBlock.foldable) {
    final folded = editorBlock.folded;
    final label = switch (type) {
      BlockType.webbookmark => l10n.derivedPageText,
      BlockType.image => l10n.derivedImageText,
      _ => l10n.derivedTranscript,
    };
    row = TextButton.icon(
      key: ValueKey('derived-$id'),
      onPressed: editorBlock.onToggleFold,
      icon: Icon(folded ? Icons.chevron_right : Icons.expand_more, size: 18),
      label: Text(
        folded && editorBlock.hiddenCount > 0
            ? '$label · ${editorBlock.hiddenCount}'
            : label,
      ),
      style: _derivedStyle(scheme),
    );
  } else if (isLink &&
      editorBlock.onCapturePage != null &&
      (editorBlock.node.blockContent.content ?? '').trim().isNotEmpty) {
    row = TextButton.icon(
      key: ValueKey('page-text-$id'),
      onPressed: () => editorBlock.onCapturePage!(editorBlock),
      icon: const Icon(Icons.article_outlined, size: 18),
      label: Text(l10n.pageTextAdd),
      style: _derivedStyle(scheme),
    );
  } else if (type == BlockType.image && editorBlock.onInsertText != null) {
    row = ImageTextRow(
      key: ValueKey('image-text-row-$id'),
      blockId: id,
      onAdd: () => editorBlock.onInsertText!(editorBlock),
      style: _derivedStyle(scheme),
    );
  } else if (type == BlockType.audio &&
      editorBlock.onTranscribe != null &&
      (editorBlock.lacksText?.call(editorBlock) ?? false)) {
    row = TranscribeRow(
      blockId: id,
      reference: editorBlock.node.blockContent.content ?? '',
      onTranscribe: () => editorBlock.onTranscribe!(editorBlock),
      style: _derivedStyle(scheme),
    );
  } else {
    return block;
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      block,
      Padding(
        padding: const EdgeInsetsDirectional.only(start: _gutter),
        child: row,
      ),
    ],
  );
}

ButtonStyle _derivedStyle(ColorScheme scheme) => TextButton.styleFrom(
  foregroundColor: scheme.onSurfaceVariant,
  visualDensity: VisualDensity.compact,
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

/// The height of one line of the block's text, to set a marker on it.
double _lineHeight(EditorBlock editorBlock, BuildContext context) {
  final style = textStyleOf(editorBlock, context);
  return (TextPainter(
    text: TextSpan(text: 'X', style: style),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout()).height;
}

/// After a block that holds dictations (FR-9.7), a microphone that shows
/// or hides their recordings.
Widget _withRecordings(EditorBlock editorBlock, BuildContext context) {
  final body = _buildBody(editorBlock, context);
  if (editorBlock.recordings == 0) return body;
  final scheme = Theme.of(context).colorScheme;
  final l10n = AppLocalizations.of(context);
  final shown = editorBlock.recordingsShown;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: body),
      SizedBox(
        height: _lineHeight(editorBlock, context),
        child: IconButton(
          key: ValueKey('recordings-${editorBlock.node.id}'),
          tooltip: shown ? l10n.dictationHide : l10n.dictationShow,
          onPressed: editorBlock.onToggleRecordings,
          padding: EdgeInsets.zero,
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          constraints: const BoxConstraints.tightFor(width: 28),
          icon: Icon(
            shown ? Icons.mic : Icons.mic_none,
            size: 16,
            color: shown ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );
}

Widget _withReferenceCount(EditorBlock editorBlock, BuildContext context) {
  final body = _withRecordings(editorBlock, context);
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
  if (editorBlock.node.type == BlockType.todoList) {
    return _todoListBar(editorBlock, context);
  }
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

  if (editorBlock.node.type == BlockType.file) {
    return buildFile(editorBlock, context);
  }

  if (editorBlock.node.type == BlockType.audio) {
    final remove = editorBlock.onRemove;
    return AudioCard(
      key: ValueKey('audio-${editorBlock.node.id}'),
      reference: editorBlock.node.blockContent.content ?? '',
      onRemove: remove == null ? null : () => remove(editorBlock),
    );
  }

  if (editorBlock.node.type.isSecret) {
    final remove = editorBlock.onRemove;
    return SecretCard(
      key: ValueKey('secret-${editorBlock.node.id}'),
      item: editorBlock.node.blockContent.content ?? '',
      onRemove: remove == null ? null : () => remove(editorBlock),
    );
  }

  if (editorBlock.node.type == BlockType.query) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: _gutter),
        Expanded(
          child: QueryBlockView(
            key: ValueKey('query-${editorBlock.node.id}'),
            editorBlock: editorBlock,
            field: buildTextField(editorBlock, context),
          ),
        ),
      ],
    );
  }

  if (editorBlock.node.type == BlockType.table) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: _gutter),
        Expanded(
          child: TableBlockView(
            key: ValueKey('table-${editorBlock.node.id}'),
            editorBlock: editorBlock,
          ),
        ),
      ],
    );
  }

  if (editorBlock.node.type == BlockType.image) {
    final remove = editorBlock.onRemove;
    final resize = editorBlock.onImageWidth;
    return ResizableImage(
      key: ValueKey('image-${editorBlock.node.id}'),
      percent: editorBlock.imageWidthOf?.call(editorBlock),
      onPercent:
          resize == null ? null : (percent) => resize(editorBlock, percent),
      onRemove: remove == null ? null : () => remove(editorBlock),
      child: buildImage(editorBlock, context),
    );
  }

  final type = editorBlock.node.type;
  if (type == BlockType.listItem || type == BlockType.numberedItem) {
    return _listItem(editorBlock, context);
  }
  if (type == BlockType.todoItem || type == BlockType.todoDone) {
    return _todoItem(editorBlock, context);
  }

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(width: _gutter),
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

/// A to-do: the box starts where the text of a paragraph starts and is
/// centred on the first line of the text, which is indented like a list
/// item's.
Widget _todoItem(EditorBlock editorBlock, BuildContext context) {
  final style = textStyleOf(editorBlock, context);
  final lineHeight = (TextPainter(
    text: TextSpan(text: 'X', style: style),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout()).height;
  final box = SizedBox(
    width: _checkboxSize,
    height: _checkboxSize,
    child: Checkbox(
      key: ValueKey('todo-${editorBlock.node.id}'),
      value: editorBlock.node.type == BlockType.todoDone,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onChanged: (_) => editorBlock.toggleDone(),
    ),
  );
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(width: _gutter),
      SizedBox(
        width: _listIndent,
        height: lineHeight,
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: 0,
          maxHeight: _checkboxSize,
          // The drawn square is narrower than the widget: its left edge, not
          // the widget's, lines up with paragraph text.
          child: Transform.translate(
            offset: const Offset(-(_checkboxSize - _checkboxSquare) / 2, 0),
            child: box,
          ),
        ),
      ),
      Expanded(child: buildTextField(editorBlock, context)),
    ],
  );
}

/// The thin bar above a list of to-dos (FR-3.32): its filter button, shown
/// while the mouse is over the list or the caret in it, and always while a
/// filter is on; then how many ticked items are hidden.
Widget _todoListBar(EditorBlock editorBlock, BuildContext context) {
  final info = editorBlock.listInfo;
  final id = editorBlock.node.id;
  if (info == null) return const SizedBox(height: _todoBarHeight);
  final scheme = Theme.of(context).colorScheme;
  final l10n = AppLocalizations.of(context);
  final view = info.view;
  return ListenableBuilder(
    listenable: Listenable.merge([info.hovered, info.caret]),
    builder: (context, _) {
      final shown =
          view.filters || info.hovered.value == id || info.caret.value == id;
      return SizedBox(
        height: _todoBarHeight,
        child: Row(
          children: [
            const SizedBox(width: _gutter - 4),
            Visibility(
              visible: shown,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: PopupMenuButton<TodoView>(
                key: ValueKey('todo-view-$id'),
                tooltip: l10n.todoViewTooltip,
                padding: EdgeInsets.zero,
                iconSize: 16,
                style: IconButton.styleFrom(
                  minimumSize: const Size(_todoBarHeight, _todoBarHeight),
                  maximumSize: const Size(_todoBarHeight, _todoBarHeight),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  view.hideDone ? Icons.filter_list_off : Icons.checklist,
                  color: view.filters ? scheme.primary : scheme.outline,
                ),
                onSelected: info.onChanged,
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    key: ValueKey('todo-hide-done-$id'),
                    checked: view.hideDone,
                    value: view.copyWith(hideDone: !view.hideDone),
                    child: Text(l10n.todoHideDone(info.done)),
                  ),
                  CheckedPopupMenuItem(
                    key: ValueKey('todo-done-last-$id'),
                    checked: view.doneLast,
                    value: view.copyWith(doneLast: !view.doneLast),
                    child: Text(l10n.todoDoneLast),
                  ),
                ],
              ),
            ),
            if (view.hideDone && info.hidden > 0)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  l10n.todoHiddenCount(info.hidden),
                  key: ValueKey('todo-hidden-$id'),
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.outline),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Thin, so that a list does not look like it starts with an empty line.
const _todoBarHeight = 18.0;

/// The checkbox widget, and the square Material draws in its middle.
const _checkboxSize = 24.0;
const _checkboxSquare = 18.0;

/// A PDF cannot be selected like text, so it gets a cross to be removed from
/// the note, and a button that puts its text in the note. An image has its
/// own ([ResizableImage]), and a row under it for its text
/// ([_withDerivedText]).
Widget _withRemoveButton(
  EditorBlock editorBlock,
  Widget media,
  BuildContext context,
) {
  final insertText =
      editorBlock.node.type.holdsDerivedText ? null : editorBlock.onInsertText;
  if (editorBlock.onRemove == null && insertText == null) return media;
  final l10n = AppLocalizations.of(context);
  final style = IconButton.styleFrom(
    backgroundColor: Colors.black45,
    foregroundColor: Colors.white,
  );
  return Stack(
    children: [
      media,
      if (insertText != null)
        Positioned(
          top: 2,
          right: editorBlock.onRemove == null ? 2 : 40,
          child: IconButton(
            key: const ValueKey('media-insert-text'),
            icon: const Icon(Icons.notes, size: 16),
            tooltip: l10n.mediaInsertText,
            visualDensity: VisualDensity.compact,
            style: style,
            onPressed: () => insertText(editorBlock),
          ),
        ),
      if (editorBlock.onRemove != null)
        Positioned(
          top: 2,
          right: 2,
          child: IconButton(
            icon: const Icon(Icons.close, size: 16),
            tooltip: l10n.remove,
            visualDensity: VisualDensity.compact,
            style: style,
            onPressed: () => editorBlock.onRemove!(editorBlock),
          ),
        ),
    ],
  );
}
