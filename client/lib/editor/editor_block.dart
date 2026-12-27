// Block used in the editor for multiple paragraphs
import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/formatters/atom_delete.dart';
import 'package:Cephal/editor/formatters/empty_backspace.dart';
import 'package:Cephal/editor/todo_view.dart';
import 'package:Cephal/editor/formatters/block_kind.dart';
import 'package:Cephal/editor/formatters/enterkey.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/list.dart';
import 'package:Cephal/editor/formatters/paste.dart';
import 'package:Cephal/editor/formatters/range_input.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// A block that can be edited in the rich text editor.
class EditorBlock {
  // The domain block node (source of truth)
  final BlockNode node;

  late CustomTextController controller;
  late FocusNode focusNode;
  late HeaderState headerState;
  late ListState listState;
  late KindState kindState;
  late KindFormatter kformatter;
  late EnterKeyFormatter formatter;
  late HFormatter hformatter;
  late ListFormatter lformatter;
  late PasteFormatter pasteFormatter;
  final AtomDeleteFormatter atomFormatter = AtomDeleteFormatter();

  /// Used to position the [[ autocomplete overlay relative to this block.
  final LayerLink layerLink = LayerLink();

  /// Whether the cursor is currently inside an open [[ ... trigger.
  bool _inLinkSearch = false;

  /// Whether the cursor is currently right after an open `#tag`.
  bool _inTagSearch = false;

  /// Whether the cursor is currently inside an open `((` block search.
  bool _inRefSearch = false;

  /// Whether the block was a lone `((block-id))` after the last change.
  bool _wasReference = false;

  /// Whether the cursor is currently after a `/` that opened the slash menu.
  bool _inSlashSearch = false;

  /// True while the states are being set together by [setType], so that each
  /// one does not try to fix the others.
  bool _syncing = false;

  /// Position of this item in its numbered list (1-based); set by the editor.
  int listNumber = 1;

  /// How deep it is nested in its note (FR-3.28): 0 at the top level; set
  /// by the editor from the block's parent.
  int depth = 0;

  /// How far it is drawn indented: [depth] without the lists of to-dos,
  /// which are not a level of their own (FR-3.32); set by the editor.
  int drawDepth = 0;

  /// The list of to-dos it is an item of, or that it is; set by the editor.
  String? listId;

  /// What the bar of a list of to-dos draws (FR-3.32); set by the editor.
  TodoListInfo? listInfo;

  /// Whether it has something to fold (children, or a heading's section),
  /// whether it is folded and how many blocks that hides (FR-3.29); set by
  /// the editor.
  bool foldable = false;
  bool folded = false;
  int hiddenCount = 0;

  /// Folds or unfolds it; set by the editor.
  VoidCallback? onToggleFold;

  /// How many dictations it holds: audio blocks nested under it, hidden
  /// unless [recordingsShown] (FR-9.7); set by the editor.
  int recordings = 0;
  bool recordingsShown = false;

  /// Shows or hides its dictations; set by the editor.
  VoidCallback? onToggleRecordings;

  /// Code or a query (FR-8.6): its text is kept as typed.
  bool get isCode => node.type.isVerbatim;

  /// How many blocks reference this one (FR-5.13); set by the editor.
  int referenceCount = 0;

  /// The note this block is in, and how a query block (FR-8.6) opens a note
  /// of its result, scrolled to [blockId] when given; set by the editor.
  String? hostNoteId;
  void Function(String noteId, {String? blockId})? onOpenNote;

  /// Keys the block's own view takes before the editor (the suggestions of a
  /// query block); true when it used the key. Set by that view.
  bool Function(LogicalKeyboardKey key)? onViewKey;

  /// A view with fields of its own (a table's cells, FR-3.24) takes the
  /// caret when the arrows bring it there, from the block below when
  /// [fromBelow]. Set by that view.
  void Function({required bool fromBelow})? onEnterView;

  /// A cell of a table (FR-3.24) gets every key first, from its table's
  /// view: a result ends the key there, null hands it on to the block's own
  /// handling (undo, inline styles, moving the table).
  KeyEventResult? Function(KeyEvent event)? onTableKey;

  /// A column, a row or a cell of a table (FR-3.24): drawn by its table,
  /// never as a row of the note.
  bool get isTablePart => node.type.isTablePart;

  /// Moves the caret to the block above or, when [down], below, as the
  /// arrows of a field do; for views with fields of their own.
  late final void Function(bool down) leave;

  // ---------------------------------------------------------------------------
  // Selection over several blocks (FR-3.34)
  // ---------------------------------------------------------------------------

  /// What a selection over several blocks takes of this one, null when it
  /// takes nothing; set by the editor (`BlockRange`).
  final ValueNotifier<TextRange?> rangePart = ValueNotifier(null);

  /// Whether the note has such a selection, whichever blocks it covers; set by
  /// the editor.
  bool Function()? inRange;

  /// The entries of the context menu while it does (cut, copy, paste); set by
  /// the editor.
  List<ContextMenuButtonItem> Function()? rangeMenu;

  /// Takes the text that comes in without a key while it does; set by the
  /// editor.
  void Function(String text)? onRangeInput;

  late final rangeFormatter = RangeInputFormatter(
    inRange: () => inRange?.call() ?? false,
    onInput: (text) => Future.microtask(() => onRangeInput?.call(text)),
  );

  /// The handles of its field, by platform (`fieldHandlesOf`): kept, since a
  /// field starts its own again when they change.
  TextSelectionControls? androidHandles;
  TextSelectionControls? iosHandles;

  /// The row the block is drawn in, set by it.
  RenderBox? rowBox;

  /// [rowBox] while it has a place on screen. The list keeps the row with the
  /// focus once it is scrolled away: it is then nowhere.
  RenderBox? get row {
    final box = rowBox;
    if (box == null || !box.attached || !box.hasSize) return null;
    for (RenderObject? r = box; r != null; r = r.parent) {
      final data = r.parentData;
      if (data is KeepAliveParentDataMixin && data.keptAlive) return null;
      if (r is RenderSliver) break;
    }
    return box;
  }

  /// The text the key being handled types, if any.
  String? typedCharacter;

  /// The block's field, while it is built: its handles and its menu.
  EditableTextState? get fieldState {
    final context = focusNode.context;
    if (context == null || !context.mounted) return null;
    return context.findAncestorStateOfType<EditableTextState>();
  }

  /// The text drawn in the block's field, while it is on screen.
  RenderEditable? get renderEditable {
    if (rowBox != null && row == null) return null;
    final render = fieldState?.renderEditable;
    return render != null && render.attached && render.hasSize ? render : null;
  }

  /// The block this one is a transclusion of (FR-5.11), when its whole text
  /// is a single `((block-id))`; such a block is drawn as a card, not a field.
  String? get referenceId => BlockParser.wholeBlockRef(text);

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

  /// The mouse moves over the text at [global] (a link preview, FR-5.16).
  final void Function(EditorBlock self, Offset global)? onPointerHover;

  /// The mouse left the text.
  final void Function(EditorBlock self)? onPointerExit;

  /// Called when the cursor is right after `#partial`; [hashOffset] is the
  /// index of the `#` in the text.
  final void Function(EditorBlock self, String partialTag, int hashOffset)?
  onTagSearchStarted;

  /// Called when the `#` trigger is no longer active for this block.
  final void Function(EditorBlock self)? onTagSearchEnded;

  /// Called when `((` is typed: [partialQuery] is the text after it and
  /// [openOffset] the index of the first `(`.
  final void Function(EditorBlock self, String partialQuery, int openOffset)?
  onRefSearchStarted;

  /// Called when the `((` trigger is no longer active for this block.
  final void Function(EditorBlock self)? onRefSearchEnded;

  /// The editor block of this note with the given block id, if any: a
  /// transcluded block that lives in the same note is edited in memory.
  final EditorBlock? Function(String blockId)? findBlock;

  /// Opens the note that holds a transcluded block.
  final void Function(String noteId)? onReferenceTapped;

  /// Shows the blocks that reference this one (FR-5.13).
  final void Function(EditorBlock self)? onShowReferences;

  /// Called when `/` is typed at the start of a word: [partialQuery] is the
  /// text after it and [slashOffset] the index of the `/`.
  final void Function(EditorBlock self, String partialQuery, int slashOffset)?
  onSlashSearchStarted;

  /// Called when the `/` menu trigger is no longer active for this block.
  final void Function(EditorBlock self)? onSlashSearchEnded;

  /// Removes this block (the cross on an image or a PDF).
  final void Function(EditorBlock self)? onRemove;

  /// The size the user gave this image (FR-3.33, `ResizableImage.percent`),
  /// and what changes it.
  final int? Function(EditorBlock self)? imageWidthOf;
  final void Function(EditorBlock self, int? percent)? onImageWidth;

  /// Puts the text of this image, PDF or text file in the note, as
  /// paragraphs after it.
  final Future<void> Function(EditorBlock self)? onInsertText;

  /// Gives the editor first refusal on a key press, so that note-wide
  /// shortcuts (select all blocks, copy as Markdown) can take over from the
  /// text field. [command] is true while Ctrl or Cmd is held. Return true when
  /// the key was handled.
  final bool Function(EditorBlock self, LogicalKeyboardKey key, bool command)?
  onCommandKey;

  /// Called when Markdown was pasted into this block (FR-11.3): the text
  /// before and after the selection that was replaced, and the pasted text.
  /// The block itself was left unchanged; the editor decides what to insert.
  final void Function(
    EditorBlock self,
    String before,
    String pasted,
    String after,
  )?
  onMarkdownPaste;

  /// Whether this block is the note title (first block of the note).
  final bool Function()? isTitle;

  /// Called whenever the text of this block changes (used for autosave).
  final VoidCallback? onContentChanged;

  /// Extra entries for the context menu of this block's text field (right
  /// click on desktop, long press on a phone), after the usual Cut, Copy...
  final List<ContextMenuButtonItem> Function(EditorBlock self)?
  onContextMenuItems;

  /// Keeps the page of this web bookmark as a note (FR-9.8).
  final Future<void> Function(EditorBlock self)? onCapturePage;

  /// Has the text of this recording written (FR-9.7).
  final Future<void> Function(EditorBlock self)? onTranscribe;

  /// Whether this recording has no text yet, so that its row offers it.
  final bool Function(EditorBlock self)? lacksText;

  late final void Function(EditorBlock) onBackSpaceOrDelete;
  late final void Function(EditorBlock) _onMerge;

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
    this.onPointerHover,
    this.onPointerExit,
    this.onContentChanged,
    this.onContextMenuItems,
    this.onCapturePage,
    this.onTranscribe,
    this.lacksText,
    this.onTagSearchStarted,
    this.onTagSearchEnded,
    this.onRefSearchStarted,
    this.onRefSearchEnded,
    this.findBlock,
    this.onReferenceTapped,
    this.onShowReferences,
    this.isTitle,
    this.onCommandKey,
    this.onSlashSearchStarted,
    this.onSlashSearchEnded,
    this.onRemove,
    this.imageWidthOf,
    this.onImageWidth,
    this.onInsertText,
    this.onMarkdownPaste,
    required void Function(EditorBlock, int, int) onArrowChange,
  }) {
    this.onBackSpaceOrDelete = onBackSpaceOrDelete;
    leave = (down) => onArrowChange(this, down ? 1 : -1, 0);
    _onMerge = onMerge;
    _onStyleChanged = onStyleChanged;

    bool isUrl(String text) {
      final uri = Uri.tryParse(text.trim());
      return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    }

    headerState = HeaderState();
    listState = ListState();
    kindState = KindState();
    _syncHeaderStateFromBlock();
    _syncListStateFromBlock();
    kindState.kind = _kindOf(node.type);

    controller = CustomTextController(headerState);
    controller.plain = isCode;
    controller.styleDue = isTodo;
    controller.text = node.blockContent.content ?? '';
    _wasReference = referenceId != null;

    controller.addListener(() {
      // On iOS a block begins with the sentinel while the caret stands at its
      // start; its text does not hold it (#164).
      if (EmptyBackspace.isArmed(controller.text)) {
        _keepSentinel();
      } else if (_caretAtStart) {
        _armSoon();
      }
      final text = this.text;
      final trimmed = text.trim();

      if (node.blockContent.content != text) {
        node.blockContent.content = text;
        node.blockContent.updatedAt = DateTime.now();
        onContentChanged?.call();
      }

      if (!isCode && !isTablePart && isUrl(trimmed)) {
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
      final cursorPos =
          text.isEmpty
              ? selection.baseOffset.clamp(-1, 0)
              : selection.baseOffset;
      bool foundLink = false;
      if (!isCode && cursorPos >= 2) {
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

      // Detect the `((` block search trigger (FR-5.10).
      var foundRef = false;
      if (!isCode && !foundLink && cursorPos >= 2) {
        final beforeCursor = text.substring(0, cursorPos);
        final lastOpen = beforeCursor.lastIndexOf('((');
        if (lastOpen != -1) {
          final afterOpen = beforeCursor.substring(lastOpen + 2);
          if (!afterOpen.contains('))') && !afterOpen.contains('\n')) {
            onRefSearchStarted?.call(this, afterOpen, lastOpen);
            foundRef = true;
          }
        }
      }
      if (!foundRef && _inRefSearch) onRefSearchEnded?.call(this);
      _inRefSearch = foundRef;

      // A block that is just `((id))` becomes a transclusion card (FR-5.11).
      final isReference = !isCode && referenceId != null;
      if (isReference != _wasReference) {
        _wasReference = isReference;
        onStyleChanged();
        if (isReference) onBecameBookmark(this);
      }

      // Detect the `#` tag autocomplete trigger.
      var openTag =
          foundLink || isCode
              ? null
              : BlockParser.openTagBefore(text, cursorPos);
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

      // Detect the `/` menu trigger (FR-3.16): a `/` at the start of a word,
      // never in the title, in code, or while another search is open.
      ParsedToken? slash;
      if (!isCode &&
          !isTablePart &&
          !foundLink &&
          !foundRef &&
          openTag == null &&
          !(isTitle?.call() ?? false) &&
          cursorPos >= 0 &&
          cursorPos <= text.length) {
        final m = RegExp(
          r'(?:^|\s)/([\p{L}\p{N}]*)$',
          unicode: true,
        ).firstMatch(text.substring(0, cursorPos));
        if (m != null) {
          slash = ParsedToken(
            m.end - m.group(1)!.length - 1,
            cursorPos,
            m.group(1)!,
          );
        }
      }
      if (slash != null) {
        onSlashSearchStarted?.call(this, slash.value, slash.start);
      } else if (_inSlashSearch) {
        onSlashSearchEnded?.call(this);
      }
      _inSlashSearch = slash != null;
    });

    focusNode = FocusNode(
      onKeyEvent: (node, event) {
        // A key held down goes on extending a selection over several blocks,
        // which the field knows nothing of (FR-3.34).
        if (event is! KeyDownEvent &&
            !(event is KeyRepeatEvent && (inRange?.call() ?? false))) {
          return KeyEventResult.ignored;
        }
        typedCharacter = event.character;
        // A key from a hardware keyboard: the block is handled without its
        // sentinel (#164); it comes back after the key if needed.
        _disarm();

        if (onTableKey?.call(event) case final result?) return result;

        final keyboard = HardwareKeyboard.instance;
        final command = keyboard.isControlPressed || keyboard.isMetaPressed;
        if (!command &&
            !keyboard.isShiftPressed &&
            !keyboard.isAltPressed &&
            onViewKey?.call(event.logicalKey) == true) {
          return KeyEventResult.handled;
        }
        if (onCommandKey?.call(this, event.logicalKey, command) == true) {
          return KeyEventResult.handled;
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
        if (event.logicalKey == LogicalKeyboardKey.enter && isCode) {
          // Enter adds a line; Enter on an empty last line leaves the block.
          final text = controller.text;
          final sel = controller.selection;
          final start =
              sel.isValid ? sel.start.clamp(0, text.length) : text.length;
          final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
          // ```query then Enter: the code block becomes a query (FR-8.6).
          if (this.node.type == BlockType.code && text.trim() == 'query') {
            this.node.blockContent.content = '';
            controller.value = const TextEditingValue(
              selection: TextSelection.collapsed(offset: 0),
            );
            setType(BlockType.query);
            return KeyEventResult.handled;
          }
          if (sel.isCollapsed && start == text.length && text.endsWith('\n')) {
            final kept = text.substring(0, text.length - 1);
            this.node.blockContent.content = kept;
            controller.value = TextEditingValue(
              text: kept,
              selection: TextSelection.collapsed(offset: kept.length),
            );
            onEnter(this, '');
          } else {
            controller.value = TextEditingValue(
              text: text.replaceRange(start, end, '\n'),
              selection: TextSelection.collapsed(offset: start + 1),
            );
          }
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
    focusNode.addListener(() {
      controller.focused = focusNode.hasFocus;
      focusNode.hasFocus ? _armSoon() : _disarm();
    });

    pasteFormatter = PasteFormatter(
      disabled: () => isCode,
      // After the edit is over: the editor changes the controller and the
      // list of blocks, which a formatter must not do while it runs.
      onPaste:
          (before, pasted, after) => Future.microtask(
            () => onMarkdownPaste?.call(this, before, pasted, after),
          ),
    );
    formatter = EnterKeyFormatter(
      onEnter: (before, after) {
        this.node.blockContent.content = before;
        onEnter(this, after);
      },
      disabled: () => isCode,
    );
    hformatter = HFormatter(
      headerState,
      keepLevelWhenEmpty: () => isTitle?.call() ?? false,
      disabled: () => isCode,
    );
    lformatter = ListFormatter(listState, disabled: () => isCode);
    kformatter = KindFormatter(
      kindState,
      disabled: () => isCode || (isTitle?.call() ?? false),
    );

    void onStatesChanged() {
      if (_syncing) return;
      // A heading or a bullet typed over a quote / numbered item wins. A
      // to-do marker typed after a bullet (`- [ ] `) wins over the bullet.
      final todo =
          kindState.kind == BlockType.todoItem ||
          kindState.kind == BlockType.todoDone;
      if ((headerState.isHeader > 0 || (listState.isList == 1 && !todo)) &&
          kindState.kind != null &&
          !(kindState.kind?.isVerbatim ?? false)) {
        _syncing = true;
        kindState.kind = null;
        _syncing = false;
      }
      // A quote / numbered item typed over a heading or a bullet wins.
      if (kindState.kind != null &&
          (headerState.isHeader > 0 || listState.isList == 1)) {
        _syncing = true;
        headerState.isHeader = 0;
        listState.setIsList = 0;
        _syncing = false;
      }
      final newType = _blockTypeFromStates();
      if (node.type != newType) {
        node.type = newType;
        node.updatedAt = DateTime.now();
        controller.plain = isCode;
        controller.styleDue = isTodo;
        onStyleChanged();
      }
    }

    headerState.addListener(onStatesChanged);
    listState.addListener(onStatesChanged);
    kindState.addListener(onStatesChanged);
  }

  /// Turns the block into [type] (slash menu, converting a code block back to
  /// text...), keeping the three states in step with it.
  void setType(BlockType type) {
    _syncing = true;
    headerState.isHeader = switch (type) {
      BlockType.heading1 => 1,
      BlockType.heading2 => 2,
      BlockType.heading3 => 3,
      _ => 0,
    };
    listState.setIsList = type == BlockType.listItem ? 1 : 0;
    kindState.kind = _kindOf(type);
    _syncing = false;
    node.type = type;
    node.updatedAt = DateTime.now();
    controller.plain = isCode;
    controller.styleDue = isTodo;
    onContentChanged?.call();
    _onStyleChanged?.call();
  }

  /// A to-do item is checked or unchecked (FR-3.20).
  bool get isTodo =>
      node.type == BlockType.todoItem || node.type == BlockType.todoDone;

  /// Checks an unchecked to-do item and the other way round.
  void toggleDone() {
    if (!isTodo) return;
    setType(
      node.type == BlockType.todoDone ? BlockType.todoItem : BlockType.todoDone,
    );
    onToggledDone?.call();
  }

  /// Set by the editor: a ticked to-do may move or be hidden (FR-3.32).
  VoidCallback? onToggledDone;

  VoidCallback? _onStyleChanged;

  /// The block's text, as the rest of the editor reads it: never the
  /// sentinel a block begins with on iOS while the caret is at its start
  /// (#164).
  String get text {
    final raw = controller.text;
    return EmptyBackspace.isArmed(raw)
        ? raw.substring(EmptyBackspace.sentinel.length)
        : raw;
  }

  /// The field's selection, in [text].
  TextSelection get selection => value.selection;

  /// Moves the field's selection, given in [text].
  set selection(TextSelection selection) {
    _disarm();
    controller.selection = selection;
  }

  /// The field's value, without the sentinel.
  TextEditingValue get value => EmptyBackspace.strip(controller.value);

  bool get _caretAtStart {
    final value = controller.value;
    return value.selection.isCollapsed &&
        value.selection.baseOffset == 0 &&
        !value.composing.isValid;
  }

  /// Puts the sentinel at the start of this block's field when the caret
  /// stands there and the block has the focus on iOS (#164), after the
  /// current edit.
  void _armSoon() {
    if (!EmptyBackspace.enabled || _arming) return;
    _arming = true;
    Future.microtask(() {
      _arming = false;
      final raw = controller.text;
      if (!focusNode.hasFocus ||
          EmptyBackspace.isArmed(raw) ||
          !_caretAtStart) {
        return;
      }
      controller.value = TextEditingValue(
        text: EmptyBackspace.sentinel + raw,
        selection: const TextSelection.collapsed(
          offset: EmptyBackspace.sentinel.length,
        ),
      );
    });
  }

  bool _arming = false;

  /// Keeps the caret after the sentinel, where Backspace deletes it; once the
  /// caret goes further, or a selection or a composing word starts, the
  /// sentinel goes.
  void _keepSentinel() {
    final value = controller.value;
    final selection = value.selection;
    const after = EmptyBackspace.sentinel.length;
    if (selection.isCollapsed &&
        selection.baseOffset == after &&
        !value.composing.isValid) {
      return;
    }
    Future.microtask(() {
      final value = controller.value;
      if (!EmptyBackspace.isArmed(value.text)) return;
      final selection = value.selection;
      if (selection.isCollapsed &&
          selection.baseOffset < after &&
          !value.composing.isValid) {
        controller.selection = const TextSelection.collapsed(offset: after);
      } else {
        _disarm();
      }
    });
  }

  /// Takes the sentinel out, the selection kept where it was in the text.
  void _disarm() {
    if (!EmptyBackspace.isArmed(controller.text)) return;
    controller.value = EmptyBackspace.strip(controller.value);
  }

  /// The formatter that hears Backspace at the start of a block on iOS:
  /// an empty block goes, another one is merged into the block above.
  late final emptyBackspaceFormatter = EmptyBackspaceFormatter(
    () => text.isEmpty ? onBackSpaceOrDelete(this) : _onMerge(this),
  );

  void merge(EditorBlock editorBlock) {
    final previousLength = text.length;
    node.merge(editorBlock.node);
    controller.value = TextEditingValue(
      text: node.blockContent.content ?? '',
      selection: TextSelection.collapsed(offset: previousLength),
    );
  }

  // ---------------------------------------------------------------------------
  // Link insertion
  // ---------------------------------------------------------------------------

  /// The text after the cursor once a completed `[[..]]` or `((..))` is
  /// inserted. When the cursor was in the middle of the thing being typed (it
  /// was edited in place), the rest of it up to [close] goes as well; leaving
  /// it would glue stray words and brackets to the new one.
  String _afterPartial(String text, int cursor, String open, String close) {
    if (cursor >= text.length) return '';
    final after = text.substring(cursor);
    final end = after.indexOf(close);
    if (end == -1) return after;
    final rest = after.substring(0, end);
    if (rest.contains(open) || rest.contains('\n')) return after;
    return after.substring(end + close.length);
  }

  /// Replaces `[[<partial>` (starting at [bracketOffset]) up to the cursor
  /// with `[[noteTitle]]` and moves the cursor to just after `]]`.
  void insertLink(String noteTitle, int bracketOffset) {
    final text = this.text;
    final cursor = selection.baseOffset;
    final before = text.substring(0, bracketOffset);
    final after = _afterPartial(text, cursor, '[[', ']]');
    final inserted = '[[$noteTitle]]';
    controller.value = TextEditingValue(
      text: before + inserted + after,
      selection: TextSelection.collapsed(
        offset: before.length + inserted.length,
      ),
    );
    _inLinkSearch = false;
  }

  /// Replaces `((<partial>` (starting at [openOffset]) up to the cursor with
  /// `((blockId))` and moves the cursor after it.
  void insertBlockRef(String blockId, int openOffset) {
    final text = this.text;
    final cursor = selection.baseOffset;
    final before = text.substring(0, openOffset);
    final after = _afterPartial(text, cursor, '((', '))');
    final inserted = '(($blockId))';
    controller.value = TextEditingValue(
      text: before + inserted + after,
      selection: TextSelection.collapsed(
        offset: before.length + inserted.length,
      ),
    );
    _inRefSearch = false;
  }

  /// Replaces `#<partial>` (starting at [hashOffset]) up to the cursor with
  /// `#tag ` and moves the cursor after the trailing space.
  void insertTag(String tag, int hashOffset) {
    final text = this.text;
    final cursor = selection.baseOffset;
    final before = text.substring(0, hashOffset);
    // The rest of the word the cursor was in goes too, as for a link.
    final after = (cursor < text.length ? text.substring(cursor) : '')
        .replaceFirst(RegExp(r'^[\p{L}\p{N}_/]+', unicode: true), '');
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

  static BlockType? _kindOf(BlockType type) =>
      type == BlockType.quote ||
              type.isVerbatim ||
              type == BlockType.numberedItem ||
              type == BlockType.todoItem ||
              type == BlockType.todoDone
          ? type
          : null;

  BlockType _blockTypeFromStates() {
    if (kindState.kind != null) return kindState.kind!;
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
