part of '../rich_text_editor.dart';

/// The keys of the editor and the menu of a block.
mixin _Commands on _EditorBase, _Images, _Nesting, _Markdown, _Spelling, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Moving, _Outline, _Undo, _Links, _Ranges, _RangeEdits {
  /// The entries added to a block's context menu: a due date for a to-do item
  /// (FR-3.22), and the reorganising ones (FR-10.x). The first block is the
  /// title of the note: it has no reorganising entries.
  List<ContextMenuButtonItem> _contextMenuItems(EditorBlock block) {
    final l10n = AppLocalizations.of(context);
    ContextMenuButtonItem item(String label, VoidCallback action) =>
        ContextMenuButtonItem(
          type: ContextMenuButtonType.custom,
          label: label,
          onPressed: () {
            ContextMenuController.removeAny();
            action();
          },
        );
    final onRefactor = widget.onRefactor;
    final link = _linkAtCaret(block);
    // A cell's own menu is its table's (FR-3.24); these come first.
    if (block.isTablePart) {
      return [
        ..._spellingItems(block, item),
        if (link != null && link.isNotEmpty)
          item(
            l10n.linkPreviewAction,
            () => showLinkPreviewSheet(
              context,
              LinkPreviewTarget.link(link),
              onOpen: () => _onLinkTapped(link, beside: false),
            ),
          ),
      ];
    }
    return [
      ..._spellingItems(block, item),
      if (link != null && link.isNotEmpty)
        item(
          l10n.linkPreviewAction,
          () => showLinkPreviewSheet(
            context,
            LinkPreviewTarget.link(link),
            onOpen: () => _onLinkTapped(link, beside: false),
          ),
        ),
      if (link != null && link.isNotEmpty && NotePanes.fits(context))
        item(l10n.openBeside, () => _onLinkTapped(link, beside: true)),
      // Mostly for touch screens, which have no Tab key (FR-3.28).
      if (canIndent(block)) item(l10n.blockIndent, () => indent(block)),
      if (canOutdent(block)) item(l10n.blockOutdent, () => outdent(block)),
      if (block.isTodo) ...[
        item(l10n.dueSet, () => _pickDue(block)),
        if (TaskDue.parse(block.text) != null)
          item(l10n.dueRemove, () => _setDue(block, null)),
      ],
      if (onRefactor != null && !isTitleBlock(block.node)) ...[
        if (RefactoringService.canLeaveNote(block.node.type))
          item(
            l10n.takeOutOfNote,
            () => onRefactor(block.node, RefactorAction.takeOutOfNote),
          ),
        item(
          l10n.promoteBlockAction,
          () => onRefactor(block.node, RefactorAction.promoteBlock),
        ),
        item(
          l10n.moveBlockAction,
          () => onRefactor(block.node, RefactorAction.moveBlock),
        ),
        item(
          l10n.splitNoteAction,
          () => onRefactor(block.node, RefactorAction.splitNote),
        ),
      ],
    ];
  }

  /// Asks for a date, then for a time (cancelling the time keeps the date
  /// alone), and writes it into the text of the to-do item.
  Future<void> _pickDue(EditorBlock block) async {
    final current = TaskDue.parse(block.text);
    final now = DateTime.now();
    final l10n = AppLocalizations.of(context);
    final date = await showDatePicker(
      context: context,
      initialDate: current?.date ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 20),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: l10n.dueTimeHelp,
      initialTime:
          current != null && current.hasTime
              ? TimeOfDay.fromDateTime(current.date)
              : const TimeOfDay(hour: 9, minute: 0),
    );
    _setDue(
      block,
      time == null
          ? date
          : DateTime(date.year, date.month, date.day, time.hour, time.minute),
      withTime: time != null,
    );
  }

  void _setDue(EditorBlock block, DateTime? due, {bool withTime = false}) {
    final text = block.text;
    final next = TaskDue.withDue(text, due, withTime: withTime);
    if (next == text) return;
    block.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  bool _onCommandKey(EditorBlock block, LogicalKeyboardKey key, bool command) {
    if (_range.active) {
      final handled = _onRangeKey(block, key, command);
      if (handled != null) return handled;
    }
    // Undo and redo the note, not only the text field (FR-3.6).
    if (command && key == LogicalKeyboardKey.keyZ) {
      HardwareKeyboard.instance.isShiftPressed ? redo() : undo();
      return true;
    }
    if (command && key == LogicalKeyboardKey.keyY) {
      redo();
      return true;
    }

    // Move the block up or down (FR-3.19): Ctrl/Cmd+Shift or Alt+Shift with
    // an arrow.
    final keyboard = HardwareKeyboard.instance;
    if ((command || keyboard.isAltPressed) &&
        keyboard.isShiftPressed &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      final table = tableOf(block);
      moveBlock(table ?? block, key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      if (table != null && block.focusNode.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) block.focusNode.requestFocus();
        });
      }
      return true;
    }

    // The `/` menu takes the arrows, Enter, Tab and Escape while it is open.
    if (_slashBlock == block && !command) {
      final commands = SlashCommand.filter(
        _slashQuery,
        AppLocalizations.of(context),
      );
      if (commands.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowDown) {
          _slashIndex = (_slashIndex + 1) % commands.length;
          _slashEntry?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _slashIndex = (_slashIndex - 1 + commands.length) % commands.length;
          _slashEntry?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) {
          _applySlash(commands[_slashIndex.clamp(0, commands.length - 1)]);
          return true;
        }
      }
      if (key == LogicalKeyboardKey.escape) {
        _closeSlashOverlay();
        return true;
      }
    }

    // Shift with an arrow selects on into the next block (FR-3.34).
    if (keyboard.isShiftPressed &&
        _Ranges._arrows.contains(key) &&
        !_allSelected &&
        _extendRange(block, key, command || keyboard.isAltPressed)) {
      return true;
    }

    // Ctrl/Cmd+. folds or unfolds the block (FR-3.29).
    if (command && key == LogicalKeyboardKey.period) {
      if (block.foldable) toggleFold(block);
      return true;
    }

    // Tab and Shift+Tab nest a block and take it out (FR-3.28).
    if (key == LogicalKeyboardKey.tab &&
        !command &&
        !_allSelected &&
        !block.isTablePart) {
      if (keyboard.isShiftPressed) {
        outdent(block);
      } else {
        indent(block);
      }
      return true;
    }

    // Bold, italic and inline code around the selection (FR-3.13),
    // strikethrough and highlight with Shift (FR-3.26). Not in code blocks,
    // shown as typed, nor in the title, which links point to.
    final shift = keyboard.isShiftPressed;
    final marker =
        command
            ? switch (key) {
              LogicalKeyboardKey.keyB => InlineStyles.bold,
              LogicalKeyboardKey.keyI => InlineStyles.italic,
              LogicalKeyboardKey.keyE => InlineStyles.code,
              LogicalKeyboardKey.keyX when shift => InlineStyles.strike,
              LogicalKeyboardKey.keyH when shift => InlineStyles.highlight,
              _ => null,
            }
            : null;
    if (marker != null && !_allSelected) {
      if (block.isCode || isTitleBlock(block.node)) return false;
      block.controller.value = InlineStyles.toggle(block.value, marker);
      return true;
    }

    if (command && key == LogicalKeyboardKey.keyA) {
      // First press: the text field selects its own text. Once that is
      // selected (or the block is empty), the next press selects every block.
      final text = block.text;
      final selection = block.selection;
      final textAllSelected =
          text.isEmpty ||
          (selection.isValid &&
              selection.start == 0 &&
              selection.end == text.length);
      if (!textAllSelected && !_allSelected) return false;
      if (!_allSelected) setState(() => _allSelected = true);
      return true;
    }

    if (!_allSelected) return false;

    if (command && key == LogicalKeyboardKey.keyC) {
      _copyAsMarkdown();
      return true;
    }

    // Deleting the whole note by accident is too easy: these keys only end
    // the selection.
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.escape) {
      setState(() => _allSelected = false);
      return true;
    }
    return false;
  }
}
