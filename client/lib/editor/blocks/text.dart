import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';

String? _textFieldHintText(EditorBlock editorBlock, BuildContext context) {
  switch (editorBlock.node.type) {
    case BlockType.heading1:
      return AppLocalizations.of(context).heading1;
    case BlockType.heading2:
      return AppLocalizations.of(context).heading2;
    case BlockType.heading3:
      return AppLocalizations.of(context).heading3;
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
    case BlockType.code:
      return (textTheme.bodyMedium ?? const TextStyle(fontSize: 14)).copyWith(
        fontFamily: 'monospace',
        fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier'],
      );
    case BlockType.quote:
      return (textTheme.bodyLarge ?? const TextStyle(fontSize: 16)).copyWith(
        fontStyle: FontStyle.italic,
      );
    case BlockType.todoDone:
      // Done: struck through and dimmed.
      return (textTheme.bodyLarge ?? const TextStyle(fontSize: 16)).copyWith(
        decoration: TextDecoration.lineThrough,
        color: Theme.of(context).colorScheme.outline,
      );
    default:
      return textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
  }
}

Widget buildTextField(EditorBlock editorBlock, BuildContext context) {
  final hintText = _textFieldHintText(editorBlock, context);
  final field = TextField(
    controller: editorBlock.controller,
    focusNode: editorBlock.focusNode,
    // Code is typed as is: none of the shortcuts below apply to it.
    inputFormatters:
        editorBlock.isCode
            ? const []
            : [
              editorBlock.pasteFormatter,
              editorBlock.atomFormatter,
              editorBlock.hformatter,
              editorBlock.lformatter,
              editorBlock.kformatter,
              editorBlock.formatter,
            ],
    maxLines: null,
    contextMenuBuilder: (context, state) {
      final extra = editorBlock.onContextMenuItems?.call(editorBlock) ?? [];
      return AdaptiveTextSelectionToolbar.buttonItems(
        anchors: state.contextMenuAnchors,
        buttonItems: [...state.contextMenuButtonItems, ...extra],
      );
    },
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
      if (editorBlock.isCode) return;
      // After a tap the controller selection is already updated.
      final offset = editorBlock.controller.selection.baseOffset;
      if (offset < 0) return;
      final title = editorBlock.controller.linkTitleAtOffset(offset);
      if (title != null) editorBlock.onLinkTapped?.call(title);
    },
  );

  // The field always sits under the same widgets: changing the tree when the
  // type changes (typing `> `) would remount it and lose the focus.
  final scheme = Theme.of(context).colorScheme;
  final type = editorBlock.node.type;
  final isQuote = type == BlockType.quote;
  final isCode = type == BlockType.code;
  return DecoratedBox(
    decoration: BoxDecoration(
      color: isCode ? scheme.surfaceContainerHighest : null,
      borderRadius: isCode ? BorderRadius.circular(6) : null,
      border:
          isQuote
              ? Border(left: BorderSide(color: scheme.outline, width: 3))
              : null,
    ),
    child: Padding(
      padding:
          isCode
              ? const EdgeInsets.all(10)
              : isQuote
              ? const EdgeInsets.only(left: 12)
              : EdgeInsets.zero,
      child: field,
    ),
  );
}
