import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'dart:io';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/editor/widgets/slash_menu_overlay.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

BlockNode _note(List<(BlockType, String)> blocks, {String id = 'n1'}) =>
    BlockNode(
      id: id,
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

Future<void> _pumpEditor(WidgetTester tester, BlockNode note) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: RichTextEditor(node: note)),
    ),
  );
  await tester.pump();
}

/// A label inside the slash menu (the title field also has a "Heading 1" hint).
Finder _inMenu(String label) => find.descendant(
  of: find.byType(SlashMenuOverlay),
  matching: find.text(label),
);

Finder _field(int index) => find.byType(TextField).at(index);

Future<void> _type(WidgetTester tester, int field, String text) async {
  await tester.tap(_field(field));
  await tester.pump();
  await tester.enterText(_field(field), text);
  await tester.pump();
}

Future<void> _enter(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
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
        version: 8,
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

  testWidgets('list bullets and numbers line up with paragraph text', (
    tester,
  ) async {
    final note = _note([
      (BlockType.paragraph, 'A paragraph'),
      (BlockType.listItem, 'first bullet'),
      (BlockType.listItem, 'second bullet'),
      for (var i = 1; i <= 10; i++) (BlockType.numberedItem, 'item $i'),
      (BlockType.paragraph, 'After the list'),
    ]);
    await tester.runAsync(() => _pumpEditor(tester, note));
    await tester.pump();

    final children = note.children!;
    Rect fieldOf(int i) => tester.getRect(_field(i));
    Rect markerOf(int i) =>
        tester.getRect(find.byKey(ValueKey('list-marker-${children[i].id}')));

    final paragraph = fieldOf(1);
    final bullet = fieldOf(2);
    final numbered = fieldOf(4);
    // The bullet and the number start where paragraph text starts.
    expect(markerOf(2).left, paragraph.left);
    expect(markerOf(4).left, paragraph.left);
    // The text of both kinds of list is indented, by the same amount.
    expect(bullet.left, greaterThan(paragraph.left));
    expect(numbered.left, bullet.left);
    // A two-digit number does not run into its text.
    expect(markerOf(13).right, lessThanOrEqualTo(fieldOf(13).left));
    // The marker sits on the first line of its text.
    expect((markerOf(2).top - bullet.top).abs(), lessThan(2));
    expect((markerOf(4).top - numbered.top).abs(), lessThan(2));
    expect(find.text('10.'), findsOneWidget);
  });

  testWidgets('to-do boxes line up with paragraph text and list markers', (
    tester,
  ) async {
    final note = _note([
      (BlockType.paragraph, 'A paragraph'),
      (BlockType.todoItem, 'to do'),
      (BlockType.todoDone, 'done'),
      (BlockType.listItem, 'a bullet'),
    ]);
    // The ids as written: the to-dos then go into a list (FR-3.32).
    final children = [...note.children!];
    await tester.runAsync(() => _pumpEditor(tester, note));
    await tester.pump();

    Rect fieldOf(int i) => tester.getRect(_field(i));
    Rect boxOf(int i) =>
        tester.getRect(find.byKey(ValueKey('todo-${children[i].id}')));

    final paragraph = fieldOf(1);
    // The drawn square (18 px in the middle of the widget) starts where
    // paragraph text starts.
    expect(boxOf(2).left + (boxOf(2).width - 18) / 2, paragraph.left);
    // The text of a to-do is indented like a list item's.
    expect(fieldOf(2).left, fieldOf(4).left);
    expect(fieldOf(3).left, fieldOf(4).left);
    expect(boxOf(2).right, lessThanOrEqualTo(fieldOf(2).left));
    // The box is centred on the first line of its text.
    final style = tester.widget<TextField>(_field(2)).style!;
    final firstLine =
        fieldOf(2).top + style.fontSize! * (style.height ?? 1.2) / 2;
    expect((boxOf(2).center.dy - firstLine).abs(), lessThan(3));
  });

  group('shortcuts typed at the start of a block', () {
    testWidgets('"> " makes a quote', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '> ');

      expect(note.children![1].type, BlockType.quote);
      expect(note.children![1].blockContent.content, '');
    });

    testWidgets('the field keeps the focus after "> "', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '> ');

      final field = tester.widget<TextField>(_field(1));
      expect(field.focusNode!.hasFocus, isTrue);
    });

    testWidgets('"1. " makes a numbered item, Enter carries the list on', (
      tester,
    ) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '1. first');
      await _enter(tester);
      await tester.enterText(_field(2), 'second');
      await tester.pump();

      expect(note.children!.map((c) => c.type), [
        BlockType.heading1,
        BlockType.numberedItem,
        BlockType.numberedItem,
      ]);
      expect(find.text('1.'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
    });

    testWidgets('Enter on an empty numbered item ends the list', (
      tester,
    ) async {
      final note = _note([(BlockType.numberedItem, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await tester.tap(_field(1));
      await tester.pump();
      await _enter(tester);

      expect(note.children![1].type, BlockType.paragraph);
      expect(note.children, hasLength(2));
    });

    testWidgets('three backticks make a code block', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '```');

      expect(note.children![1].type, BlockType.code);
    });

    testWidgets('a bullet typed over a quote wins', (tester) async {
      final note = _note([(BlockType.quote, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '- ');

      expect(note.children![1].type, BlockType.listItem);
    });
  });

  group('code block', () {
    testWidgets('Enter adds a line, Enter on an empty last line leaves it', (
      tester,
    ) async {
      final note = _note([(BlockType.code, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, 'a = 1');
      await _enter(tester);
      expect(note.children, hasLength(2), reason: 'still one block');
      expect(note.children![1].blockContent.content, 'a = 1\n');

      await tester.enterText(_field(1), 'a = 1\nb = 2\n');
      await tester.pump();
      await _enter(tester);

      expect(note.children!.map((c) => c.type), [
        BlockType.heading1,
        BlockType.code,
        BlockType.paragraph,
      ]);
      expect(note.children![1].blockContent.content, 'a = 1\nb = 2');
    });

    testWidgets('"# ", "- ", "> " and "[[" stay as typed', (tester) async {
      final note = _note([(BlockType.code, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '# comment');
      expect(note.children![1].type, BlockType.code);
      expect(note.children![1].blockContent.content, '# comment');

      await tester.enterText(_field(1), '- x [[y]] > z');
      await tester.pump();
      expect(note.children![1].type, BlockType.code);
      expect(note.children![1].blockContent.content, '- x [[y]] > z');
    });

    testWidgets('a URL in code does not become a bookmark', (tester) async {
      final note = _note([(BlockType.code, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, 'https://example.com');

      expect(note.children![1].type, BlockType.code);
    });
  });

  group('slash menu', () {
    testWidgets('"/" opens the menu, typing filters it', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '/');
      expect(find.byType(SlashMenuOverlay), findsOneWidget);
      expect(_inMenu('Heading 1'), findsOneWidget);

      await tester.enterText(_field(1), '/quo');
      await tester.pump();
      expect(_inMenu('Quote'), findsOneWidget);
      expect(_inMenu('Heading 1'), findsNothing);
    });

    testWidgets('Enter applies the first match and removes the "/quo"', (
      tester,
    ) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '/quo');
      await _enter(tester);

      expect(note.children![1].type, BlockType.quote);
      expect(note.children![1].blockContent.content, '');
      expect(note.children, hasLength(2), reason: 'Enter did not split');
      expect(find.byType(SlashMenuOverlay), findsNothing);
    });

    testWidgets('arrow keys move the choice', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '/head');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await _enter(tester);

      expect(note.children![1].type, BlockType.heading2);
    });

    testWidgets('tapping a command applies it, keeping the text before', (
      tester,
    ) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, 'hello /code');
      await tester.tap(_inMenu('Code'));
      await tester.pump();

      expect(note.children![1].type, BlockType.code);
      expect(note.children![1].blockContent.content, 'hello ');
    });

    testWidgets('Escape closes it', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '/');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(find.byType(SlashMenuOverlay), findsNothing);
    });

    testWidgets('a slash inside a word or a path does not open it', (
      tester,
    ) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, 'and/or');

      expect(find.byType(SlashMenuOverlay), findsNothing);
    });

    testWidgets('the note title has no slash menu', (tester) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 0, '/');

      expect(find.byType(SlashMenuOverlay), findsNothing);
    });

    testWidgets('no command matches: Enter keeps splitting the block', (
      tester,
    ) async {
      final note = _note([(BlockType.paragraph, '')]);
      await tester.runAsync(() => _pumpEditor(tester, note));

      await _type(tester, 1, '/zzzz');
      await _enter(tester);

      expect(note.children, hasLength(3));
    });
  });

  group('saving', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('cephal_editor_blocks_');
      AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    Future<void> leave(WidgetTester tester, BlockNode node) async {
      await _openRoute(tester, node);
      return _back(tester);
    }

    testWidgets('tags, links and references in code are not indexed', (
      tester,
    ) async {
      final note = _note([
        (BlockType.code, '#include <x> [[Nope]] ((abc))'),
        (BlockType.paragraph, 'real #tag'),
      ]);

      await tester.runAsync(() => leave(tester, note));

      final tags = await tester.runAsync(() => db.query('block_tags'));
      expect(tags!.map((r) => r['tag']), ['tag']);
      final refs = await tester.runAsync(() => db.query('block_references'));
      expect(refs, isEmpty);
    });

    testWidgets(
      'removing an image keeps its file in the trash until it is purged',
      (tester) async {
        final source = File(p.join(tmp.path, 'photo.png'))
          ..writeAsBytesSync([1, 2, 3]);
        final reference = await tester.runAsync(
          () => AttachmentStore.instance.import(source.path),
        );
        final file = File(AttachmentStore.instance.resolve(reference!));
        expect(file.existsSync(), isTrue);

        final note = _note([
          (BlockType.image, reference),
          (BlockType.paragraph, 'after'),
        ]);
        // The note already exists in the database, with its image.
        await tester.runAsync(() async {
          for (final n in [note, ...note.children!]) {
            await db.insert('block', {
              'id': n.id,
              'parent_id': n.id == note.id ? null : note.id,
              'type': n.type.name,
              'order': n.order,
              'created_at': 1,
              'updated_at': 1,
            });
            await db.insert('block_content', {
              'id': 'c-${n.id}',
              'block_id': n.id,
              'content': n.id == note.id ? 'Title' : n.blockContent.content,
              'created_at': 1,
              'updated_at': 1,
            });
          }
        });

        await tester.runAsync(() async {
          await _openRoute(tester, note);
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
          await tester.tap(find.byTooltip('Remove'));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
        });
        expect(note.children!.map((c) => c.type), [
          BlockType.heading1,
          BlockType.paragraph,
        ]);

        await tester.runAsync(() => _back(tester));

        // The block is out of the note, but the image waits in the trash
        // (FR-2.13), so the file is still there.
        expect(file.existsSync(), isTrue);
        final left = await tester.runAsync(
          () async => Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM block WHERE type = 'image'",
            ),
          ),
        );
        expect(left, 0);
        final items = await tester.runAsync(TrashService.instance.list);
        expect(items!.map((i) => i.type), [BlockType.image]);

        // Purging it is what deletes the file.
        await tester.runAsync(
          () => TrashService.instance.purge(items.single.id),
        );
        expect(file.existsSync(), isFalse);
      },
    );
  });
}

/// Leaves the editor with the back button and waits for its save (real I/O).
Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  for (var i = 0; i < 100 && find.byType(Editor).evaluate().isNotEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Shows the note in an [Editor] pushed on a route, so that it can be left.
Future<void> _openRoute(WidgetTester tester, BlockNode node) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,

      home: Builder(
        builder:
            (context) => TextButton(
              onPressed:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => Editor(node: node)),
                  ),
              child: const Text('open'),
            ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}
