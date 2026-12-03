import 'dart:io';

import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Step 5 of the nesting design (`docs/NESTING_DESIGN.md` §7, FR-3.28):
/// nested blocks in Markdown.
BlockNode _node(
  String id,
  BlockType type,
  String text, {
  String parent = 'n',
  double order = 0,
}) {
  final now = DateTime(2026);
  return BlockNode(
    id: id,
    parentId: parent,
    type: type,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: text,
      createdAt: now,
      updatedAt: now,
    ),
    children: null,
    createdAt: now,
    updatedAt: now,
  );
}

/// `type:text@parent` for each parsed block.
List<String> _parsed(ParsedMarkdown doc) => [
  for (var i = 0; i < doc.blocks.length; i++)
    '${doc.blocks[i].type.name}:${doc.blocks[i].text}'
        '@${doc.parents[i] ?? '-'}',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final note = [
    _node('t', BlockType.heading1, 'Plan'),
    _node('p', BlockType.paragraph, 'Steps'),
    _node('a', BlockType.listItem, 'book', parent: 'p'),
    _node('b', BlockType.paragraph, 'detail', parent: 'a'),
    _node('c', BlockType.todoItem, 'call', parent: 'p'),
    _node('h', BlockType.heading2, 'Nested heading', parent: 'p'),
    _node('n1', BlockType.numberedItem, 'one'),
    _node('n1a', BlockType.numberedItem, 'one a', parent: 'n1'),
    _node('n2', BlockType.numberedItem, 'two'),
    _node('q', BlockType.paragraph, 'End'),
  ];

  test('the export indents nested blocks as list items', () {
    expect(
      MarkdownExporter.note(note),
      '# Plan\n'
      '\n'
      '- Steps\n'
      '    - book\n'
      '        - detail\n'
      '    - [ ] call\n'
      '    - ## Nested heading\n'
      '1. one\n'
      '    1. one a\n'
      '2. two\n'
      '\n'
      'End\n',
    );
  });

  test('indented list items are read as nested blocks', () {
    final doc = MarkdownParser.parse(
      '# Plan\n\n- Steps\n    - book\n        - detail\n    - [ ] call\n'
      '    - ## Nested heading\n1. one\n   1. one a\n2. two\n\nEnd\n',
    );
    expect(_parsed(doc), [
      'heading1:Plan@-',
      'listItem:Steps@-',
      'listItem:book@1',
      'listItem:detail@2',
      'todoItem:call@1',
      'heading2:Nested heading@1',
      'numberedItem:one@-',
      'numberedItem:one a@6',
      'numberedItem:two@-',
      'paragraph:End@-',
    ]);
    // Two-space and tab indents too; a paragraph ends the list.
    final other = MarkdownParser.parse('- a\n  - b\n\t- c\ntext\n  - d\n');
    expect(_parsed(other), [
      'listItem:a@-',
      'listItem:b@0',
      'listItem:c@1',
      'paragraph:text@-',
      'listItem:d@-',
    ]);
  });

  test(
    'a round trip keeps the tree; a nested paragraph comes back a bullet',
    () {
      final doc = MarkdownParser.parse(MarkdownExporter.note(note));
      final draft = doc.asNote(fallbackTitle: 'x');
      expect(draft.title, 'Plan');
      expect(
        [
          for (var i = 0; i < draft.body.length; i++)
            '${draft.body[i].text}@${draft.parents[i] ?? '-'}',
        ],
        [
          'Steps@-',
          'book@0',
          'detail@1',
          'call@0',
          'Nested heading@0',
          'one@-',
          'one a@5',
          'two@-',
          'End@-',
        ],
      );
      expect(draft.body[0].type, BlockType.listItem); // was a paragraph
      expect(draft.body[4].type, BlockType.heading2);
    },
  );

  group('import and paste', () {
    late Database db;
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('cephal_nest_md');
      AttachmentStore.instance = AttachmentStore(dir.path);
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
      await dir.delete(recursive: true);
    });

    test('an imported file keeps its nesting', () async {
      final file = File(p.join(dir.path, 'Trip.md'));
      await file.writeAsString('# Trip\n\n- Pack\n    - socks\n    - map\n');
      final result = await MarkdownImporter(
        indexMedia: false,
      ).importPaths([file.path]);
      final blocks = await BlockDatabase.instance.getBlocksByNoteId(
        result.firstNoteId!,
      );
      final byText = <String, Block>{};
      for (final b in blocks) {
        final c = await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [b.id],
        );
        byText[c.single['content'] as String] = b;
      }
      expect(byText['socks']!.parentId, byText['Pack']!.id);
      expect(byText['map']!.parentId, byText['Pack']!.id);
      expect(byText['Pack']!.parentId, result.firstNoteId);
    });

    testWidgets('pasted nested Markdown becomes nested blocks', (tester) async {
      final now = DateTime(2026);
      final root = BlockNode(
        id: 'n',
        parentId: null,
        type: BlockType.note,
        order: 0,
        blockContent: BlockContent(
          id: 'c-n',
          blockId: 'n',
          content: 'Plan',
          createdAt: now,
          updatedAt: now,
        ),
        children: [
          _node('t', BlockType.heading1, 'Plan'),
          _node('e', BlockType.paragraph, '', order: 1),
        ],
        createdAt: now,
        updatedAt: now,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: RichTextEditor(node: root)),
        ),
      );
      await tester.pump();
      final editor = tester.state<RichTextEditorState>(
        find.byType(RichTextEditor),
      );
      final target = editor.editorBlocks[1];
      target.focusNode.requestFocus();
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '- Pack\n    - socks\n- Go',
          selection: TextSelection.collapsed(offset: 23),
        ),
      );
      await tester.pump();
      await tester.pump();
      final depth = <String, int>{};
      final tree = [
        for (final b in root.children!)
          () {
            final d = b.parentId == 'n' ? 0 : depth[b.parentId]! + 1;
            depth[b.id] = d;
            return '${b.blockContent.content}@$d';
          }(),
      ];
      expect(tree, ['Plan@0', 'Pack@0', 'socks@1', 'Go@0']);
    });
  });
}
