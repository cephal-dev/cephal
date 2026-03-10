// Block used in the editor for multiple paragraphs
import 'package:client/editor/controllers/custom_text_controller.dart';
import 'package:client/editor/formatters/enterkey.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/editor/formatters/list.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A block that can be edited in the rich text editor
///
///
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

  EditorBlock(
    this.node, {
    required void Function(EditorBlock) onEnter,
    required void Function(EditorBlock) onBackSpaceOrDelete,
    required VoidCallback onStyleChanged,
  }) {
    /// Checks if [text] is an HTTP URL
    bool _isUrl(String text) {
      final uri = Uri.tryParse(text.trim());
      return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    }

    headerState = HeaderState();
    listState = ListState();
    _syncHeaderStateFromBlock();
    _syncListStateFromBlock();

    controller = CustomTextController(headerState);
    controller.text = node.blockContent.content ?? "";

    controller.addListener(() {
      final text = controller.text.trim();

      if (node.blockContent.content != text) {
        node.blockContent.content = controller.text;
        node.blockContent.updatedAt = DateTime.now();
      }

      if (_isUrl(text)) {
        print("is url");
        if (node.type != BlockType.webbookmark) {
          node.type = BlockType.webbookmark;
          node.updatedAt = DateTime.now();
          onStyleChanged();
        }
      } else {
        if (node.type == BlockType.webbookmark) {
          node.type = BlockType.paragraph;
          node.updatedAt = DateTime.now();
          onStyleChanged();
        }
      }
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
        }
        return KeyEventResult.ignored;
      },
    );

    formatter = EnterKeyFormatter(onEnter: () => onEnter(this));
    hformatter = HFormatter(headerState);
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
