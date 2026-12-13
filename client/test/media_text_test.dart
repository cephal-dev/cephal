import 'dart:io';

import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The text of an image, PDF or text file put in the note as paragraphs.
void main() {
  group('paragraphsOf', () {
    test('a blank line or a sentence end makes a paragraph, other line '
        'breaks are spaces', () {
      expect(
        MediaIndexer.paragraphsOf(
          'Boarding pass\n\nFlight AF 1234 from Paris\nto Rome.\nGate 12\n'
          'closes at 10:40.\r\n\r\n  Seat   14C  ',
        ),
        [
          'Boarding pass',
          'Flight AF 1234 from Paris to Rome.',
          'Gate 12 closes at 10:40.',
          'Seat 14C',
        ],
      );
      expect(MediaIndexer.paragraphsOf(' \n \n'), isEmpty);
    });

    test('a long run with no line break is cut after sentences', () {
      final sentence = '${'word ' * 20}end.';
      final text = List.filled(10, sentence).join(' ');
      final parts = MediaIndexer.paragraphsOf(text, length: 300);
      expect(parts.length, greaterThan(1));
      expect(parts.every((s) => s.endsWith('end.')), isTrue);
      expect(parts.join(' '), text);
    });
  });

  testWidgets('"Insert the text" puts a text file\'s paragraphs after it', (
    tester,
  ) async {
    late Directory dir;
    late String reference;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: BlockDatabase.schemaVersion,
          onCreate: BlockDatabase.onCreate,
        ),
      );
      BlockDatabase.useDatabaseForTesting(db);
      addTearDown(() async {
        BlockDatabase.useDatabaseForTesting(null);
        await db.close();
      });
      dir = await Directory.systemTemp.createTemp('cephal-media-text-');
      AttachmentStore.instance = AttachmentStore(p.join(dir.path, 'app'));
      final source = File(p.join(dir.path, 'list.txt'));
      await source.writeAsString('Shopping\n\nButter, eggs\nand flour.\n');
      reference = await AttachmentStore.instance.import(source.path);
    });
    addTearDown(() => dir.delete(recursive: true));

    final file = BlockNode(
      id: 'f',
      parentId: 'n',
      type: BlockType.file,
      order: 1,
      blockContent: BlockContentFactory.create(
        blockId: 'f',
        content: reference,
      ),
      children: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final note = BlockNode(
      id: 'n',
      parentId: null,
      type: BlockType.note,
      order: 0,
      blockContent: BlockNode.NoteFromScratch(0).blockContent,
      children: [
        BlockNode.heading1FromScratch(0)..blockContent.content = 'Errands',
        file,
        BlockNode.paragraphFromScratch(2)..blockContent.content = 'After',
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
    final block = editor.editorBlocks[1];
    expect(block.onInsertText, isNotNull);

    await tester.runAsync(() => editor.insertTextOf(block));
    await tester.pump();

    expect(
      [for (final b in editor.editorBlocks) b.node.blockContent.content],
      ['Errands', reference, 'Shopping', 'Butter, eggs and flour.', 'After'],
    );
    expect(editor.editorBlocks[2].node.type, BlockType.paragraph);
    expect(editor.editorBlocks[2].node.parentId, 'n');
  });
}
