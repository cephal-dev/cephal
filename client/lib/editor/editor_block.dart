// Block used in the editor for multiple paragraphs
import 'package:client/editor/controllers/custom_text_controller.dart';
import 'package:client/editor/formatters/enterkey.dart';
import 'package:client/editor/formatters/header.dart';
import 'package:client/models/block.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EditorBlock {
  // Domain block (source of truth)
  final Block block;

  late CustomTextController controller;
  late FocusNode focusNode;
  late HeaderState headerState;
  late EnterKeyFormatter formatter;

  // Header formatter
  late HFormatter hformatter;

  EditorBlock(
    this.block, {
    required void Function(EditorBlock) onEnter,
    required void Function(EditorBlock) onBackSpaceOrDelete,
    required VoidCallback onStyleChanged,
  }) {
    headerState = HeaderState();
    _syncHeaderStateFromBlock();

    controller = CustomTextController(headerState);
    controller.text = block.content;

    controller.addListener(() {
      if (block.content != controller.text) {
        block.content = controller.text;
        block.updatedAt = DateTime.now();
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

    headerState.addListener(() {
      final newType = _blockTypeFromHeaderState();
      if (block.type != newType) {
        block.type = newType;
        block.updatedAt = DateTime.now();
        onStyleChanged();
      }
    });
  }

  void _syncHeaderStateFromBlock() {
    switch (block.type) {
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

  BlockType _blockTypeFromHeaderState() {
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