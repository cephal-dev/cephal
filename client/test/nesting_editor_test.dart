import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Step 2 of the nesting design (`docs/NESTING_DESIGN.md` §4, FR-3.28):
/// nesting blocks in the editor.
late Database db;

BlockNode _node(
  String id,
  BlockType type,
  String text,
  double order, {
  String parent = 'n',
}) {
  final now = DateTime.now();
  return BlockNode(
    id: id,
    parentId: type == BlockType.note ? null : parent,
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

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool control = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump();
}

/// The note as `text@depth` per block, in order.
List<String> _tree(BlockNode note) {
  final depth = <String, int>{};
  return [
    for (final b in note.children!)
      () {
        final d = b.parentId == 'n' ? 0 : depth[b.parentId]! + 1;
        depth[b.id] = d;
        return '${b.blockContent.content}@$d';
      }(),
  ];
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

  Future<BlockNode> open(
    WidgetTester tester, {
    List<BlockNode>? blocks,
  }) async {
    final note = _node('n', BlockType.note, 'Plan', 0);
    note.children!.addAll(
      blocks ??
          [
            _node('t', BlockType.heading1, 'Plan', 0),
            _node('a', BlockType.paragraph, 'alpha', 1),
            _node('b', BlockType.paragraph, 'beta', 2),
            _node('c', BlockType.paragraph, 'gamma', 3),
          ],
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Editor(node: note),
      ),
    );
    await _settle(tester);
    return note;
  }

  Future<void> focus(WidgetTester tester, String text, {int? at}) async {
    await tester.tap(find.text(text));
    await tester.pump();
    final field = tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.controller!.text == text);
    field.controller!.selection = TextSelection.collapsed(
      offset: at ?? text.length,
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 6);
  }

  testWidgets('Tab nests under the previous sibling, Shift+Tab takes out', (
    tester,
  ) async {
    final note = await open(tester);

    // The block after the title cannot be nested: the title holds none.
    await focus(tester, 'alpha');
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@0', 'gamma@0']);

    await focus(tester, 'beta');
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@1', 'gamma@0']);
    expect(
      find.byKey(const ValueKey('nested-b')),
      findsOneWidget,
      reason: 'a nested block is drawn indented',
    );

    await focus(tester, 'gamma');
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@1', 'gamma@2']);

    // Shift+Tab on beta: gamma comes with it.
    await focus(tester, 'beta');
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@0', 'gamma@1']);

    // Undo puts the structure back, one step per change.
    await _key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@1', 'gamma@2']);
    await close(tester);
  });

  testWidgets('Shift+Tab keeps the younger siblings with the old parent', (
    tester,
  ) async {
    final note = await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.paragraph, 'alpha', 1),
        _node('b', BlockType.paragraph, 'beta', 0, parent: 'a'),
        _node('c', BlockType.paragraph, 'gamma', 1, parent: 'a'),
        _node('d', BlockType.paragraph, 'delta', 2),
      ],
    );
    await focus(tester, 'beta');
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(_tree(note), [
      'Plan@0',
      'alpha@0',
      'gamma@1',
      'beta@0',
      'delta@0',
    ]);
    await close(tester);
  });

  testWidgets('Enter: first child of a parent, outdent on an empty nested', (
    tester,
  ) async {
    final note = await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.paragraph, 'alpha', 1),
        _node('b', BlockType.paragraph, 'beta', 0, parent: 'a'),
      ],
    );
    await focus(tester, 'alpha');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_tree(note), ['Plan@0', 'alpha@0', '@1', 'beta@1']);

    // Enter on that empty nested block takes it out.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_tree(note).first, 'Plan@0');
    expect(_tree(note), contains('@0'));
    expect(_tree(note).where((t) => t == '@1'), isEmpty);
    await close(tester);
  });

  testWidgets('Backspace on an empty parent: its children take its place', (
    tester,
  ) async {
    final note = await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.paragraph, 'alpha', 1),
        _node('e', BlockType.paragraph, '', 0, parent: 'a'),
        _node('b', BlockType.paragraph, 'beta', 0, parent: 'e'),
        _node('c', BlockType.paragraph, 'gamma', 1, parent: 'e'),
      ],
    );
    final empty = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList()[2];
    await tester.tap(find.byWidget(empty));
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.backspace);
    // It looks for references to the block first (FR-5.14).
    await _settle(tester);
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@1', 'gamma@1']);
    await close(tester);
  });

  testWidgets('a merge hands the children to the block merged into', (
    tester,
  ) async {
    final note = await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.paragraph, 'alpha', 1),
        _node('b', BlockType.paragraph, 'beta', 2),
        _node('c', BlockType.paragraph, 'gamma', 0, parent: 'b'),
      ],
    );
    await focus(tester, 'beta', at: 0);
    await _key(tester, LogicalKeyboardKey.backspace);
    await _settle(tester);
    expect(_tree(note), ['Plan@0', 'alphabeta@0', 'gamma@1']);
    await close(tester);
  });

  testWidgets('moving a block takes its children and stays among siblings', (
    tester,
  ) async {
    final note = await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.paragraph, 'alpha', 1),
        _node('a1', BlockType.paragraph, 'alpha one', 0, parent: 'a'),
        _node('b', BlockType.paragraph, 'beta', 2),
        _node('b1', BlockType.paragraph, 'beta one', 0, parent: 'b'),
      ],
    );
    await focus(tester, 'beta');
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true, control: true);
    expect(_tree(note), [
      'Plan@0',
      'beta@0',
      'beta one@1',
      'alpha@0',
      'alpha one@1',
    ]);
    // Up again: the title stays first.
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true, control: true);
    expect(_tree(note).take(2), ['Plan@0', 'beta@0']);

    // The first child moved up goes out, before its parent.
    await focus(tester, 'alpha one');
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true, control: true);
    expect(_tree(note), [
      'Plan@0',
      'beta@0',
      'beta one@1',
      'alpha one@0',
      'alpha@0',
    ]);
    await close(tester);
  });

  testWidgets('numbered items count among their siblings', (tester) async {
    await open(
      tester,
      blocks: [
        _node('t', BlockType.heading1, 'Plan', 0),
        _node('a', BlockType.numberedItem, 'one', 1),
        _node('a1', BlockType.numberedItem, 'one a', 0, parent: 'a'),
        _node('a2', BlockType.numberedItem, 'one b', 1, parent: 'a'),
        _node('b', BlockType.numberedItem, 'two', 2),
      ],
    );
    expect(find.byKey(const ValueKey('list-marker-a1')), findsOneWidget);
    String marker(String id) =>
        tester.widget<Text>(find.byKey(ValueKey('list-marker-$id'))).data!;
    expect(['a', 'a1', 'a2', 'b'].map(marker), ['1.', '1.', '2.', '2.']);
    await close(tester);
  });

  testWidgets('the save writes the parents', (tester) async {
    final note = await open(tester);
    await focus(tester, 'beta');
    await _key(tester, LogicalKeyboardKey.tab);
    await focus(tester, 'gamma');
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    // The autosave runs 2 s after the last change.
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await tester.runAsync(() async {
      final parents = {
        for (final r in await db.query('block', where: 'parent_id IS NOT NULL'))
          r['id']: r['parent_id'],
      };
      expect(parents['b'], 'a');
      expect(parents['c'], 'b');
      expect(parents['a'], 'n');
      final loaded = await BlockDatabase.instance.getBlocksByNoteId('n');
      expect(loaded.map((b) => b.id), ['t', 'a', 'b', 'c']);
    });
    expect(_tree(note), ['Plan@0', 'alpha@0', 'beta@1', 'gamma@2']);
    await close(tester);
  });
}
