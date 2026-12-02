import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Step 3 of the nesting design (`docs/NESTING_DESIGN.md` §2.3, §4.4):
/// folding (FR-3.29).
late Database db;

BlockNode _node(
  String id,
  BlockType type,
  String text,
  double order, {
  String parent = 'n',
}) {
  final now = DateTime(2026);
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

/// The texts of the fields shown.
List<String> _shown(WidgetTester tester) => [
  for (final f in tester.widgetList<TextField>(find.byType(TextField)))
    f.controller!.text,
];

List<BlockNode> _blocks() => [
  _node('t', BlockType.heading1, 'Plan', 0),
  _node('h', BlockType.heading2, 'Part one', 1),
  _node('a', BlockType.paragraph, 'alpha', 2),
  _node('a1', BlockType.paragraph, 'alpha one', 0, parent: 'a'),
  _node('a2', BlockType.paragraph, 'alpha two', 1, parent: 'a'),
  _node('b', BlockType.paragraph, 'beta', 3),
  _node('h2', BlockType.heading2, 'Part two', 4),
  _node('c', BlockType.paragraph, 'gamma', 5),
];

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

  Future<BlockNode> open(WidgetTester tester, {BlockNode? note}) async {
    if (note == null) {
      note = _node('n', BlockType.note, 'Plan', 0);
      note.children!.addAll(_blocks());
    }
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

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 6);
  }

  testWidgets('a block folds its children, a heading its section', (
    tester,
  ) async {
    await open(tester);
    // The title never folds; a block with children and headings do.
    expect(find.byKey(const ValueKey('fold-t')), findsNothing);
    expect(find.byKey(const ValueKey('fold-b')), findsNothing);
    expect(find.byKey(const ValueKey('fold-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('fold-h')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fold-a')));
    await tester.pump();
    expect(_shown(tester), [
      'Plan',
      'Part one',
      'alpha',
      'beta',
      'Part two',
      'gamma',
    ]);
    expect(find.text('+2'), findsOneWidget);

    // The heading folds up to the next heading of its level.
    await tester.tap(find.byKey(const ValueKey('fold-h')));
    await tester.pump();
    expect(_shown(tester), ['Plan', 'Part one', 'Part two', 'gamma']);
    expect(find.text('+4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fold-h')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('fold-a')));
    await tester.pump();
    expect(_shown(tester).length, 8);
    await close(tester);
  });

  testWidgets('Ctrl+. folds; Enter on a folded block adds after it', (
    tester,
  ) async {
    final note = await open(tester);
    await tester.tap(find.text('alpha'));
    await tester.pump();
    final field = tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.controller!.text == 'alpha');
    field.controller!.selection = const TextSelection.collapsed(offset: 5);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_shown(tester), isNot(contains('alpha one')));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    final ids = [for (final b in note.children!) b.id];
    final added = note.children!.firstWhere(
      (b) => !_blocks().map((x) => x.id).contains(b.id),
    );
    // After alpha's children, as alpha's sibling.
    expect(ids.indexOf(added.id), ids.indexOf('a2') + 1);
    expect(added.parentId, 'n');
    await close(tester);
  });

  testWidgets('showing a hidden block unfolds what hides it', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('fold-h')));
    await tester.pump();
    expect(_shown(tester), isNot(contains('alpha two')));
    final state = tester.state<RichTextEditorState>(
      find.byType(RichTextEditor),
    );
    // Not awaited: it waits for frames, which only the pumps below draw.
    state.scrollToBlock('a2');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_shown(tester), contains('alpha two'));
    await close(tester);
  });

  testWidgets('a fold is saved and comes back when the note opens', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('fold-a')));
    await tester.pump();
    // The autosave runs 2 s after a change.
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await tester.runAsync(() async {
      final value = await BlockPropertyDatabase.getValue(
        db,
        'a',
        BlockPropertyDatabase.keyCollapsed,
      );
      expect(value, '1');
    });
    await close(tester);

    // Opened again from the database.
    late BlockNode note;
    await tester.runAsync(() async {
      final rows = await BlockDatabase.instance.getBlocksByNoteId('n');
      note = BlockNode(
        id: 'n',
        parentId: null,
        type: BlockType.note,
        order: 0,
        blockContent: await BlockContentDatabase.instance.selectBlockContent(
          'n',
        ),
        children: [
          for (final b in rows)
            BlockNode.fromBlockAndContent(
              b,
              await BlockContentDatabase.instance.selectBlockContent(b.id),
            ),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
    });
    await open(tester, note: note);
    expect(_shown(tester), isNot(contains('alpha one')));
    expect(find.text('+2'), findsOneWidget);

    // Unfolded, the property goes.
    await tester.tap(find.byKey(const ValueKey('fold-a')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await tester.runAsync(() async {
      expect(
        await BlockPropertyDatabase.getValue(
          db,
          'a',
          BlockPropertyDatabase.keyCollapsed,
        ),
        isNull,
      );
    });
    await close(tester);
  });
}
