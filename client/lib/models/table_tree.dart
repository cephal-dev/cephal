import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';

/// The settings of a table's column (FR-3.24), the content of its
/// `tableColumn` block: a JSON object, empty when all are the default
/// (`docs/TABLE_DESIGN.md` §2.3). Later: a type, a format, a formula.
class ColumnSettings {
  const ColumnSettings({this.align = TableAlign.none, this.extra = const {}});

  final TableAlign align;

  /// Keys this version does not know, kept as they are.
  final Map<String, Object?> extra;

  static ColumnSettings decode(String? content) {
    if (content == null || content.trim().isEmpty) {
      return const ColumnSettings();
    }
    try {
      final json = jsonDecode(content);
      if (json is! Map<String, Object?>) return const ColumnSettings();
      final align = TableAlign.values.asNameMap()[json['align']];
      return ColumnSettings(
        align: align ?? TableAlign.none,
        extra: {
          for (final e in json.entries)
            if (e.key != 'align') e.key: e.value,
        },
      );
    } on FormatException {
      return const ColumnSettings();
    }
  }

  String encode() {
    final json = <String, Object?>{
      if (align != TableAlign.none) 'align': align.name,
      ...extra,
    };
    return json.isEmpty ? '' : jsonEncode(json);
  }

  ColumnSettings withAlign(TableAlign align) =>
      ColumnSettings(align: align, extra: extra);
}

/// A table read from its blocks (FR-3.24): its columns and rows in order,
/// and the cell of each (row, column). [T] is what holds a block: a
/// [BlockNode], or the editor's `EditorBlock`.
class TableGrid<T> {
  TableGrid._(this.table, this.columns, this.rows, this._cells);

  final T table;

  /// In order.
  final List<T> columns;

  /// In order; the first is the header.
  final List<T> rows;

  final Map<String, T> _cells;

  /// The cell of [row] and [column] (indexes), null when it has no block
  /// yet: it reads as empty (`docs/TABLE_DESIGN.md` T5).
  T? cell(int row, int column) =>
      _cells[TableTree.cellId(_idOf(rows[row]), _idOf(columns[column]))];

  late String Function(T) _idOf;

  /// The table [table] among [blocks] (anything holding its subtree, in any
  /// order). [node] gives each item's block.
  static TableGrid<T> of<T>(
    T table,
    Iterable<T> blocks,
    BlockNode Function(T) node,
  ) {
    final tableId = node(table).id;
    final columns = <T>[];
    final rows = <T>[];
    for (final b in blocks) {
      final n = node(b);
      if (n.parentId != tableId) continue;
      if (n.type == BlockType.tableColumn) columns.add(b);
      if (n.type == BlockType.tableRow) rows.add(b);
    }
    int bySiblingOrder(T a, T b) {
      final x = node(a), y = node(b);
      final c = x.order.compareTo(y.order);
      return c != 0 ? c : x.id.compareTo(y.id);
    }

    columns.sort(bySiblingOrder);
    rows.sort(bySiblingOrder);
    final rowIds = {for (final r in rows) node(r).id};
    final cells = <String, T>{
      for (final b in blocks)
        if (node(b).type == BlockType.tableCell &&
            rowIds.contains(node(b).parentId))
          node(b).id: b,
    };
    return TableGrid<T>._(table, columns, rows, cells)
      .._idOf = (t) => node(t).id;
  }

  /// A grid of [BlockNode]s.
  static TableGrid<BlockNode> ofNodes(
    BlockNode table,
    Iterable<BlockNode> blocks,
  ) => of<BlockNode>(table, blocks, (n) => n);

  int get columnCount => columns.length;
  int get rowCount => rows.length;

  /// The table as strings, for Markdown: [text] reads a cell's text,
  /// [settings] a column's content.
  TableModel toModel(BlockNode Function(T) node) {
    final width = columns.isEmpty ? 1 : columns.length;
    final cells = <List<String>>[
      for (var r = 0; r < rows.length; r++)
        [
          for (var c = 0; c < width; c++)
            c < columns.length
                ? (cell(r, c) == null
                    ? ''
                    : node(cell(r, c) as T).blockContent.content ?? '')
                : '',
        ],
    ];
    if (cells.isEmpty) cells.add(List.filled(width, '', growable: true));
    return TableModel(cells, [
      for (var c = 0; c < width; c++)
        c < columns.length
            ? ColumnSettings.decode(node(columns[c]).blockContent.content).align
            : TableAlign.none,
    ]);
  }
}

/// Makes and reads the blocks of tables (FR-3.24, `docs/TABLE_DESIGN.md`).
class TableTree {
  TableTree._();

  /// The id of the cell of [rowId] and [columnId]: the same on every device,
  /// so the cell knows its column and two devices making it make one block.
  static String cellId(String rowId, String columnId) =>
      IdFactory.named('table-cell:$rowId:$columnId');

  static BlockNode _node(
    String id,
    String parentId,
    BlockType type,
    double order,
    String content,
  ) {
    final now = DateTime.now();
    return BlockNode(
      id: id,
      parentId: parentId,
      type: type,
      order: order,
      blockContent: BlockContentFactory.create(blockId: id, content: content),
      children: [],
      createdAt: now,
      updatedAt: now,
    );
  }

  /// A new column of [tableId].
  static BlockNode column(
    String tableId, {
    TableAlign align = TableAlign.none,
  }) => _node(
    IdFactory.generate(),
    tableId,
    BlockType.tableColumn,
    0,
    ColumnSettings(align: align).encode(),
  );

  /// A new row of [tableId].
  static BlockNode row(String tableId) =>
      _node(IdFactory.generate(), tableId, BlockType.tableRow, 0, '');

  /// The cell of [rowId] and [columnId], holding [text].
  static BlockNode cell(String rowId, String columnId, [String text = '']) =>
      _node(cellId(rowId, columnId), rowId, BlockType.tableCell, 0, text);

  /// The blocks of a new table holding [model], in document order: the
  /// table, its columns, then each row followed by its cells. The table goes
  /// under [parentId] at [order].
  static List<BlockNode> nodesFor(
    TableModel model, {
    required String parentId,
    double order = 0,
    String? tableId,
  }) {
    final table = _node(
      tableId ?? IdFactory.generate(),
      parentId,
      BlockType.table,
      order,
      '',
    );
    final columns = [
      for (var c = 0; c < model.columns; c++)
        column(table.id, align: model.aligns[c])..order = c + 1.0,
    ];
    final out = [table, ...columns];
    for (var r = 0; r < model.cells.length; r++) {
      final row = TableTree.row(table.id)..order = model.columns + r + 1.0;
      out.add(row);
      for (var c = 0; c < model.columns; c++) {
        out.add(
          cell(row.id, columns[c].id, model.cells[r][c])..order = c + 1.0,
        );
      }
    }
    return out;
  }

  /// The new id of each cell among [blocks] (id, parent, type) when its
  /// row and column get the ids [newIdOf] gives (copies: templates, a
  /// version restored with new ids). A cell whose column is not found keeps
  /// no mapping: the caller drops it or gives it an id of its own.
  static Map<String, String> remapIds(
    Iterable<(String id, String? parent, BlockType type)> blocks,
    String? Function(String oldId) newIdOf,
  ) {
    final parentOf = {for (final b in blocks) b.$1: b.$2};
    final typeOf = {for (final b in blocks) b.$1: b.$3};
    final columnsOf = <String, List<String>>{};
    for (final b in blocks) {
      if (b.$3 == BlockType.tableColumn && b.$2 != null) {
        (columnsOf[b.$2!] ??= []).add(b.$1);
      }
    }
    final out = <String, String>{};
    for (final b in blocks) {
      if (b.$3 != BlockType.tableCell) continue;
      final row = b.$2;
      if (row == null || typeOf[row] != BlockType.tableRow) continue;
      final table = parentOf[row];
      final newRow = newIdOf(row);
      if (table == null || newRow == null) continue;
      for (final column in columnsOf[table] ?? const <String>[]) {
        if (cellId(row, column) != b.$1) continue;
        final newColumn = newIdOf(column);
        if (newColumn != null) out[b.$1] = cellId(newRow, newColumn);
        break;
      }
    }
    return out;
  }
}
