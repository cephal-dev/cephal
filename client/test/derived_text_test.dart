import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The text that comes from an object, nested under it
/// (`docs/DERIVED_TEXT_DESIGN.md`): a link's page in a note.
late Database db;

const _article =
    '<html><head><title>Tardigrades</title></head><body><article>'
    '<p>Les tardigrades résistent au vide, au froid et aux radiations, selon '
    'une étude publiée cette semaine.</p>'
    '<p>Placés en orbite pendant dix jours, ils ont repris vie, ce qui '
    'surprend encore les biologistes.</p>'
    '</article></body></html>';

BlockNode _block(String id, BlockType type, String text) => BlockNode(
  id: id,
  parentId: 'n1',
  type: type,
  order: 0,
  blockContent: BlockContentFactory.create(blockId: id, content: text),
  children: [],
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  testWidgets('"Add the page text" puts the page under its link, shown; the '
      '"Page text" row folds it', (tester) async {
    final link = _block('web', BlockType.webbookmark, 'https://example.com/t');
    final note = BlockNode(
      id: 'n1',
      parentId: null,
      type: BlockType.note,
      order: 0,
      blockContent: BlockNode.NoteFromScratch(0).blockContent,
      children: [
        _block('t', BlockType.heading1, 'Reading'),
        link,
        _block('after', BlockType.paragraph, 'After'),
      ],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: RichTextEditor(node: note)),
      ),
    );
    await tester.pump();
    final editor = tester.state<RichTextEditorState>(
      find.byType(RichTextEditor),
    );

    // A link with no text yet offers it, with a label.
    expect(find.byKey(const ValueKey('page-text-web')), findsOneWidget);
    expect(find.text('Add the page text'), findsOneWidget);

    final fetcher = PageFetcher(
      client: MockClient(
        (_) async => http.Response(
          _article,
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      ),
    );
    await tester.runAsync(
      () => editor.capturePage(editor.editorBlocks[1], fetcher: fetcher),
    );
    await tester.pump();

    final blocks = editor.editorBlocks;
    expect([for (final b in blocks) b.node.id].take(2), ['t', 'web']);
    expect(blocks.last.node.id, 'after');
    final page = blocks.sublist(2, blocks.length - 1);
    expect(page, hasLength(2));
    for (final b in page) {
      expect(b.node.parentId, 'web');
    }
    expect(
      page.first.node.blockContent.content,
      startsWith('Les tardigrades résistent'),
    );
    expect(blocks.last.node.parentId, 'n1');

    // Shown, with a row that folds it.
    expect(find.byKey(const ValueKey('page-text-web')), findsNothing);
    final row = find.byKey(const ValueKey('derived-web'));
    expect(row, findsOneWidget);
    expect(find.textContaining('Les tardigrades'), findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    expect(find.textContaining('Les tardigrades'), findsNothing);
    expect(find.text('Page text · 2'), findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    expect(find.textContaining('Les tardigrades'), findsOneWidget);
  });

  group('an image', () {
    Future<RichTextEditorState> open(WidgetTester tester) async {
      await tester.runAsync(() async {
        await insertBlock(db, 'n1', 'note', 'Trip');
        await insertBlock(
          db,
          'img',
          'image',
          'attachments/x/a.png',
          parentId: 'n1',
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RichTextEditor(
              node: BlockNode(
                id: 'n1',
                parentId: null,
                type: BlockType.note,
                order: 0,
                blockContent: BlockNode.NoteFromScratch(0).blockContent,
                children: [
                  _block('t', BlockType.heading1, 'Trip'),
                  _block('img', BlockType.image, 'attachments/x/a.png'),
                  _block('after', BlockType.paragraph, 'After'),
                ],
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      return tester.state<RichTextEditorState>(find.byType(RichTextEditor));
    }

    final add = find.byKey(const ValueKey('image-text-img'));

    setUp(() => AttachmentStore.instance = AttachmentStore('/nowhere'));

    testWidgets('with text offers it, puts it under itself, and folds it', (
      tester,
    ) async {
      final editor = await open(tester);
      expect(add, findsNothing, reason: 'not read yet');
      await tester.runAsync(
        () => BlockPropertyDatabase.setValue(
          db,
          'img',
          BlockPropertyDatabase.keyExtractedText,
          'Boarding at gate 12.',
        ),
      );
      // The text read on another device arrives.
      SyncEvents.emit(const RemoteChanges(changed: {'n1'}));
      await settle(tester);
      expect(find.text('Add the image text'), findsOneWidget);

      await tester.tap(add);
      await settle(tester);
      final blocks = editor.editorBlocks;
      expect(blocks.map((b) => b.node.id).take(2), ['t', 'img']);
      expect(blocks[2].node.parentId, 'img');
      expect(blocks[2].text, 'Boarding at gate 12.');
      expect(blocks.last.node.id, 'after');
      expect(blocks.last.node.parentId, 'n1');
      expect(add, findsNothing);

      final row = find.byKey(const ValueKey('derived-img'));
      expect(find.text('Image text'), findsOneWidget);
      await tester.tap(row);
      await tester.pump();
      expect(find.text('Image text · 1'), findsOneWidget);
      expect(find.textContaining('Boarding'), findsNothing);

      // One undo step.
      editor.undo();
      await settle(tester);
      editor.undo();
      await settle(tester);
      expect(editor.editorBlocks.map((b) => b.node.id), ['t', 'img', 'after']);
    });

    testWidgets('without text offers nothing', (tester) async {
      await open(tester);
      await tester.runAsync(
        () => BlockPropertyDatabase.setValue(
          db,
          'img',
          BlockPropertyDatabase.keyExtractedText,
          'x .',
        ),
      );
      SyncEvents.emit(const RemoteChanges(changed: {'n1'}));
      await settle(tester);
      expect(add, findsNothing);
    });
  });
}
