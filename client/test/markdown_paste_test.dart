import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late BlockNode note;
int updates = 0;

BlockNode _para(String text, int order) =>
    BlockNode.paragraphFromScratch(order)..blockContent.content = text;

BlockNode _newNote(List<BlockNode> after) => BlockNode(
  id: 'n1',
  parentId: null,
  type: BlockType.note,
  order: 0,
  blockContent: BlockNode.NoteFromScratch(0).blockContent,
  children: [
    BlockNode.heading1FromScratch(0)..blockContent.content = 'My note',
    ...after,
  ],
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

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
    updates = 0;
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  Future<RichTextEditorState> open(
    WidgetTester tester,
    List<BlockNode> after,
  ) async {
    note = _newNote(after);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: RichTextEditor(node: note, onContentChanged: () => updates++),
        ),
      ),
    );
    await tester.pump();
    return tester.state<RichTextEditorState>(find.byType(RichTextEditor));
  }

  /// Types [text] into the block as one edit, like a paste, with the cursor
  /// at [cursor] in the text the block held (its end by default).
  Future<void> paste(
    WidgetTester tester,
    RichTextEditorState editor,
    int block,
    String text, {
    int? cursor,
    int? selectionEnd,
  }) async {
    final target = editor.editorBlocks[block];
    target.focusNode.requestFocus();
    await tester.pump();
    final old = target.controller.text;
    final start = cursor ?? old.length;
    final end = selectionEnd ?? start;
    // Place the cursor (or select), then send the whole new text at once.
    target.controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );
    await tester.pump();
    final result = old.replaceRange(start, end, text);
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: start + text.length),
      ),
    );
    await tester.pump();
    await tester.pump(); // the microtask and the rebuild
  }

  List<String> shape(RichTextEditorState e) => [
    for (final b in e.editorBlocks) '${b.node.type.name}: ${b.controller.text}',
  ];

  testWidgets('Markdown pasted into an empty block becomes blocks', (
    tester,
  ) async {
    final editor = await open(tester, [_para('', 1)]);
    await paste(
      tester,
      editor,
      1,
      '## Goals\n\n- Ship it #work\n- Test it\n\n1. Code\n2. Review\n\n> wise\n\n```\nx = 1\n```\n\nplain end',
    );

    expect(shape(editor), [
      'heading1: My note',
      'heading2: Goals',
      'listItem: Ship it #work',
      'listItem: Test it',
      'numberedItem: Code',
      'numberedItem: Review',
      'quote: wise',
      'code: x = 1',
      'paragraph: plain end',
    ]);
    // The tree the editor saves holds the same blocks, in order.
    expect(
      [for (final n in note.children!) n.type.name],
      [
        'heading1',
        'heading2',
        'listItem',
        'listItem',
        'numberedItem',
        'numberedItem',
        'quote',
        'code',
        'paragraph',
      ],
    );
    expect(
      [for (final n in note.children!) n.order],
      [0, 1, 2, 3, 4, 5, 6, 7, 8],
    );
    expect(updates, greaterThan(0));
  });

  testWidgets('the caret ends in the last pasted block', (tester) async {
    final editor = await open(tester, [_para('', 1)]);
    await paste(tester, editor, 1, '- a\n- b');
    expect(editor.editorBlocks.last.focusNode.hasFocus, true);
    expect(editor.editorBlocks.last.controller.selection.baseOffset, 1);
  });

  testWidgets(
    'pasted in the middle of a paragraph: text before stays, text after goes last',
    (tester) async {
      final editor = await open(tester, [_para('hello world', 1)]);
      await paste(tester, editor, 1, '\n- one\n- two\n', cursor: 5);

      expect(shape(editor), [
        'heading1: My note',
        'paragraph: hello',
        'listItem: one',
        'listItem: two',
        'paragraph:  world',
      ]);
      // The caret is where the text continues, at the start of what followed.
      final last = editor.editorBlocks.last;
      expect(last.focusNode.hasFocus, true);
      expect(last.controller.selection.baseOffset, 0);
    },
  );

  testWidgets('the selection that is pasted over is replaced', (tester) async {
    final editor = await open(tester, [_para('keep REMOVE keep', 1)]);
    await paste(tester, editor, 1, '# A\nb', cursor: 5, selectionEnd: 11);
    expect(shape(editor), [
      'heading1: My note',
      'paragraph: keep ',
      'heading1: A',
      'paragraph: b',
      'paragraph:  keep',
    ]);
  });

  testWidgets(
    'an existing text block is kept when something is pasted after it',
    (tester) async {
      final editor = await open(tester, [_para('first', 1), _para('last', 2)]);
      await paste(tester, editor, 1, '\n## Mid\nline');
      expect(shape(editor), [
        'heading1: My note',
        'paragraph: first',
        'heading2: Mid',
        'paragraph: line',
        'paragraph: last',
      ]);
    },
  );

  testWidgets(
    'in the title, the first line is the title and the rest follows',
    (tester) async {
      final editor = await open(tester, [_para('body', 1)]);
      await paste(
        tester,
        editor,
        0,
        '# New title\n\nfirst\n- item',
        cursor: 0,
        selectionEnd: 7,
      );
      expect(shape(editor), [
        'heading1: New title',
        'paragraph: first',
        'listItem: item',
        'paragraph: body',
      ]);
    },
  );

  testWidgets(
    'a whole file with a front matter: no front matter in the note, its tags added',
    (tester) async {
      final editor = await open(tester, [_para('', 1)]);
      await paste(
        tester,
        editor,
        1,
        '---\ntitle: T\ntags: [alpha, beta]\n---\n# Heading\nbody #alpha',
      );
      expect(shape(editor), [
        'heading1: My note',
        'heading1: Heading',
        'paragraph: body #alpha',
        'paragraph: #beta',
      ]);
    },
  );

  testWidgets('a link or image path is kept as text', (tester) async {
    final editor = await open(tester, [_para('', 1)]);
    await paste(tester, editor, 1, '![pic](a.png)\nsee [[Other]]');
    expect(shape(editor), [
      'heading1: My note',
      'paragraph: ![pic](a.png)',
      'paragraph: see [[Other]]',
    ]);
  });

  testWidgets('a bookmark pasted last leaves a line to write on', (
    tester,
  ) async {
    final editor = await open(tester, [_para('', 1)]);
    await paste(tester, editor, 1, 'Read this\nhttps://example.com');
    expect(shape(editor), [
      'heading1: My note',
      'paragraph: Read this',
      'webbookmark: https://example.com',
      'paragraph: ',
    ]);
  });

  testWidgets('a single line block marker in an empty block makes that block', (
    tester,
  ) async {
    final editor = await open(tester, [_para('', 1)]);
    await paste(tester, editor, 1, '## Section');
    expect(shape(editor), ['heading1: My note', 'heading2: Section']);
  });

  group('is left alone', () {
    testWidgets('a sentence, even with a Markdown marker inside', (
      tester,
    ) async {
      final editor = await open(tester, [_para('', 1)]);
      await paste(tester, editor, 1, 'a sentence with a - dash and (parens)');
      expect(shape(editor), [
        'heading1: My note',
        'paragraph: a sentence with a - dash and (parens)',
      ]);
    });

    testWidgets('a block marker line pasted after some text', (tester) async {
      final editor = await open(tester, [_para('see: ', 1)]);
      await paste(tester, editor, 1, '- not a list here');
      expect(shape(editor), [
        'heading1: My note',
        'paragraph: see: - not a list here',
      ]);
    });

    testWidgets('a URL pasted into an empty block is still a bookmark', (
      tester,
    ) async {
      final editor = await open(tester, [_para('', 1)]);
      await paste(tester, editor, 1, 'https://example.com/page');
      expect(editor.editorBlocks[1].node.type, BlockType.webbookmark);
    });

    testWidgets('anything pasted in a code block', (tester) async {
      final code =
          BlockNode.paragraphFromScratch(1)
            ..type = BlockType.code
            ..blockContent.content = '';
      final editor = await open(tester, [code]);
      await paste(tester, editor, 1, '# not a heading\n- not a list');
      expect(shape(editor), [
        'heading1: My note',
        'code: # not a heading\n- not a list',
      ]);
    });

    testWidgets('typing a character at a time', (tester) async {
      final editor = await open(tester, [_para('', 1)]);
      final target = editor.editorBlocks[1];
      target.focusNode.requestFocus();
      await tester.pump();
      for (final text in ['-', '- ', '- a']) {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
        await tester.pump();
      }
      // The list shortcut still works as before.
      expect(shape(editor), ['heading1: My note', 'listItem: a']);
    });
  });
}
