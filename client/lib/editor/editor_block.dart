// Block used in the editor for multiple paragraphs
import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/formatters/atom_delete.dart';
import 'package:Cephal/editor/formatters/enterkey.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/list.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A block that can be edited in the rich text editor.
class EditorBlock {
  // The domain block node (source of truth)
  final BlockNode node;

  late CustomTextController controller;
  late FocusNode focusNode;
  late HeaderState headerState;
  late ListState listState;
  late EnterKeyFormatter formatter;
  late HFormatter hformatter;
  late ListFormatter lformatter;
  final AtomDeleteFormatter atomFormatter = AtomDeleteFormatter();

  /// Used to position the [[ autocomplete overlay relative to this block.
  final LayerLink layerLink = LayerLink();

  /// Whether the cursor is currently inside an open [[ ... trigger.
  bool _inLinkSearch = false;

  /// Whether the cursor is currently right after an open `#tag`.
  bool _inTagSearch = false;

  // ---------------------------------------------------------------------------
  // Callbacks
  // ---------------------------------------------------------------------------

  /// Called when [[ is typed and the cursor is inside the open bracket pair.
  /// [partialQuery] is the text after [[, [bracketOffset] is index of '[' in text.
  final void Function(EditorBlock self, String partialQuery, int bracketOffset)?
  onLinkSearchStarted;

  /// Called when the [[ trigger is no longer active for this block.
  final void Function(EditorBlock self)? onLinkSearchEnded;

  /// Called when the user taps a [[Note Title]] rendered link.
  final Future<void> Function(String noteTitle)? onLinkTapped;

  /// Called when the cursor is right after `#partial`; [hashOffset] is the
  /// index of the `#` in the text.
  final void Function(EditorBlock self, String partialTag, int hashOffset)?
  onTagSearchStarted;

  /// Called when the `#` trigger is no longer active for this block.
  final void Function(EditorBlock self)? onTagSearchEnded;

  /// Whether this block is the note title (first block of the note).
  final bool Function()? isTitle;

  /// Called whenever the text of this block changes (used for autosave).
  final VoidCallback? onContentChanged;

  late final void Function(EditorBlock) onBackSpaceOrDelete;

  EditorBlock(
    this.node, {
    required void Function(EditorBlock, String textAfterCursor) onEnter,
    required void Function(EditorBlock) onBackSpaceOrDelete,
    required void Function(EditorBlock) onMerge,
    required VoidCallback onStyleChanged,
    required void Function(EditorBlock) onBecameBookmark,
    this.onLinkSearchStarted,
    this.onLinkSearchEnded,
    this.onLinkTapped,
    this.onContentChanged,
    this.onTagSearchStarted,
    this.onTagSearchEnded,
    this.isTitle,
    required void Function(EditorBlock, int, int) onArrowChange,
  }) {
    this.onBackSpaceOrDelete = onBackSpaceOrDelete;

    bool isUrl(String text) {
      final uri = Uri.tryParse(text.trim());
      return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    }

    headerState = HeaderState();
    listState = ListState();
    _syncHeaderStateFromBlock();
    _syncListStateFromBlock();

    controller = CustomTextController(headerState);
    controller.text = node.blockContent.content ?? '';

    controller.addListener(() {
      final text = controller.text;
      final trimmed = text.trim();

      if (node.blockContent.content != text) {
        node.blockContent.content = text;
        node.blockContent.updatedAt = DateTime.now();
        onContentChanged?.call();
      }

      if (isUrl(trimmed)) {
        if (node.type != BlockType.webbookmark) {
          node.type = BlockType.webbookmark;
          node.updatedAt = DateTime.now();
          onStyleChanged();
          onBecameBookmark(this);
        }
      } else {
        if (node.type == BlockType.webbookmark) {
          node.type = BlockType.paragraph;
          node.updatedAt = DateTime.now();
          onStyleChanged();
        }
      }

      // Detect [[ autocomplete trigger.
      final cursorPos = controller.selection.baseOffset;
      bool foundLink = false;
      if (cursorPos >= 2) {
        final beforeCursor = text.substring(0, cursorPos);
        final lastOpen = beforeCursor.lastIndexOf('[[');
        if (lastOpen != -1) {
          final afterOpen = beforeCursor.substring(lastOpen + 2);
          if (!afterOpen.contains(']]') && !afterOpen.contains('\n')) {
            onLinkSearchStarted?.call(this, afterOpen, lastOpen);
            foundLink = true;
          }
        }
      }
      if (!foundLink && _inLinkSearch) {
        onLinkSearchEnded?.call(this);
      }
      _inLinkSearch = foundLink;

      // Detect the `#` tag autocomplete trigger.
      var openTag =
          foundLink ? null : BlockParser.openTagBefore(text, cursorPos);
      // A lone `#`, `##`... at the start of a block is a heading being typed.
      if (openTag != null &&
          openTag.value.isEmpty &&
          RegExp(r'^#*$').hasMatch(text.substring(0, openTag.start))) {
        openTag = null;
      }
      if (openTag != null) {
        onTagSearchStarted?.call(this, openTag.value, openTag.start);
      } else if (_inTagSearch) {
        onTagSearchEnded?.call(this);
      }
      _inTagSearch = openTag != null;
    });

    focusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }

        if (event.logicalKey == LogicalKeyboardKey.backspace ||
            event.logicalKey == LogicalKeyboardKey.delete) {
          final text = controller.text;
          final selection = controller.selection;

          final isEmpty = text.isEmpty;
          final isCursorAtStart =
              selection.isCollapsed && selection.baseOffset == 0;

          if (isEmpty && isCursorAtStart) {
            onBackSpaceOrDelete(this);
            return KeyEventResult.handled;
          }

          if (!isEmpty &&
              isCursorAtStart &&
              event.logicalKey == LogicalKeyboardKey.backspace) {
            onMerge(this);
            return KeyEventResult.handled;
          }
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          final selection = controller.selection;
          onArrowChange(this, -1, selection.baseOffset);
          return KeyEventResult.handled;
        }

        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          final selection = controller.selection;
          onArrowChange(this, 1, selection.baseOffset);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          final offset = controller.selection.baseOffset.clamp(
            0,
            controller.text.length,
          );
          final text = controller.text;
          final textBefore = text.substring(0, offset);
          final textAfter = text.substring(offset);
          this.node.blockContent.content = textBefore;
          controller.value = TextEditingValue(
            text: textBefore,
            selection: TextSelection.collapsed(offset: textBefore.length),
          );
          onEnter(this, textAfter);
          return KeyEventResult.handled;
        }

        return KeyEventResult.ignored;
      },
    );

    formatter = EnterKeyFormatter(
      onEnter: (before, after) {
        this.node.blockContent.content = before;
        onEnter(this, after);
      },
    );
    hformatter = HFormatter(
      headerState,
      keepLevelWhenEmpty: () => isTitle?.call() ?? false,
    );
    lformatter = ListFormatter(listState);

    headerState.addListener(() {
      final newType = _blockTypeFromStates();
      if (node.type != newType) {
        node.type = newType;
        node.updatedAt = DateTime.now();
        onStyleChanged();
      }
    });

    listState.addListener(() {
      final newType = _blockTypeFromStates();
      if (node.type != newType) {
        node.type = newType;
        node.updatedAt = DateTime.now();
        onStyleChanged();
      }
    });
  }

  void merge(EditorBlock editorBlock) {
    final previousLength = controller.text.length;
    node.merge(editorBlock.node);
    controller.value = TextEditingValue(
      text: node.blockContent.content ?? '',
      selection: TextSelection.collapsed(offset: previousLength),
    );
  }

  // ---------------------------------------------------------------------------
  // Link insertion
  // ---------------------------------------------------------------------------

  /// Replaces `[[<partial>` (starting at [bracketOffset]) up to the cursor
  /// with `[[noteTitle]]` and moves the cursor to just after `]]`.
  void insertLink(String noteTitle, int bracketOffset) {
    final text = controller.text;
    final cursor = controller.selection.baseOffset;
    final before = text.substring(0, bracketOffset);
    final after = cursor < text.length ? text.substring(cursor) : '';
    final inserted = '[[$noteTitle]]';
    controller.value = TextEditingValue(
      text: before + inserted + after,
      selection: TextSelection.collapsed(
        offset: before.length + inserted.length,
      ),
    );
    _inLinkSearch = false;
  }

  /// Replaces `#<partial>` (starting at [hashOffset]) up to the cursor with
  /// `#tag ` and moves the cursor after the trailing space.
  void insertTag(String tag, int hashOffset) {
    final text = controller.text;
    final cursor = controller.selection.baseOffset;
    final before = text.substring(0, hashOffset);
    final after = cursor < text.length ? text.substring(cursor) : '';
    final inserted = '#$tag ';
    controller.value = TextEditingValue(
      text: before + inserted + after,
      selection: TextSelection.collapsed(
        offset: before.length + inserted.length,
      ),
    );
    _inTagSearch = false;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  void _syncHeaderStateFromBlock() {
    switch (node.type) {
      case BlockType.heading1:
        headerState.isHeader = 1;
        break;
      case BlockType.heading2:
        headerState.isHeader = 2;
        break;
      case BlockType.heading3:
        headerState.isHeader = 3;
        break;
      default:
        headerState.isHeader = 0;
    }
  }

  void _syncListStateFromBlock() {
    listState.setIsList = node.type == BlockType.listItem ? 1 : 0;
  }

  BlockType _blockTypeFromStates() {
    if (listState.isList == 1) return BlockType.listItem;
    switch (headerState.isHeader) {
      case 1:
        return BlockType.heading1;
      case 2:
        return BlockType.heading2;
      case 3:
        return BlockType.heading3;
      default:
        return BlockType.paragraph;
    }
  }
}
