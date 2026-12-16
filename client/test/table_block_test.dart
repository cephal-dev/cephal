import 'package:Cephal/editor/blocks/table.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

const _md = '| A | B |\n| --- | --- |\n| 1 | 2 |';

/// A note `n1` holding a title, then [before] paragraphs, a table of
/// [table] (Markdown), then [after] paragraphs.
BlockNode _note({
  List<String> before = const [],
  String? table = _md,
  List<String> after = const [],
}) {
  BlockNode paragraph(String text) =>
      BlockNode.paragraphFromScratch(1)
        ..parentId = 'n1'
        ..blockContent.content = text;
  return BlockNode(
    id: 'n1',
    parentId: null,
    type: BlockType.note,
    order: 0,
    blockContent: BlockNode.NoteFromScratch(0).blockContent,
    children: [
      BlockNode.heading1FromScratch(0)
        ..parentId = 'n1'
        ..blockContent.content = 'Title',
      for (final t in before) paragraph(t),
      if (table != null)
        ...TableTree.nodesFor(TableModel.parse(table), parentId: 'n1'),
      for (final t in after) paragraph(t),
    ],
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

final _editorKey = GlobalKey<RichTextEditorState>();
RichTextEditorState get _editor => _editorKey.currentState!;

Future<void> _pumpEditor(WidgetTester tester, BlockNode note) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: RichTextEditor(key: _editorKey, node: note)),
    ),
  );
  await tester.pump();
}

EditorBlock _table() =>
    _editor.editorBlocks.firstWhere((b) => b.node.type == BlockType.table);

TableGrid<EditorBlock> _grid() => _editor.tableGrid(_table());

EditorBlock _cell(int row, int column) => _grid().cell(row, column)!;

Finder _field(int row, int column) =>
    find.byKey(ValueKey('table-cell-${_cell(row, column).node.id}'));

/// The table's text as Markdown, read from the editor's blocks.
String _markdown() => _grid().toModel((b) => b.node).toMarkdown();

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('a table is drawn from its blocks; a cell edits its block', (
    tester,
  ) async {
    final note = _note();
    await tester.runAsync(() => _pumpEditor(tester, note));

    expect(find.byType(TableBlockView), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // Its parts are not rows of the note: the title, the table, a field
    // per cell.
    expect(find.byType(TextField), findsNWidgets(1 + 4));

    await tester.enterText(_field(1, 1), 'two');
    await tester.pump();
    expect(_cell(1, 1).node.blockContent.content, 'two');
    expect(_markdown(), '| A | B |\n| --- | --- |\n| 1 | two |');
  });

  testWidgets('Tab goes through the cells and adds a row at the end', (
    tester,
  ) async {
    final note = _note();
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.tap(find.text('A'));
    await tester.pump();
    expect(_cell(0, 0).focusNode.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_cell(0, 1).focusNode.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_cell(1, 0).focusNode.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    // Past the last cell: a new row of blocks, the caret in its first cell.
    expect(_grid().rowCount, 3);
    expect(_cell(2, 0).focusNode.hasFocus, isTrue);
    expect(
      note.children!.where((n) => n.type == BlockType.tableCell),
      hasLength(6),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await _key(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(_cell(1, 1).focusNode.hasFocus, isTrue);
  });

  testWidgets('Enter goes down a column; the arrows leave the table', (
    tester,
  ) async {
    final note = _note(before: ['before'], after: ['after']);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final blocks = note.children!.length;

    await tester.tap(find.text('B'));
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_cell(1, 1).focusNode.hasFocus, isTrue);
    // No new block: Enter stays in the table.
    expect(note.children, hasLength(blocks));

    await _key(tester, LogicalKeyboardKey.arrowDown);
    final after = _editor.editorBlocks.last;
    expect(after.text, 'after');
    expect(after.focusNode.hasFocus, isTrue);

    // Back up from the block below: the last row.
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(_cell(1, 0).focusNode.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(_editor.editorBlocks[1].text, 'before');
    expect(_editor.editorBlocks[1].focusNode.hasFocus, isTrue);
  });

  testWidgets('Backspace at the start of a cell, or after the table, '
      'merges nothing', (tester) async {
    final note = _note(after: ['after']);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final blocks = note.children!.length;

    await tester.tap(find.text('1'));
    await tester.pump();
    _cell(1, 0).selection = const TextSelection.collapsed(offset: 0);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_markdown(), _md);

    final after = _editor.editorBlocks.last;
    await tester.tap(find.text('after'));
    await tester.pump();
    after.selection = const TextSelection.collapsed(offset: 0);
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(note.children, hasLength(blocks));
    expect(_markdown(), _md);
    expect(after.text, 'after');
  });

  testWidgets('undo takes back a cell edit and a new row', (tester) async {
    final note = _note();
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.enterText(_field(1, 0), 'one');
    await tester.pump();
    await tester.pump();
    _editor.insertTableRow(_table(), 2);
    await tester.pump();
    await tester.pump();
    expect(_grid().rowCount, 3);

    _editor.undo();
    await tester.pump();
    expect(_grid().rowCount, 2);
    expect(_cell(1, 0).text, 'one');
    _editor.undo();
    await tester.pump();
    expect(_markdown(), _md);
  });

  testWidgets('rows and columns are inserted, moved, aligned and deleted', (
    tester,
  ) async {
    final note = _note(table: '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |');
    await tester.runAsync(() => _pumpEditor(tester, note));
    final table = _table();

    _editor.moveTableRow(table, 2, 1);
    await tester.pump();
    expect(_markdown(), '| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |');

    _editor.moveTableColumn(table, 1, 0);
    await tester.pump();
    expect(_markdown(), '| B | A |\n| --- | --- |\n| 4 | 3 |\n| 2 | 1 |');

    _editor.insertTableColumn(table, 1);
    await tester.pump();
    expect(_grid().columnCount, 3);
    expect(_markdown().split('\n').first, '| B | | A |');

    _editor.setTableAlign(table, 2, TableAlign.right);
    await tester.pump();
    expect(_markdown().split('\n')[1], '| --- | --- | ---: |');

    _editor.deleteTableColumn(table, 1);
    _editor.deleteTableRow(table, 1);
    await tester.pump();
    expect(_markdown(), '| B | A |\n| --- | ---: |\n| 2 | 1 |');
    // Nothing is left of what went.
    expect(
      note.children!.where((n) => n.type.isTablePart),
      hasLength(2 + 2 + 4),
    );
    // The header and the last row stay.
    _editor.deleteTableRow(table, 1);
    _editor.deleteTableRow(table, 0);
    await tester.pump();
    expect(_grid().rowCount, 2);

    _editor.removeTable(table);
    await tester.pump();
    expect(
      note.children!.where(
        (n) => n.type.isTablePart || n.type == BlockType.table,
      ),
      isEmpty,
    );
  });

  testWidgets('a cell missing after a merge is made with its own id', (
    tester,
  ) async {
    final note = _note();
    final table = note.children!.firstWhere((n) => n.type == BlockType.table);
    final grid = TableGrid.ofNodes(table, note.children!);
    final missing = grid.cell(1, 1)!;
    note.children!.remove(missing);
    await tester.runAsync(() => _pumpEditor(tester, note));

    expect(_cell(1, 1).node.id, missing.id);
    expect(_cell(1, 1).text, '');
  });

  testWidgets('"/table" puts a table in place of the empty block', (
    tester,
  ) async {
    final note = _note(table: null, after: ['']);
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.tap(find.byType(TextField).at(1));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(1), '/table');
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pump();

    expect(note.children![1].type, BlockType.table);
    expect((_grid().columnCount, _grid().rowCount), (3, 3));
    expect(
      note.children!.where((n) => n.type == BlockType.tableCell),
      hasLength(9),
    );
    // A paragraph follows, to write after the table, and the caret is in
    // the first cell.
    expect(note.children!.last.type, BlockType.paragraph);
    expect(_cell(0, 0).focusNode.hasFocus, isTrue);
  });

  testWidgets('a pasted Markdown table becomes table blocks', (tester) async {
    final note = _note(table: null, after: ['']);
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.tap(find.byType(TextField).at(1));
    await tester.pump();
    const pasted = '| Item | Qty |\n|---|--:|\n| tea | 2 |';
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: pasted,
        selection: TextSelection.collapsed(offset: pasted.length),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(_markdown(), '| Item | Qty |\n| --- | ---: |\n| tea | 2 |');
    expect(note.children!.last.type, BlockType.paragraph);
    expect(find.text('tea'), findsOneWidget);
    expect(_cell(1, 0).focusNode.hasFocus, isTrue);
  });

  testWidgets('find searches the cells', (tester) async {
    final note = _note(table: '| A | xy |\n| --- | --- |\n| y | 2 |');
    await tester.runAsync(() => _pumpEditor(tester, note));

    final matches = _editor.find('y');
    expect(matches, hasLength(2));
  });

  testWidgets('Enter typed on a phone goes down too', (tester) async {
    final note = _note();
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.tap(find.text('1'));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '1\n',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_grid().rowCount, 3);
    expect(_cell(1, 0).text, '1');
    expect(_cell(2, 0).focusNode.hasFocus, isTrue);
  });

  testWidgets('a cell is saved as a block, its tags indexed', (tester) async {
    Future<void> settle({int rounds = 8}) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    final note = _note();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: note),
      ),
    );
    await settle();
    await tester.enterText(find.text('2'), 'two #shop');
    await tester.pump();
    // Saved after a pause in the typing.
    await settle(rounds: 30);

    final rows = await tester.runAsync(
      () => db.rawQuery(
        'SELECT b.type, c.content FROM block b JOIN block_content c '
        "ON c.block_id = b.id WHERE b.type LIKE 'table%'",
      ),
    );
    final tags = await tester.runAsync(
      () => db.rawQuery('SELECT tag FROM block_tags'),
    );
    expect(rows!.where((r) => r['type'] == 'tableCell'), hasLength(4));
    expect(rows.where((r) => r['type'] == 'tableRow'), hasLength(2));
    expect(rows.where((r) => r['type'] == 'tableColumn'), hasLength(2));
    expect(rows.map((r) => r['content']), contains('two #shop'));
    expect(tags!.map((t) => t['tag']), ['shop']);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  test('Markdown export writes the table from its blocks', () {
    final note = _note(before: ['Before'], after: ['After']);
    final md = MarkdownExporter.note(note.children!);
    expect(md, contains('Before\n\n$_md\n\nAfter'));
  });

  test('a Markdown table is read as one table block, rows ending it', () {
    final parsed = MarkdownParser.parse(
      '# Shop\n\nBefore\n\n| Item | Qty |\n|:--|--:|\n| tea | 2 |\n'
      '| coffee | 1 |\n\nAfter\n',
    );
    final table = parsed.blocks.firstWhere((b) => b.type == BlockType.table);
    expect(
      table.text,
      '| Item | Qty |\n| :--- | ---: |\n| tea | 2 |\n| coffee | 1 |',
    );
  });
}
