import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/find_replace.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/widgets/find_replace_bar.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_versions.dart';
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
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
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

/// A saved note "Plan" with these paragraphs, and its node for the editor.
Future<BlockNode> _note(List<String> paragraphs) async {
  await _row('n', 'note', 'Plan');
  await _row('n-t', 'heading1', 'Plan', parentId: 'n', order: 0);
  final node = _node('n', BlockType.note, 'Plan', 0);
  node.children!.add(_node('n-t', BlockType.heading1, 'Plan', 0));
  for (var i = 0; i < paragraphs.length; i++) {
    await _row(
      'n-${i + 1}',
      'paragraph',
      paragraphs[i],
      parentId: 'n',
      order: i + 1.0,
    );
    node.children!.add(
      _node('n-${i + 1}', BlockType.paragraph, paragraphs[i], i + 1.0),
    );
  }
  return node;
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<void> _ctrlF(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pump();
}

/// The editable fields of the note's blocks (not the bar's).
List<TextEditingController> _blockControllers(WidgetTester tester) => [
  for (final field in tester.widgetList<EditableText>(
    find.byType(EditableText),
  ))
    if (field.controller is CustomTextController) field.controller,
];

/// The pieces of the note's text drawn with a background: the occurrences
/// found, with the current one in the primary colour.
List<(String, bool)> _highlighted(WidgetTester tester) {
  final context = tester.element(find.byType(Editor));
  final primary = Theme.of(context).colorScheme.primary;
  final found = <(String, bool)>[];
  for (final c in _blockControllers(tester)) {
    final span = c.buildTextSpan(context: context, withComposing: false);
    span.visitChildren((s) {
      if (s is TextSpan && s.style?.backgroundColor != null) {
        found.add((s.text ?? '', s.style!.backgroundColor == primary));
      }
      return true;
    });
  }
  return found;
}

String _status(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('find-status'))).data ?? '';

Future<String?> _text(String id) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  return rows.isEmpty ? null : rows.single['content'] as String?;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('FindReplace', () {
    test('finds every occurrence in reading order, ignoring case', () {
      final matches = FindReplace.find(['Cat cat', 'no', 'a CAT'], 'cat');
      expect(matches, const [
        FindMatch(0, 0, 3),
        FindMatch(0, 4, 7),
        FindMatch(2, 2, 5),
      ]);
    });

    test('can match the case', () {
      expect(FindReplace.find(['Cat cat'], 'cat', caseSensitive: true), const [
        FindMatch(0, 4, 7),
      ]);
    });

    test('takes the query as plain text, not a pattern', () {
      expect(FindReplace.find(['a.b axb (x)'], 'a.b'), const [
        FindMatch(0, 0, 3),
      ]);
      expect(FindReplace.find(['a.b axb (x)'], '(x)'), const [
        FindMatch(0, 8, 11),
      ]);
      expect(FindReplace.find(['[[Note]]'], '[['), const [FindMatch(0, 0, 2)]);
    });

    test('finds nothing for an empty query, and no overlaps', () {
      expect(FindReplace.find(['abc'], ''), isEmpty);
      expect(FindReplace.find(['aaa'], 'aa'), const [FindMatch(0, 0, 2)]);
    });

    test('replaces one or all, taking the replacement as it is', () {
      expect(
        FindReplace.replaceOne('one two one', const FindMatch(0, 8, 11), '1'),
        'one two 1',
      );
      expect(FindReplace.replaceAll('One one', 'one', r'$1\'), r'$1\ $1\');
      expect(
        FindReplace.replaceAll('One one', 'one', 'x', caseSensitive: true),
        'One x',
      );
    });

    test('goes on from a position, wrapping to the first', () {
      const matches = [FindMatch(0, 0, 1), FindMatch(1, 4, 5)];
      expect(FindReplace.indexFrom(matches, 0, 1), 1);
      expect(FindReplace.indexFrom(matches, 1, 4), 1);
      expect(FindReplace.indexFrom(matches, 1, 5), 0);
      expect(FindReplace.indexFrom(const [], 0, 0), -1);
    });
  });

  group('highlights in a block', () {
    testWidgets('keep the style of a link under the background', (
      tester,
    ) async {
      final controller = CustomTextController(HeaderState())
        ..text = 'see [[Plan]] now';
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      controller.setHighlights([(6, 10)], 0);
      final pieces = <TextSpan>[];
      controller
          .buildTextSpan(context: context, withComposing: false)
          .visitChildren((s) {
            if (s is TextSpan && s.text != null) pieces.add(s);
            return true;
          });
      expect(pieces.map((s) => s.text).join(), 'see [[Plan]] now');
      final found = pieces.singleWhere((s) => s.style?.backgroundColor != null);
      expect(found.text, 'Plan');
      expect(found.style!.decoration, TextDecoration.underline);
    });
  });

  group('the find bar', () {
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

    testWidgets('finds as you type and moves between occurrences', (
      tester,
    ) async {
      late BlockNode node;
      await tester.runAsync(
        () async => node = await _note(['an apple', 'Apple pie', 'pear']),
      );
      await tester.pumpWidget(_app(Editor(node: node)));
      await _settle(tester);

      await tester.tap(find.byType(TextField).at(1));
      await tester.pump();
      await _ctrlF(tester);
      await tester.pump();
      expect(find.byType(FindReplaceBar), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('find-query')), 'apple');
      await tester.pump();
      expect(_status(tester), '1 of 2');
      expect(_highlighted(tester), [('apple', true), ('Apple', false)]);

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(_status(tester), '2 of 2');
      expect(_highlighted(tester), [('apple', false), ('Apple', true)]);

      // Shift+Enter goes back.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      expect(_status(tester), '1 of 2');

      await tester.tap(find.byKey(const ValueKey('find-case')));
      await tester.pump();
      expect(_status(tester), '1 of 1');
      expect(_highlighted(tester), [('apple', true)]);

      await tester.enterText(find.byKey(const ValueKey('find-query')), 'kiwi');
      await tester.pump();
      expect(_status(tester), 'No results');
      expect(_highlighted(tester), isEmpty);

      // Escape closes the bar and takes the highlights away.
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'pear');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(FindReplaceBar), findsNothing);
      expect(_highlighted(tester), isEmpty);
      // The caret is left on what was found.
      final pear = _blockControllers(tester).last;
      expect(
        pear.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );

      await tester.pump(const Duration(seconds: 3));
      await _settle(tester);
    });

    testWidgets('replaces one occurrence, then the next one', (tester) async {
      late BlockNode node;
      await tester.runAsync(() async => node = await _note(['a cat, a cat']));
      await tester.pumpWidget(_app(Editor(node: node)));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('open-find')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'cat');
      await tester.tap(find.byKey(const ValueKey('find-toggle-replace')));
      await tester.pump();
      // The replacement holds the searched text: it is not found again.
      await tester.enterText(
        find.byKey(const ValueKey('find-replacement')),
        'big cat',
      );
      await tester.tap(find.byKey(const ValueKey('replace-one')));
      await tester.pump();
      await tester.pump();

      expect(_blockControllers(tester).last.text, 'a big cat, a cat');
      expect(_status(tester), '2 of 2');
      expect(_highlighted(tester).where((h) => h.$2).single.$1, 'cat');

      await tester.pump(const Duration(seconds: 3));
      await _settle(tester);
    });

    testWidgets('replaces all in one step, keeps a version, and undoes', (
      tester,
    ) async {
      late BlockNode node;
      await tester.runAsync(
        () async =>
            node = await _note(['one fish', 'two fish', '`fish` in code']),
      );
      node.children!.last.type = BlockType.code;
      // The database holds the note as the editor opens it.
      await tester.runAsync(() async {
        final db = await BlockDatabase.instance.database;
        await db.update(
          'block',
          {'type': BlockType.code.name},
          where: 'id = ?',
          whereArgs: [node.children!.last.id],
        );
      });
      await tester.pumpWidget(_app(Editor(node: node)));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('open-find')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'fish');
      await tester.tap(find.byKey(const ValueKey('find-toggle-replace')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('find-replacement')),
        'cat',
      );
      await tester.pump();
      expect(_status(tester), '1 of 3');

      await tester.tap(find.byKey(const ValueKey('replace-all')));
      await _settle(tester, rounds: 40);

      expect(_blockControllers(tester).map((c) => c.text).skip(1), [
        'one cat',
        'two cat',
        '`cat` in code',
      ]);
      expect(find.text('3 occurrences replaced'), findsOneWidget);
      expect(_status(tester), 'No results');

      await tester.runAsync(() async {
        final versions = await NoteVersions.instance.list('n');
        final kept = versions.firstWhere(
          (v) => v.reason == NoteVersions.reasonBeforeReplace,
        );
        final blocks = await NoteVersions.instance.blocksOf(kept.id);
        expect(blocks.map((b) => b.text), [
          'Plan',
          'one fish',
          'two fish',
          '`fish` in code',
        ]);
      });

      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(_blockControllers(tester).map((c) => c.text).skip(1), [
        'one fish',
        'two fish',
        '`fish` in code',
      ]);
      await tester.pump();
      expect(_status(tester), '1 of 3');

      // The autosave writes the text back.
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester, rounds: 20);
      await tester.runAsync(() async {
        expect(await _text('n-1'), 'one fish');
      });
    });
  });
}
