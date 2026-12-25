part of '../rich_text_editor.dart';

/// Tables (FR-3.24, docs/TABLE_DESIGN.md).
///
/// A table's columns, rows and cells are blocks of the list, right after their
/// table, hidden from the list's rows: the table's view draws them.
mixin _Tables on _EditorBase, _Nesting {
  /// Inserts a table (FR-3.24) after [after], or in its place when it is an
  /// empty paragraph, and puts the caret in its first cell.
  EditorBlock? insertTable(EditorBlock after) {
    final nodes = TableTree.nodesFor(TableModel.empty(), parentId: '');
    final table = _insertBlock(after, nodes.first, subtree: nodes.sublist(1));
    if (table == null) return null;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => table.onEnterView?.call(fromBelow: false),
    );
    return table;
  }

  /// The table [block] is or belongs to; null for any other block.
  EditorBlock? tableOf(EditorBlock block) {
    if (block.node.type == BlockType.table) return block;
    if (!block.isTablePart) return null;
    var id = block.node.parentId;
    for (var hops = 0; hops < 2 && id != null; hops++) {
      final up = editorBlocks.where((b) => b.node.id == id).firstOrNull;
      if (up == null) return null;
      if (up.node.type == BlockType.table) return up;
      id = up.node.parentId;
    }
    return null;
  }

  /// [table] as a grid of its blocks.
  TableGrid<EditorBlock> tableGrid(EditorBlock table) =>
      TableGrid.of(table, editorBlocks, (b) => b.node);

  /// The index after the parts of the table at [index]: they follow it.
  int _partsEnd(int index) {
    var end = index + 1;
    while (end < editorBlocks.length && editorBlocks[end].isTablePart) {
      end++;
    }
    return end;
  }

  /// The index after the cells of the row at [index].
  int _cellsEnd(int index) {
    var end = index + 1;
    while (end < editorBlocks.length &&
        editorBlocks[end].node.type == BlockType.tableCell) {
      end++;
    }
    return end;
  }

  void _insertNode(int index, BlockNode node) {
    widget.node.children!.insert(index, node);
    editorBlocks.insert(index, _makeEditorBlock(node));
  }

  void _removeAt(int index) {
    widget.node.children!.removeAt(index);
    editorBlocks.removeAt(index);
  }

  /// Runs a change of [table]'s blocks as one step.
  void _tableChange(void Function() change) {
    _closeOverlays();
    setState(() {
      change();
      _structureChanged();
    });
    _observeSoon();
    widget.onContentChanged?.call();
    widget.onNodesUpdated?.call(List.from(widget.node.children!));
  }

  /// Adds a row at [at] (1 = first under the header), a cell per column.
  void insertTableRow(EditorBlock table, int at) => _tableChange(() {
    final grid = tableGrid(table);
    final row = TableTree.row(table.node.id);
    final index =
        at < grid.rowCount
            ? editorBlocks.indexOf(grid.rows[at.clamp(1, grid.rowCount)])
            : _partsEnd(editorBlocks.indexOf(table));
    _insertNode(index, row);
    for (var c = 0; c < grid.columnCount; c++) {
      _insertNode(
        index + 1 + c,
        TableTree.cell(row.id, grid.columns[c].node.id),
      );
    }
  });

  /// Removes the row at [row] and its cells; never the header nor the last
  /// row under it.
  void deleteTableRow(EditorBlock table, int row) {
    final grid = tableGrid(table);
    if (row < 1 || row >= grid.rowCount || grid.rowCount <= 2) return;
    _tableChange(() {
      final index = editorBlocks.indexOf(grid.rows[row]);
      final end = _cellsEnd(index);
      for (var i = end - 1; i >= index; i--) {
        _removeAt(i);
      }
    });
  }

  /// Moves the row at [from] to [to], both under the header.
  void moveTableRow(EditorBlock table, int from, int to) {
    final grid = tableGrid(table);
    if (from < 1 || to < 1 || from >= grid.rowCount || to >= grid.rowCount) {
      return;
    }
    if (from == to) return;
    _tableChange(() {
      final start = editorBlocks.indexOf(grid.rows[from]);
      final end = _cellsEnd(start);
      final target = editorBlocks.indexOf(grid.rows[to]);
      final targetEnd = _cellsEnd(target);
      // Where the row goes in the list without it.
      final dest = to > from ? targetEnd - (end - start) : target;
      _moveRange(start, end, dest);
    });
  }

  /// Adds a column at [at], a cell in each row.
  void insertTableColumn(EditorBlock table, int at) => _tableChange(() {
    final grid = tableGrid(table);
    final column = TableTree.column(table.node.id);
    final index =
        at < grid.columnCount
            ? editorBlocks.indexOf(grid.columns[at.clamp(0, grid.columnCount)])
            : grid.columns.isEmpty
            ? editorBlocks.indexOf(table) + 1
            : editorBlocks.indexOf(grid.columns.last) + 1;
    _insertNode(index, column);
    for (final row in grid.rows) {
      final rowIndex = editorBlocks.indexOf(row);
      _insertNode(_cellsEnd(rowIndex), TableTree.cell(row.node.id, column.id));
    }
  });

  /// Removes the column at [column] and its cells; never the last column.
  void deleteTableColumn(EditorBlock table, int column) {
    final grid = tableGrid(table);
    if (column < 0 || column >= grid.columnCount || grid.columnCount <= 1) {
      return;
    }
    _tableChange(() {
      final gone = {
        grid.columns[column],
        for (var r = 0; r < grid.rowCount; r++)
          if (grid.cell(r, column) case final cell?) cell,
      };
      for (var i = editorBlocks.length - 1; i >= 0; i--) {
        if (gone.contains(editorBlocks[i])) _removeAt(i);
      }
    });
  }

  /// Moves the column at [from] to [to].
  void moveTableColumn(EditorBlock table, int from, int to) {
    final grid = tableGrid(table);
    if (from < 0 ||
        to < 0 ||
        from >= grid.columnCount ||
        to >= grid.columnCount ||
        from == to) {
      return;
    }
    _tableChange(() {
      final start = editorBlocks.indexOf(grid.columns[from]);
      final target = editorBlocks.indexOf(grid.columns[to]);
      _moveRange(start, start + 1, to > from ? target : target);
    });
  }

  /// Sets how the column at [column] is aligned.
  void setTableAlign(EditorBlock table, int column, TableAlign align) {
    final grid = tableGrid(table);
    if (column < 0 || column >= grid.columnCount) return;
    final block = grid.columns[column];
    final settings = ColumnSettings.decode(block.text).withAlign(align);
    _tableChange(() {
      block.controller.value = TextEditingValue(
        text: settings.encode(),
        selection: const TextSelection.collapsed(offset: -1),
      );
    });
  }

  /// Removes [table] and all its blocks.
  void removeTable(EditorBlock table) {
    final index = editorBlocks.indexOf(table);
    if (index < 0) return;
    _tableChange(() {
      final end = _partsEnd(index);
      for (var i = end - 1; i >= index; i--) {
        _removeAt(i);
      }
    });
  }

  /// Makes the cells missing from tables' rows, with the ids they would
  /// have on any device (`docs/TABLE_DESIGN.md` §4.3): a row added on one
  /// device and a column on another leave one. True when it made any.
  bool _ensureTableCells() {
    var made = false;
    for (final table in [
      for (final b in editorBlocks)
        if (b.node.type == BlockType.table) b,
    ]) {
      final grid = tableGrid(table);
      for (var r = 0; r < grid.rowCount; r++) {
        for (var c = 0; c < grid.columnCount; c++) {
          if (grid.cell(r, c) != null) continue;
          final row = grid.rows[r];
          _insertNode(
            _cellsEnd(editorBlocks.indexOf(row)),
            TableTree.cell(row.node.id, grid.columns[c].node.id),
          );
          made = true;
        }
      }
    }
    return made;
  }
}
