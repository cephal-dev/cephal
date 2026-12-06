import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/formatters/empty_backspace.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : 'n',
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: text,
      createdAt: now,
      updatedAt: now,
    ),
    children: type == BlockType.note ? [] : null,
    createdAt: now,
    updatedAt: now,
  );
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Backspace in an empty block on iOS, whose keyboard sends no key event
/// there (#164): the block holds an invisible sentinel while it has the focus.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    EmptyBackspace.enabledForTesting = true;
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    EmptyBackspace.enabledForTesting = null;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  /// A note with a title, a line of text and an empty line; returns it.
  Future<BlockNode> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = _node('n', BlockType.note, 'Plan', 0);
    node.children!
      ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
      ..add(_node('n-1', BlockType.paragraph, 'first', 1))
      ..add(_node('n-2', BlockType.paragraph, '', 2));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);
    return node;
  }

  TextField field(WidgetTester tester, int index) =>
      tester.widget<TextField>(find.byType(TextField).at(index));

  /// Focuses the empty line (the third field).
  Future<void> focusEmpty(WidgetTester tester) async {
    await tester.tap(find.byType(TextField).at(2));
    await _settle(tester);
  }

  testWidgets('an empty block holds the sentinel only while it has the focus', (
    tester,
  ) async {
    final node = await open(tester);
    await focusEmpty(tester);
    expect(field(tester, 2).controller!.text, EmptyBackspace.sentinel);
    expect(field(tester, 2).controller!.selection.baseOffset, 1);
    // The note never sees it.
    expect(node.children![2].blockContent.content, '');

    await tester.tap(find.byType(TextField).at(1));
    await _settle(tester);
    expect(field(tester, 2).controller!.text, '');
    expect(node.children![2].blockContent.content, '');
  });

  testWidgets('Backspace over the sentinel deletes the empty block', (
    tester,
  ) async {
    final node = await open(tester);
    await focusEmpty(tester);
    // What iOS sends when Backspace deletes the sentinel.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(selection: TextSelection.collapsed(offset: 0)),
    );
    await _settle(tester);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(node.children!.map((c) => c.id), ['n-t', 'n-1']);
  });

  testWidgets('typing replaces the sentinel', (tester) async {
    final node = await open(tester);
    await focusEmpty(tester);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '${EmptyBackspace.sentinel}a',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await _settle(tester);
    expect(field(tester, 2).controller!.text, 'a');
    expect(field(tester, 2).controller!.selection.baseOffset, 1);
    expect(node.children![2].blockContent.content, 'a');

    // Emptied again by hand: the sentinel comes back, the block stays.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(selection: TextSelection.collapsed(offset: 0)),
    );
    await _settle(tester);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(field(tester, 2).controller!.text, EmptyBackspace.sentinel);
    expect(node.children![2].blockContent.content, '');
  });

  testWidgets('a Markdown shortcut typed in an empty block still works', (
    tester,
  ) async {
    final node = await open(tester);
    await focusEmpty(tester);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '${EmptyBackspace.sentinel}- ',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await _settle(tester);
    expect(node.children![2].type, BlockType.listItem);
    expect(node.children![2].blockContent.content, '');
  });

  test('strip moves the selection with the text', () {
    final value = EmptyBackspace.strip(
      const TextEditingValue(
        text: '${EmptyBackspace.sentinel}ab',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
      ),
    );
    expect(value.text, 'ab');
    expect(
      value.selection,
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
  });
}
