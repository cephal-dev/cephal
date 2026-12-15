import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A table block (FR-3.24): its cells, each a field of its own.
///
/// The block's text is the Markdown table; this view reads it into a
/// [TableModel], and writes the model back into the block's text after each
/// change, so the editor saves, undoes and syncs it as any block's text. A
/// change of the text from elsewhere (undo, sync) is read back in.
///
/// The actions on rows and columns are in each cell's context menu (a right
/// click, a long press on phones); "+" buttons add a row and a column.
class TableBlockView extends StatefulWidget {
  const TableBlockView({super.key, required this.editorBlock});

  final EditorBlock editorBlock;

  /// The narrowest and widest a column is drawn.
  static const minColumnWidth = 96.0;
  static const maxColumnWidth = 280.0;

  @override
  State<TableBlockView> createState() => TableBlockViewState();
}

class TableBlockViewState extends State<TableBlockView> {
  late TableModel _model;

  /// The text last written into the block, or read from it.
  String _text = '';

  final _controllers = <List<CustomTextController>>[];
  final _focusNodes = <List<FocusNode>>[];

  /// Set while this view writes the block's text, so its own change is not
  /// read back.
  bool _writing = false;

  EditorBlock get _block => widget.editorBlock;

  /// The table as this view holds it.
  TableModel get model => _model;

  /// The field of the cell at [row] (0 = the header) and [column].
  CustomTextController controllerAt(int row, int column) =>
      _controllers[row][column];
  FocusNode focusNodeAt(int row, int column) => _focusNodes[row][column];

  @override
  void initState() {
    super.initState();
    _read();
    _block.controller.addListener(_onBlockText);
    _block.onEnterView = _enter;
  }

  @override
  void didUpdateWidget(TableBlockView old) {
    super.didUpdateWidget(old);
    if (old.editorBlock != widget.editorBlock) {
      old.editorBlock.controller.removeListener(_onBlockText);
      if (old.editorBlock.onEnterView == _enter) {
        old.editorBlock.onEnterView = null;
      }
      _read();
      _block.controller.addListener(_onBlockText);
      _block.onEnterView = _enter;
    }
  }

  @override
  void dispose() {
    _block.controller.removeListener(_onBlockText);
    if (_block.onEnterView == _enter) _block.onEnterView = null;
    _disposeFields();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // The block's text and the model
  // ---------------------------------------------------------------------------

  void _read() {
    _text = _block.text;
    _model = TableModel.parse(_text);
    _rebuildFields();
    _showHighlights();
  }

  /// The occurrences find and replace (FR-3.23) found in the block's text,
  /// drawn in the cells that hold them. The block's text is read as this
  /// view writes it: a table written otherwise (imported) shows none until
  /// its first change.
  void _showHighlights() {
    final found = _block.controller.highlights;
    final current = _block.controller.currentHighlight;
    final spans =
        _text == _model.toMarkdown()
            ? _model.cellSpans()
            : const <(int, int, int, int)>[];
    for (final (r, c, start, end) in spans) {
      final text = _model.cells[r][c];
      final ranges = <(int, int)>[];
      var currentHere = -1;
      for (var i = 0; i < found.length; i++) {
        final (a, b) = found[i];
        if (a < start || b > end) continue;
        if (i == current) currentHere = ranges.length;
        ranges.add((
          TableModel.rawOffset(text, a - start),
          TableModel.rawOffset(text, b - start),
        ));
      }
      _controllers[r][c].setHighlights(ranges, currentHere);
    }
  }

  void _onBlockText() {
    if (_writing) return;
    if (_block.text == _text) {
      _showHighlights();
      return;
    }
    // Undo, redo, find and replace, or another device changed the table.
    final focused = _focusedCell();
    setState(_read);
    if (focused != null) {
      _focusCell(
        focused.$1.clamp(0, _model.cells.length - 1),
        focused.$2.clamp(0, _model.columns - 1),
      );
    }
  }

  /// Writes the model into the block's text: the editor sees a change of
  /// the block, saves it and keeps an undo step.
  void _write() {
    _text = _model.toMarkdown();
    _writing = true;
    try {
      // No caret in the block's own field: it is not shown, and a caret
      // there would open the editor's `[[` or `#` suggestions.
      _block.controller.value = TextEditingValue(
        text: _text,
        selection: const TextSelection.collapsed(offset: -1),
      );
    } finally {
      _writing = false;
    }
  }

  void _disposeFields() {
    for (final row in _controllers) {
      for (final c in row) {
        c.dispose();
      }
    }
    for (final row in _focusNodes) {
      for (final f in row) {
        f.dispose();
      }
    }
    _controllers.clear();
    _focusNodes.clear();
  }

  void _rebuildFields() {
    final controllers = [..._controllers];
    final focusNodes = [..._focusNodes];
    _controllers.clear();
    _focusNodes.clear();
    // The fields drawn still hold them until the next frame.
    if (controllers.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final row in controllers) {
          for (final c in row) {
            c.dispose();
          }
        }
        for (final row in focusNodes) {
          for (final f in row) {
            f.dispose();
          }
        }
      });
    }
    for (var r = 0; r < _model.cells.length; r++) {
      _controllers.add([]);
      _focusNodes.add([]);
      for (var c = 0; c < _model.columns; c++) {
        final controller = CustomTextController(HeaderState())
          ..text = _model.cells[r][c];
        controller.addListener(() => _onCellText(controller));
        _controllers[r].add(controller);
        _focusNodes[r].add(
          FocusNode(
            debugLabel: 'table cell',
            onKeyEvent: (node, event) => _onKey(node, event),
          ),
        );
      }
    }
  }

  (int, int)? _positionOf(Object fieldOrNode) {
    for (var r = 0; r < _controllers.length; r++) {
      for (var c = 0; c < _controllers[r].length; c++) {
        if (identical(_controllers[r][c], fieldOrNode) ||
            identical(_focusNodes[r][c], fieldOrNode)) {
          return (r, c);
        }
      }
    }
    return null;
  }

  (int, int)? _focusedCell() {
    for (var r = 0; r < _focusNodes.length; r++) {
      for (var c = 0; c < _focusNodes[r].length; c++) {
        if (_focusNodes[r][c].hasFocus) return (r, c);
      }
    }
    return null;
  }

  void _onCellText(CustomTextController controller) {
    final at = _positionOf(controller);
    if (at == null) return;
    final text = controller.text;
    if (text.contains('\n')) {
      final before = _model.cells[at.$1][at.$2];
      if (text.replaceFirst('\n', '') == before) {
        // Enter on a phone's keyboard: as Enter on a desktop's.
        controller.value = TextEditingValue(
          text: before,
          selection: TextSelection.collapsed(
            offset: text.indexOf('\n').clamp(0, before.length),
          ),
        );
        _down(at.$1, at.$2);
        return;
      }
      // A line break pasted into a cell: one line per cell.
      final value = controller.value;
      controller.value = value.copyWith(
        text: text.replaceAll(RegExp(r'[\r\n]+'), ' '),
      );
      return;
    }
    if (_model.cells[at.$1][at.$2] == text) return;
    _model.setCell(at.$1, at.$2, text);
    _write();
    // A column's width follows its widest cell.
    setState(() {});
  }

  /// Changes the table's shape, then puts the caret in [row], [column].
  void _change(void Function() change, {int? row, int? column}) {
    final focused = _focusedCell();
    setState(() {
      change();
      _rebuildFields();
    });
    _write();
    final r = row ?? focused?.$1 ?? 0;
    final c = column ?? focused?.$2 ?? 0;
    _focusCell(
      r.clamp(0, _model.cells.length - 1),
      c.clamp(0, _model.columns - 1),
    );
  }

  void _focusCell(int row, int column, {bool atEnd = true}) {
    void focus() {
      if (!mounted ||
          row >= _focusNodes.length ||
          column >= _focusNodes[row].length) {
        return;
      }
      _focusNodes[row][column].requestFocus();
      final controller = _controllers[row][column];
      controller.selection = TextSelection.collapsed(
        offset: atEnd ? controller.text.length : 0,
      );
    }

    // A cell drawn already takes the focus at once; a new one once drawn.
    final node =
        row < _focusNodes.length && column < _focusNodes[row].length
            ? _focusNodes[row][column]
            : null;
    if (node?.context != null) {
      focus();
    } else {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => focus())
        ..scheduleFrame();
    }
  }

  /// Enter: the cell below, in a new row past the last.
  void _down(int row, int column) {
    final last = _model.cells.length - 1;
    if (row < last) {
      _focusCell(row + 1, column);
    } else {
      _change(() => _model.insertRow(last + 1), row: last + 1, column: column);
    }
  }

  void _enter({required bool fromBelow}) =>
      _focusCell(fromBelow ? _model.cells.length - 1 : 0, 0);

  // ---------------------------------------------------------------------------
  // Keys
  // ---------------------------------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final at = _positionOf(node);
    if (at == null) return KeyEventResult.ignored;
    final (row, column) = at;
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final shift = keyboard.isShiftPressed;
    final alt = keyboard.isAltPressed;
    final key = event.logicalKey;
    final last = _model.cells.length - 1;

    // Bold, italic, code, strikethrough and highlight in the cell (FR-3.13);
    // the editor would apply them to the block's hidden text.
    if (command) {
      final marker = switch (key) {
        LogicalKeyboardKey.keyB => InlineStyles.bold,
        LogicalKeyboardKey.keyI => InlineStyles.italic,
        LogicalKeyboardKey.keyE => InlineStyles.code,
        LogicalKeyboardKey.keyX when shift => InlineStyles.strike,
        LogicalKeyboardKey.keyH when shift => InlineStyles.highlight,
        _ => null,
      };
      if (marker != null) {
        final controller = _controllers[row][column];
        controller.value = InlineStyles.toggle(controller.value, marker);
        return KeyEventResult.handled;
      }
      // Undo and redo the note (FR-3.6): the editor's.
      if (key == LogicalKeyboardKey.keyZ || key == LogicalKeyboardKey.keyY) {
        return _toEditor(key, command);
      }
    }
    // Moving the block (FR-3.19): the editor's.
    if ((command || alt) &&
        shift &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      return _toEditor(key, command);
    }
    if (command || alt) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.tab) {
      if (shift) {
        if (column > 0) {
          _focusCell(row, column - 1);
        } else if (row > 0) {
          _focusCell(row - 1, _model.columns - 1);
        }
      } else if (column < _model.columns - 1) {
        _focusCell(row, column + 1);
      } else if (row < last) {
        _focusCell(row + 1, 0);
      } else {
        _change(() => _model.insertRow(last + 1), row: last + 1, column: 0);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (!shift) _down(row, column);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (shift) return KeyEventResult.ignored;
      if (row > 0) {
        _focusCell(row - 1, column);
      } else {
        _block.leave(false);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (shift) return KeyEventResult.ignored;
      if (row < last) {
        _focusCell(row + 1, column);
      } else {
        _block.leave(true);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      node.unfocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      // Kept in the cell: the editor would read them as a merge or the
      // removal of the block.
      final controller = _controllers[row][column];
      final selection = controller.selection;
      final atStart = selection.isCollapsed && selection.baseOffset == 0;
      final atEnd =
          selection.isCollapsed &&
          selection.baseOffset == controller.text.length;
      if ((key == LogicalKeyboardKey.backspace && atStart) ||
          (key == LogicalKeyboardKey.delete && atEnd)) {
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _toEditor(LogicalKeyboardKey key, bool command) =>
      _block.onCommandKey?.call(_block, key, command) == true
          ? KeyEventResult.handled
          : KeyEventResult.ignored;

  // ---------------------------------------------------------------------------
  // Menu
  // ---------------------------------------------------------------------------

  List<ContextMenuButtonItem> _menu(int row, int column) {
    final l10n = AppLocalizations.of(context);
    final last = _model.cells.length - 1;
    ContextMenuButtonItem item(
      String label,
      void Function() change, {
      int? row,
      int? column,
    }) => ContextMenuButtonItem(
      label: label,
      onPressed: () {
        ContextMenuController.removeAny();
        _change(change, row: row, column: column);
      },
    );
    return [
      if (row > 0)
        item(
          l10n.tableRowAbove,
          () => _model.insertRow(row),
          row: row,
          column: column,
        ),
      item(
        l10n.tableRowBelow,
        () => _model.insertRow(row + 1),
        row: row + 1,
        column: column,
      ),
      if (row > 1)
        item(
          l10n.tableRowUp,
          () => _model.moveRow(row, row - 1),
          row: row - 1,
          column: column,
        ),
      if (row > 0 && row < last)
        item(
          l10n.tableRowDown,
          () => _model.moveRow(row, row + 1),
          row: row + 1,
          column: column,
        ),
      if (row > 0 && _model.bodyRows > 1)
        item(
          l10n.tableRowDelete,
          () => _model.deleteRow(row),
          row: row - 1,
          column: column,
        ),
      item(
        l10n.tableColumnLeft,
        () => _model.insertColumn(column),
        row: row,
        column: column,
      ),
      item(
        l10n.tableColumnRight,
        () => _model.insertColumn(column + 1),
        row: row,
        column: column + 1,
      ),
      if (column > 0)
        item(
          l10n.tableColumnMoveLeft,
          () => _model.moveColumn(column, column - 1),
          row: row,
          column: column - 1,
        ),
      if (column < _model.columns - 1)
        item(
          l10n.tableColumnMoveRight,
          () => _model.moveColumn(column, column + 1),
          row: row,
          column: column + 1,
        ),
      if (_model.columns > 1)
        item(
          l10n.tableColumnDelete,
          () => _model.deleteColumn(column),
          row: row,
          column: column - 1,
        ),
      for (final (align, label) in [
        (TableAlign.left, l10n.tableAlignLeft),
        (TableAlign.center, l10n.tableAlignCenter),
        (TableAlign.right, l10n.tableAlignRight),
      ])
        if (_model.aligns[column] != align)
          item(
            label,
            () => _model.setAlign(column, align),
            row: row,
            column: column,
          ),
      if (_block.onRemove case final remove?)
        ContextMenuButtonItem(
          label: l10n.tableDelete,
          onPressed: () {
            ContextMenuController.removeAny();
            remove(_block);
          },
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Drawing
  // ---------------------------------------------------------------------------

  double _columnWidth(int column, TextStyle body, TextStyle header) {
    var widest = 0.0;
    for (var r = 0; r < _model.cells.length; r++) {
      final painter = TextPainter(
        text: TextSpan(
          text: _model.cells[r][column],
          style: r == 0 ? header : body,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return (widest + 2 * _cellPadding.horizontal + 4).clamp(
      TableBlockView.minColumnWidth,
      TableBlockView.maxColumnWidth,
    );
  }

  static const _cellPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);

  TextAlign _textAlign(TableAlign align) => switch (align) {
    TableAlign.center => TextAlign.center,
    TableAlign.right => TextAlign.right,
    _ => TextAlign.left,
  };

  Widget _cell(int row, int column, TextStyle style) {
    final controller = _controllers[row][column];
    return Padding(
      padding: _cellPadding,
      child: TextField(
        key: ValueKey('table-cell-${_block.node.id}-$row-$column'),
        controller: controller,
        focusNode: _focusNodes[row][column],
        maxLines: null,
        textAlign: _textAlign(_model.aligns[column]),
        style: style,
        decoration: const InputDecoration(
          border: InputBorder.none,
          isCollapsed: true,
          contentPadding: EdgeInsets.zero,
        ),
        contextMenuBuilder:
            (context, state) => AdaptiveTextSelectionToolbar.buttonItems(
              anchors: state.contextMenuAnchors,
              buttonItems: [
                ...state.contextMenuButtonItems,
                ..._menu(row, column),
              ],
            ),
        onTap: () {
          // A `[[link]]` opens its note, as in a paragraph.
          final offset = controller.selection.baseOffset;
          if (offset < 0) return;
          final title = controller.linkTitleAtOffset(offset);
          if (title != null) _block.onLinkTapped?.call(title);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    final header = body.copyWith(fontWeight: FontWeight.w600);
    final widths = [
      for (var c = 0; c < _model.columns; c++) _columnWidth(c, body, header),
    ];
    final l10n = AppLocalizations.of(context);

    final table = Table(
      columnWidths: {
        for (var c = 0; c < widths.length; c++) c: FixedColumnWidth(widths[c]),
      },
      border: TableBorder.all(
        color: scheme.outlineVariant,
        borderRadius: BorderRadius.circular(6),
      ),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [
        for (var r = 0; r < _model.cells.length; r++)
          TableRow(
            decoration:
                r == 0
                    ? BoxDecoration(color: scheme.surfaceContainerHighest)
                    : null,
            children: [
              for (var c = 0; c < _model.columns; c++)
                _cell(r, c, r == 0 ? header : body),
            ],
          ),
      ],
    );

    Widget add(String key, String tooltip, VoidCallback onPressed) =>
        IconButton(
          key: ValueKey('$key-${_block.node.id}'),
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: scheme.onSurfaceVariant,
          icon: const Icon(Icons.add),
          onPressed: onPressed,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              table,
              add(
                'table-add-column',
                l10n.tableAddColumn,
                () => _change(
                  () => _model.insertColumn(_model.columns),
                  row: 0,
                  column: _model.columns,
                ),
              ),
            ],
          ),
        ),
        add(
          'table-add-row',
          l10n.tableAddRow,
          () => _change(
            () => _model.insertRow(_model.cells.length),
            row: _model.cells.length,
            column: 0,
          ),
        ),
      ],
    );
  }
}
