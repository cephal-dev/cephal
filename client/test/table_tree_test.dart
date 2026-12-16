import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const md = '| Item | Qty |\n| :--- | ---: |\n| tea | 2 |\n| coffee | 1 |';

  test('a table becomes blocks and reads back', () {
    final nodes = TableTree.nodesFor(
      TableModel.parse(md),
      parentId: 'note',
      order: 3,
    );
    final table = nodes.first;
    expect(table.type, BlockType.table);
    expect((table.parentId, table.order), ('note', 3.0));
    expect(nodes.where((n) => n.type == BlockType.tableColumn), hasLength(2));
    expect(nodes.where((n) => n.type == BlockType.tableRow), hasLength(3));
    expect(nodes.where((n) => n.type == BlockType.tableCell), hasLength(6));
    // Document order: each row followed by its cells.
    final rowAt = nodes.indexWhere((n) => n.type == BlockType.tableRow);
    expect(nodes[rowAt + 1].parentId, nodes[rowAt].id);

    final grid = TableGrid.ofNodes(table, nodes.reversed);
    expect((grid.rowCount, grid.columnCount), (3, 2));
    expect(grid.cell(1, 0)!.blockContent.content, 'tea');
    expect(grid.toModel((n) => n).toMarkdown(), md);
  });

  test("a cell's id comes from its row and its column", () {
    final nodes = TableTree.nodesFor(TableModel.parse(md), parentId: 'n');
    final grid = TableGrid.ofNodes(nodes.first, nodes);
    final cell = grid.cell(2, 1)!;
    expect(cell.id, TableTree.cellId(grid.rows[2].id, grid.columns[1].id));
    // Moving a column changes nothing in the cells.
    grid.columns[0].order = 10;
    final moved = TableGrid.ofNodes(nodes.first, nodes);
    expect(moved.cell(2, 0)!.blockContent.content, '1');
    expect(moved.toModel((n) => n).cells[0], ['Qty', 'Item']);
  });

  test('a missing cell reads empty, an orphan cell is left out', () {
    final nodes = TableTree.nodesFor(TableModel.parse(md), parentId: 'n');
    final grid = TableGrid.ofNodes(nodes.first, nodes);
    final missing = grid.cell(1, 1)!;
    final orphan = TableTree.cell(grid.rows[1].id, 'gone-column', 'lost');
    final blocks = [
      for (final n in nodes)
        if (n.id != missing.id) n,
      orphan,
    ];
    final read = TableGrid.ofNodes(nodes.first, blocks);
    expect(read.cell(1, 1), isNull);
    expect(read.toModel((n) => n).cells[1], ['tea', '']);
  });

  test('column settings keep keys they do not know', () {
    expect(ColumnSettings.decode('').align, TableAlign.none);
    expect(const ColumnSettings().encode(), '');
    final s = ColumnSettings.decode('{"align":"center","type":"number"}');
    expect(s.align, TableAlign.center);
    expect(s.withAlign(TableAlign.none).encode(), '{"type":"number"}');
    expect(ColumnSettings.decode('not json').align, TableAlign.none);
  });

  test('copies get cell ids from their new row and column', () {
    final nodes = TableTree.nodesFor(TableModel.parse(md), parentId: 'n');
    final newIds = {for (final n in nodes) n.id: 'new-${n.id}'};
    final map = TableTree.remapIds([
      for (final n in nodes) (n.id, n.parentId, n.type),
    ], (id) => newIds[id]);
    final grid = TableGrid.ofNodes(nodes.first, nodes);
    final cell = grid.cell(1, 1)!;
    expect(
      map[cell.id],
      TableTree.cellId('new-${grid.rows[1].id}', 'new-${grid.columns[1].id}'),
    );
    expect(map, hasLength(6));
  });

  test('an empty grid reads as one empty cell', () {
    final table =
        TableTree.nodesFor(
          TableModel.empty(columns: 1, rows: 0),
          parentId: 'n',
        ).first;
    final grid = TableGrid.ofNodes(table, <BlockNode>[table]);
    expect(grid.toModel((n) => n).cells, [
      [''],
    ]);
  });
}
