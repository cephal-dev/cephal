import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A table block (FR-3.24, `docs/TABLE_DESIGN.md`): its cells, each a field
/// on that cell's own block.
///
/// The columns, rows and cells are blocks of the editor's list, hidden from
/// its rows; this view draws them as a grid and handles the keys that move
/// between cells. Changes of shape go through the editor
/// ([RichTextEditorState.insertTableRow] and the like), one undo step each.
/// The actions on rows and columns are in each cell's context menu (a right
/// click, a long press on phones); "+" buttons add a row and a column.
class TableBlockView extends StatefulWidget {
  const TableBlockView({super.key, required this.editorBlock});

  /// The `table` block.
  final EditorBlock editorBlock;

  /// The narrowest and widest a column is drawn.
  static const minColumnWidth = 96.0;
  static const maxColumnWidth = 280.0;

  @override
  State<TableBlockView> createState() => TableBlockViewState();
}

class TableBlockViewState extends State<TableBlockView> {
  EditorBlock get _table => widget.editorBlock;

  RichTextEditorState get _editor =>
      context.findAncestorStateOfType<RichTextEditorState>()!;

  /// The table as the editor holds it now.
  TableGrid<EditorBlock> get grid => _editor.tableGrid(_table);

  @override
  void initState() {
    super.initState();
    _table.onEnterView = _enter;
  }

  @override
  void didUpdateWidget(TableBlockView old) {
    super.didUpdateWidget(old);
    if (old.editorBlock != widget.editorBlock) {
      if (old.editorBlock.onEnterView == _enter) {
        old.editorBlock.onEnterView = null;
      }
      _table.onEnterView = _enter;
    }
  }

  @override
  void dispose() {
    if (_table.onEnterView == _enter) _table.onEnterView = null;
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Focus
  // ---------------------------------------------------------------------------

  /// Puts the caret in the cell at [row], [column] (clamped), at the end of
  /// its text: at once when it is drawn, else once drawn.
  void focusCell(int row, int column, {bool atEnd = true}) {
    void focus() {
      if (!mounted) return;
      final g = grid;
      if (g.rowCount == 0 || g.columnCount == 0) return;
      final cell = g.cell(
        row.clamp(0, g.rowCount - 1),
        column.clamp(0, g.columnCount - 1),
      );
      if (cell == null) return;
      cell.focusNode.requestFocus();
      cell.selection = TextSelection.collapsed(
        offset: atEnd ? cell.text.length : 0,
      );
    }

    final g = grid;
    final cell =
        row >= 0 && row < g.rowCount && column >= 0 && column < g.columnCount
            ? g.cell(row, column)
            : null;
    if (cell?.focusNode.context != null) {
      focus();
    } else {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => focus())
        ..scheduleFrame();
    }
  }

  void _enter({required bool fromBelow}) =>
      focusCell(fromBelow ? grid.rowCount - 1 : 0, 0);

  /// Enter: the cell below, in a new row past the last.
  void _down(int row, int column) {
    final last = grid.rowCount - 1;
    if (row < last) {
      focusCell(row + 1, column);
    } else {
      _editor.insertTableRow(_table, last + 1);
      focusCell(last + 1, column);
    }
  }

  /// Where [cell] is in the grid, or null.
  (int, int)? _positionOf(EditorBlock cell) {
    final g = grid;
    for (var r = 0; r < g.rowCount; r++) {
      for (var c = 0; c < g.columnCount; c++) {
        if (identical(g.cell(r, c), cell)) return (r, c);
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Keys
  // ---------------------------------------------------------------------------

  /// A cell's keys, before its block's: a result ends the key, null hands it
  /// on to the editor (undo, inline styles, moving the table).
  KeyEventResult? _onKey(EditorBlock cell, KeyEvent event) {
    final at = _positionOf(cell);
    if (at == null) return null;
    final (row, column) = at;
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final shift = keyboard.isShiftPressed;
    final key = event.logicalKey;
    if (command || keyboard.isAltPressed) return null;
    final g = grid;
    final last = g.rowCount - 1;

    if (key == LogicalKeyboardKey.tab) {
      if (shift) {
        if (column > 0) {
          focusCell(row, column - 1);
        } else if (row > 0) {
          focusCell(row - 1, g.columnCount - 1);
        }
      } else if (column < g.columnCount - 1) {
        focusCell(row, column + 1);
      } else if (row < last) {
        focusCell(row + 1, 0);
      } else {
        _editor.insertTableRow(_table, last + 1);
        focusCell(last + 1, 0);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (!shift) _down(row, column);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      // Shift selects in the cell.
      if (shift) return KeyEventResult.ignored;
      final up = key == LogicalKeyboardKey.arrowUp;
      if (up && row > 0) {
        focusCell(row - 1, column);
      } else if (!up && row < last) {
        focusCell(row + 1, column);
      } else {
        _table.leave(!up);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      cell.focusNode.unfocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      // At a cell's edge they do nothing: no merge, no removal.
      final selection = cell.selection;
      final atStart = selection.isCollapsed && selection.baseOffset <= 0;
      final atEnd =
          selection.isCollapsed && selection.baseOffset >= cell.text.length;
      if ((key == LogicalKeyboardKey.backspace && atStart) ||
          (key == LogicalKeyboardKey.delete && atEnd)) {
        return KeyEventResult.handled;
      }
    }
    // Typing, left and right: the field's, not the editor's.
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------
  // Menu
  // ---------------------------------------------------------------------------

  List<ContextMenuButtonItem> _menu(int row, int column) {
    final l10n = AppLocalizations.of(context);
    final g = grid;
    final last = g.rowCount - 1;
    final editor = _editor;
    ContextMenuButtonItem item(
      String label,
      void Function() change, {
      required int row,
      required int column,
    }) => ContextMenuButtonItem(
      label: label,
      onPressed: () {
        ContextMenuController.removeAny();
        change();
        focusCell(row, column);
      },
    );
    final align = ColumnSettings.decode(g.columns[column].text).align;
    return [
      if (row > 0)
        item(
          l10n.tableRowAbove,
          () => editor.insertTableRow(_table, row),
          row: row,
          column: column,
        ),
      item(
        l10n.tableRowBelow,
        () => editor.insertTableRow(_table, row + 1),
        row: row + 1,
        column: column,
      ),
      if (row > 1)
        item(
          l10n.tableRowUp,
          () => editor.moveTableRow(_table, row, row - 1),
          row: row - 1,
          column: column,
        ),
      if (row > 0 && row < last)
        item(
          l10n.tableRowDown,
          () => editor.moveTableRow(_table, row, row + 1),
          row: row + 1,
          column: column,
        ),
      if (row > 0 && g.rowCount > 2)
        item(
          l10n.tableRowDelete,
          () => editor.deleteTableRow(_table, row),
          row: row - 1,
          column: column,
        ),
      item(
        l10n.tableColumnLeft,
        () => editor.insertTableColumn(_table, column),
        row: row,
        column: column,
      ),
      item(
        l10n.tableColumnRight,
        () => editor.insertTableColumn(_table, column + 1),
        row: row,
        column: column + 1,
      ),
      if (column > 0)
        item(
          l10n.tableColumnMoveLeft,
          () => editor.moveTableColumn(_table, column, column - 1),
          row: row,
          column: column - 1,
        ),
      if (column < g.columnCount - 1)
        item(
          l10n.tableColumnMoveRight,
          () => editor.moveTableColumn(_table, column, column + 1),
          row: row,
          column: column + 1,
        ),
      if (g.columnCount > 1)
        item(
          l10n.tableColumnDelete,
          () => editor.deleteTableColumn(_table, column),
          row: row,
          column: column - 1,
        ),
      for (final (a, label) in [
        (TableAlign.left, l10n.tableAlignLeft),
        (TableAlign.center, l10n.tableAlignCenter),
        (TableAlign.right, l10n.tableAlignRight),
      ])
        if (align != a)
          item(
            label,
            () => editor.setTableAlign(_table, column, a),
            row: row,
            column: column,
          ),
      ContextMenuButtonItem(
        label: l10n.tableDelete,
        onPressed: () {
          ContextMenuController.removeAny();
          editor.removeTable(_table);
        },
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Drawing
  // ---------------------------------------------------------------------------

  static const _cellPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);

  double _columnWidth(
    TableGrid<EditorBlock> g,
    int column,
    TextStyle body,
    TextStyle header,
  ) {
    var widest = 0.0;
    for (var r = 0; r < g.rowCount; r++) {
      final text = g.cell(r, column)?.text ?? '';
      final painter = TextPainter(
        text: TextSpan(
          text: InlineStyles.plain(text),
          style: r == 0 ? header : body,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return (widest + _cellPadding.horizontal + 6).clamp(
      TableBlockView.minColumnWidth,
      TableBlockView.maxColumnWidth,
    );
  }

  static TextAlign _textAlign(TableAlign align) => switch (align) {
    TableAlign.center => TextAlign.center,
    TableAlign.right => TextAlign.right,
    _ => TextAlign.left,
  };

  Widget _cell(
    EditorBlock? cell,
    int row,
    int column,
    TextStyle style,
    TableAlign align,
  ) {
    if (cell == null) return const Padding(padding: _cellPadding);
    cell.onTableKey = (event) => _onKey(cell, event);
    final field = TextField(
      key: ValueKey('table-cell-${cell.node.id}'),
      controller: cell.controller,
      focusNode: cell.focusNode,
      inputFormatters: [
        cell.emptyBackspaceFormatter,
        cell.atomFormatter,
        _OneLine(
          onEnter: () {
            final at = _positionOf(cell);
            if (at != null) _down(at.$1, at.$2);
          },
        ),
      ],
      maxLines: null,
      textAlign: _textAlign(align),
      style: style,
      decoration: const InputDecoration(
        border: InputBorder.none,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
      ),
      contextMenuBuilder: (context, state) {
        final at = _positionOf(cell);
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: state.contextMenuAnchors,
          buttonItems: [
            ...state.contextMenuButtonItems,
            ...?cell.onContextMenuItems?.call(cell),
            if (at != null) ..._menu(at.$1, at.$2),
          ],
        );
      },
      onTap: () {
        // A `[[link]]` opens its note, as in a paragraph.
        final offset = cell.selection.baseOffset;
        if (offset < 0) return;
        final title = cell.controller.linkTitleAtOffset(offset);
        if (title != null) cell.onLinkTapped?.call(title);
      },
    );
    // The `[[`, `((` and `#` suggestions open under the cell.
    return CompositedTransformTarget(
      link: cell.layerLink,
      child: Padding(
        padding: _cellPadding,
        child: MouseRegion(
          onHover: (event) => cell.onPointerHover?.call(cell, event.position),
          onExit: (_) => cell.onPointerExit?.call(cell),
          child: field,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    final header = body.copyWith(fontWeight: FontWeight.w600);
    final l10n = AppLocalizations.of(context);
    final g = grid;
    final aligns = [
      for (final c in g.columns) ColumnSettings.decode(c.text).align,
    ];

    Widget add(String key, String tooltip, VoidCallback onPressed) =>
        IconButton(
          key: ValueKey('$key-${_table.node.id}'),
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: scheme.onSurfaceVariant,
          icon: const Icon(Icons.add),
          onPressed: onPressed,
        );

    final Widget cells;
    if (g.rowCount == 0 || g.columnCount == 0) {
      // Possible only after a merge (`docs/TABLE_DESIGN.md` T3).
      cells = const SizedBox(width: TableBlockView.minColumnWidth, height: 32);
    } else {
      cells = Table(
        columnWidths: {
          for (var c = 0; c < g.columnCount; c++)
            c: FixedColumnWidth(_columnWidth(g, c, body, header)),
        },
        border: TableBorder.all(
          color: scheme.outlineVariant,
          borderRadius: BorderRadius.circular(6),
        ),
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: [
          for (var r = 0; r < g.rowCount; r++)
            TableRow(
              decoration:
                  r == 0
                      ? BoxDecoration(color: scheme.surfaceContainerHighest)
                      : null,
              children: [
                for (var c = 0; c < g.columnCount; c++)
                  _cell(g.cell(r, c), r, c, r == 0 ? header : body, aligns[c]),
              ],
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cells,
              add('table-add-column', l10n.tableAddColumn, () {
                final at = grid.columnCount;
                _editor.insertTableColumn(_table, at);
                focusCell(0, at);
              }),
            ],
          ),
        ),
        add('table-add-row', l10n.tableAddRow, () {
          final at = grid.rowCount;
          _editor.insertTableRow(_table, at);
          focusCell(at, 0);
        }),
      ],
    );
  }
}

/// One line per cell: a line break typed (Enter on a phone's keyboard) goes
/// to the cell below, a pasted one becomes a space.
class _OneLine extends TextInputFormatter {
  _OneLine({required this.onEnter});

  final VoidCallback onEnter;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (!text.contains('\n') && !text.contains('\r')) return newValue;
    if (text.replaceFirst('\n', '') == oldValue.text) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onEnter());
      return oldValue;
    }
    return newValue.copyWith(text: text.replaceAll(RegExp(r'[\r\n]'), ' '));
  }
}
