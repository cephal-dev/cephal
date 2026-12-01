import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _row(
  String id,
  String type,
  String? content, {
  String? parentId,
  double order = 1,
  int updated = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': updated,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': updated,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content ?? '', id],
  );
}

BlockNode _node(String id, BlockType type, String text, double order) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: null,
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

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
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
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('Ctrl+B, I and E style the selection, a second press undoes it', (
    tester,
  ) async {
    late BlockNode node;
    await tester.runAsync(() async {
      await _row('n', 'note', 'Plan', order: 0);
      await _row('n-t', 'heading1', 'Plan', parentId: 'n', order: 0);
      await _row('n-1', 'paragraph', 'one word', parentId: 'n');
      node = _node('n', BlockType.note, 'Plan', 0);
      node.children!
        ..add(_node('n-t', BlockType.heading1, 'Plan', 0))
        ..add(_node('n-1', BlockType.paragraph, 'one word', 1));
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: node),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('one word'));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField).at(1));
    final controller = field.controller!;
    controller.selection = const TextSelection(baseOffset: 4, extentOffset: 8);
    await tester.pump();

    await _ctrl(tester, LogicalKeyboardKey.keyB);
    expect(controller.text, 'one **word**');
    await _ctrl(tester, LogicalKeyboardKey.keyI);
    expect(controller.text, 'one ***word***');
    await _ctrl(tester, LogicalKeyboardKey.keyB);
    expect(controller.text, 'one *word*');
    await _ctrl(tester, LogicalKeyboardKey.keyI);
    expect(controller.text, 'one word');
    await _ctrl(tester, LogicalKeyboardKey.keyE);
    expect(controller.text, 'one `word`');
    await _ctrl(tester, LogicalKeyboardKey.keyE);
    expect(controller.text, 'one word');

    // Strikethrough and highlight take Shift (FR-3.26); Ctrl+X alone is cut.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _ctrl(tester, LogicalKeyboardKey.keyX);
    expect(controller.text, 'one ~~word~~');
    await _ctrl(tester, LogicalKeyboardKey.keyH);
    expect(controller.text, 'one ~~==word==~~');
    await _ctrl(tester, LogicalKeyboardKey.keyH);
    expect(controller.text, 'one ~~word~~');
    await _ctrl(tester, LogicalKeyboardKey.keyX);
    expect(controller.text, 'one word');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    // The title is what links point to: it is never styled.
    final title = tester.widget<TextField>(find.byType(TextField).first);
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    title.controller!.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 4,
    );
    await _ctrl(tester, LogicalKeyboardKey.keyB);
    expect(title.controller!.text, 'Plan');

    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 8);
  });

  test('the last change of a note is the latest of its blocks', () async {
    await _row('a', 'note', 'A', updated: 10);
    await _row('a-1', 'paragraph', 'x', parentId: 'a', updated: 40);
    await _row('a-2', 'paragraph', 'y', parentId: 'a', updated: 30);
    await _row('b', 'note', 'B', updated: 20);
    // The text was changed after its block row.
    await db.update(
      'block_content',
      {'updated_at': 90},
      where: 'block_id = ?',
      whereArgs: ['a-2'],
    );

    final changes = await BlockDatabase.instance.lastChildChanges([
      'a',
      'b',
      'missing',
    ]);
    expect(changes.keys, ['a']);
    expect(changes['a']!.millisecondsSinceEpoch, 90);
  });
}
