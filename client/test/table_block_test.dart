import 'package:Cephal/editor/blocks/table.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _note(List<(BlockType, String)> blocks) => BlockNode(
  id: 'n1',
  parentId: null,
  type: BlockType.note,
  order: 0,
  blockContent: BlockNode.NoteFromScratch(0).blockContent,
  children: [
    BlockNode.heading1FromScratch(0)..blockContent.content = 'Title',
    for (final (type, text) in blocks)
      BlockNode.paragraphFromScratch(1)
        ..type = type
        ..blockContent.content = text,
  ],
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

final _editor = GlobalKey<RichTextEditorState>();

Future<void> _pumpEditor(WidgetTester tester, BlockNode note) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: RichTextEditor(key: _editor, node: note)),
    ),
  );
  await tester.pump();
}

TableBlockViewState _view(WidgetTester tester) =>
    tester.state<TableBlockViewState>(find.byType(TableBlockView));

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

const _md = '| A | B |\n| --- | --- |\n| 1 | 2 |';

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

  testWidgets('a table is drawn as its cells, and a cell edits the block', (
    tester,
  ) async {
    final note = _note([(BlockType.table, _md)]);
    await tester.runAsync(() => _pumpEditor(tester, note));

    expect(find.byType(TableBlockView), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    await tester.enterText(
      find.byKey(ValueKey('table-cell-${note.children![1].id}-1-1')),
      'two',
    );
    await tester.pump();
    expect(
      note.children![1].blockContent.content,
      '| A | B |\n| --- | --- |\n| 1 | two |',
    );
  });

  testWidgets('Tab goes through the cells and adds a row at the end', (
    tester,
  ) async {
    final note = _note([(BlockType.table, _md)]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final view = _view(tester);

    await tester.tap(find.text('A'));
    await tester.pump();
    expect(view.focusNodeAt(0, 0).hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(view.focusNodeAt(0, 1).hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(view.focusNodeAt(1, 0).hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    // Past the last cell: a new row, the caret in its first cell.
    expect(view.model.bodyRows, 2);
    expect(view.focusNodeAt(2, 0).hasFocus, isTrue);
    expect(
      TableModel.parse(note.children![1].blockContent.content!).bodyRows,
      2,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await _key(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(view.focusNodeAt(1, 1).hasFocus, isTrue);
  });

  testWidgets('Enter goes down a column; the arrows leave the table', (
    tester,
  ) async {
    final note = _note([
      (BlockType.paragraph, 'before'),
      (BlockType.table, _md),
      (BlockType.paragraph, 'after'),
    ]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final view = _view(tester);

    await tester.tap(find.text('B'));
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    expect(view.focusNodeAt(1, 1).hasFocus, isTrue);
    // No new block: Enter stays in the table.
    expect(note.children, hasLength(4));

    await _key(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final after = _editor.currentState!.editorBlocks[3];
    expect(after.focusNode.hasFocus, isTrue);

    // Back up from the block below: the last row.
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(view.focusNodeAt(1, 0).hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_editor.currentState!.editorBlocks[1].focusNode.hasFocus, isTrue);
  });

  testWidgets('Backspace at the start of a cell or of the block below '
      'merges nothing', (tester) async {
    final note = _note([
      (BlockType.table, _md),
      (BlockType.paragraph, 'after'),
    ]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final view = _view(tester);

    await tester.tap(find.text('1'));
    await tester.pump();
    view.controllerAt(1, 0).selection = const TextSelection.collapsed(
      offset: 0,
    );
    await _key(tester, LogicalKeyboardKey.backspace);
    expect(note.children![1].blockContent.content, _md);
    expect(note.children, hasLength(3));
  });

  testWidgets('undo brings the table back as it was', (tester) async {
    final note = _note([(BlockType.table, _md)]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final view = _view(tester);

    await tester.enterText(
      find.byKey(ValueKey('table-cell-${note.children![1].id}-1-0')),
      'one',
    );
    await tester.pump();
    await tester.pump();
    expect(view.model.cells[1][0], 'one');

    _editor.currentState!.undo();
    await tester.pump();
    expect(note.children![1].blockContent.content, _md);
    expect(view.model.cells[1][0], '1');
    expect(view.controllerAt(1, 0).text, '1');
  });

  testWidgets('"/table" puts a table in place of the empty block', (
    tester,
  ) async {
    final note = _note([(BlockType.paragraph, '')]);
    await tester.runAsync(() => _pumpEditor(tester, note));

    await tester.tap(find.byType(TextField).at(1));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(1), '/table');
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pump();

    final table = note.children![1];
    expect(table.type, BlockType.table);
    final model = TableModel.parse(table.blockContent.content!);
    expect((model.columns, model.bodyRows), (3, 2));
    // A paragraph follows, to write after the table, and the caret is in
    // the first cell.
    expect(note.children!.last.type, BlockType.paragraph);
    expect(_view(tester).focusNodeAt(0, 0).hasFocus, isTrue);
  });

  testWidgets('a pasted Markdown table becomes a table block', (tester) async {
    final note = _note([(BlockType.paragraph, '')]);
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

    expect(note.children![1].type, BlockType.table);
    expect(
      note.children![1].blockContent.content,
      '| Item | Qty |\n| --- | ---: |\n| tea | 2 |',
    );
    expect(note.children!.last.type, BlockType.paragraph);
    expect(find.text('tea'), findsOneWidget);
    expect(_view(tester).focusNodeAt(1, 0).hasFocus, isTrue);
  });

  testWidgets('find highlights the text in its cell', (tester) async {
    final note = _note([
      (BlockType.table, '| A | x\\|y |\n| --- | --- |\n| y | 2 |'),
    ]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final editor = _editor.currentState!;
    final view = _view(tester);

    final matches = editor.find('y', caseSensitive: false);
    expect(matches, hasLength(2));
    editor.showFound(matches, 1);
    await tester.pump();
    expect(view.controllerAt(0, 1).highlights, [(2, 3)]);
    expect(view.controllerAt(1, 0).highlights, [(0, 1)]);
    expect(view.controllerAt(1, 0).currentHighlight, 0);
    expect(view.controllerAt(0, 0).highlights, isEmpty);
  });

  testWidgets('Enter typed on a phone goes down too', (tester) async {
    final note = _note([(BlockType.table, _md)]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    final view = _view(tester);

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
    expect(view.model.bodyRows, 2);
    expect(view.controllerAt(1, 0).text, '1');
    expect(view.focusNodeAt(2, 0).hasFocus, isTrue);
  });

  test('a Markdown table is read as a table block and written back', () {
    final parsed = MarkdownParser.parse(
      '# Shop\n\nBefore\n\n| Item | Qty |\n|:--|--:|\n| tea | 2 |\n'
      '| coffee | 1 |\n\nAfter\n',
    );
    final blocks = parsed.blocks;
    final table = blocks.firstWhere((b) => b.type == BlockType.table);
    expect(
      table.text,
      '| Item | Qty |\n| :--- | ---: |\n| tea | 2 |\n| coffee | 1 |',
    );
    expect(blocks.map((b) => b.type), [
      BlockType.heading1,
      BlockType.paragraph,
      BlockType.table,
      BlockType.paragraph,
    ]);

    final note = _note([(BlockType.table, table.text)]);
    final md = MarkdownExporter.note(note.children!);
    expect(md, contains('\n\n| Item | Qty |\n| :--- | ---: |\n'));
  });
}
