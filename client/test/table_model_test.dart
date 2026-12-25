import 'package:Cephal/models/table_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TableModel', () {
    test('reads a Markdown table and writes it back', () {
      const md =
          '| Name | Count | Note |\n'
          '| :--- | ---: | :---: |\n'
          '| tea | 2 | [[Shop]] |\n'
          '| coffee | | #idea |';
      final table = TableModel.parse(md);
      expect(table.columns, 3);
      expect(table.bodyRows, 2);
      expect(table.cells[0], ['Name', 'Count', 'Note']);
      expect(table.cells[2], ['coffee', '', '#idea']);
      expect(table.aligns, [
        TableAlign.left,
        TableAlign.right,
        TableAlign.center,
      ]);
      expect(table.toMarkdown(), md);
      expect(TableModel.parse(table.toMarkdown()).toMarkdown(), md);
    });

    test('a pipe in a cell is escaped, a line break becomes a space', () {
      final table = TableModel.empty(columns: 2, rows: 1);
      table.setCell(1, 0, 'a | b');
      table.setCell(1, 1, 'one\ntwo');
      final md = table.toMarkdown();
      expect(md.split('\n')[2], r'| a \| b | one two |');
      expect(TableModel.parse(md).cells[1], ['a | b', 'one two']);
    });

    test('rows without outer pipes and uneven rows are read', () {
      final table = TableModel.parse('a | b\n--- | ---\n1 | 2 | 3\n4');
      expect(table.columns, 3);
      expect(table.cells, [
        ['a', 'b', ''],
        ['1', '2', '3'],
        ['4', '', ''],
      ]);
    });

    test('text that is not a table becomes a one-cell table', () {
      final table = TableModel.parse('just words');
      expect(table.cells, [
        ['just words'],
      ]);
      expect(TableModel.parse('').cells, [
        [''],
      ]);
    });

    test('rows and columns are added, moved and removed', () {
      final table = TableModel.parse('| a | b |\n|---|---|\n| 1 | 2 |');
      table.insertRow(2);
      table.setCell(2, 0, '3');
      table.moveRow(2, 1);
      expect(table.cells.skip(1).map((r) => r[0]), ['3', '1']);
      table.insertColumn(1);
      table.setCell(0, 1, 'mid');
      table.setAlign(1, TableAlign.right);
      table.moveColumn(1, 2);
      expect(table.cells[0], ['a', 'b', 'mid']);
      expect(table.aligns.last, TableAlign.right);
      table.deleteColumn(0);
      table.deleteRow(1);
      expect(table.cells, [
        ['b', 'mid'],
        ['2', ''],
      ]);
      // The header and a last row or column stay.
      table.deleteRow(1);
      table.deleteRow(0);
      table.deleteColumn(0);
      table.deleteColumn(0);
      expect(table.bodyRows, 1);
      expect(table.columns, 1);
    });

    test('knows where a table starts', () {
      expect(TableModel.startsTable(['| a | b |', '|---|:-:|']), isTrue);
      expect(TableModel.startsTable(['a | b', '--- | ---']), isTrue);
      expect(TableModel.startsTable(['a | b', 'text']), isFalse);
      expect(TableModel.startsTable(['Title', '---']), isFalse);
      expect(TableModel.isSeparator('---'), isTrue);
    });
  });
}
