import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/widgets/field_handles.dart';
import 'package:Cephal/editor/widgets/range_highlight.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/utils/inline_styles.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

bool get _isDesktop => switch (defaultTargetPlatform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  _ => false,
};

String? _textFieldHintText(EditorBlock editorBlock, BuildContext context) {
  switch (editorBlock.node.type) {
    case BlockType.heading1:
      return AppLocalizations.of(context).heading1;
    case BlockType.heading2:
      return AppLocalizations.of(context).heading2;
    case BlockType.heading3:
      return AppLocalizations.of(context).heading3;
    case BlockType.query:
      return AppLocalizations.of(context).queryHint;
    default:
      return null;
  }
}

/// The text style of [editorBlock]'s field, for what sits beside it (the
/// bullet or number of a list item).
TextStyle textStyleOf(EditorBlock editorBlock, BuildContext context) =>
    _resolveTextStyle(editorBlock, context);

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
    case BlockType.query:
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
    selectionControls: fieldHandlesOf(editorBlock, context),
    // Code is typed as is: none of the shortcuts below apply to it, only
    // the Backspace of an empty block on iOS.
    inputFormatters:
        editorBlock.isCode
            ? [editorBlock.rangeFormatter, editorBlock.emptyBackspaceFormatter]
            : [
              editorBlock.rangeFormatter,
              editorBlock.emptyBackspaceFormatter,
              editorBlock.pasteFormatter,
              editorBlock.atomFormatter,
              editorBlock.hformatter,
              editorBlock.lformatter,
              editorBlock.kformatter,
              editorBlock.formatter,
            ],
    maxLines: null,
    contextMenuBuilder: (context, state) {
      // Over several blocks, the menu is about all that is selected (FR-3.34).
      if (editorBlock.inRange?.call() ?? false) {
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: state.contextMenuAnchors,
          buttonItems: editorBlock.rangeMenu?.call() ?? const [],
        );
      }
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
      // Shift+click ends a selection here, it does not follow a link.
      if (editorBlock.inRange?.call() ?? false) return;
      // After a tap the controller selection is already updated.
      final offset = editorBlock.selection.baseOffset;
      if (offset < 0) return;
      final title = editorBlock.controller.linkTitleAtOffset(offset);
      if (title != null) {
        editorBlock.onLinkTapped?.call(title);
        return;
      }
      // A named link (FR-3.26) opens in the browser: on a tap on a phone,
      // with Ctrl/Cmd+click on desktop, where a plain click places the caret
      // to edit it.
      final url = InlineStyles.linkAt(editorBlock.text, offset);
      if (url == null) return;
      final keyboard = HardwareKeyboard.instance;
      if (_isDesktop && !keyboard.isControlPressed && !keyboard.isMetaPressed) {
        return;
      }
      final uri = Uri.tryParse(url);
      if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
    },
  );

  // The field always sits under the same widgets: changing the tree when the
  // type changes (typing `> `) would remount it and lose the focus.
  final scheme = Theme.of(context).colorScheme;
  final type = editorBlock.node.type;
  final isQuote = type == BlockType.quote;
  final isCode = type.isVerbatim;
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
      // A link previews its note when the pointer rests on it (FR-5.16).
      child: MouseRegion(
        onHover:
            (event) =>
                editorBlock.onPointerHover?.call(editorBlock, event.position),
        onExit: (_) => editorBlock.onPointerExit?.call(editorBlock),
        child: RangeHighlight(block: editorBlock, child: field),
      ),
    ),
  );
}
