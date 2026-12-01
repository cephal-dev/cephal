import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _block(
  String id,
  String type,
  String content, {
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
    [content, id],
  );
  if (type != 'note') {
    await BlockReferenceDatabase.syncRefs(db, {
      id: BlockParser.extractBlockRefIds(content),
    });
  }
}

/// A note with a title and the given paragraphs, as the editor receives it.
BlockNode _note(String id, List<String> paragraphs) => BlockNode(
  id: id,
  parentId: null,
  type: BlockType.note,
  order: 0,
  blockContent: BlockNode.NoteFromScratch(0).blockContent,
  children: [
    BlockNode.heading1FromScratch(0)..blockContent.content = id,
    for (final text in paragraphs)
      BlockNode.paragraphFromScratch(1)..blockContent.content = text,
  ],
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

Future<void> _open(WidgetTester tester, BlockNode node) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Editor(node: node),
    ),
  );
  // Real database I/O: let it finish, then paint.
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 50));
  }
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

  testWidgets('a lone ((id)) shows the referenced block, from another note', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _block('n1', 'note', 'Alpha');
      await _block('n1t', 'heading1', 'Alpha', parentId: 'n1', order: 0);
      await _block(
        'idea',
        'paragraph',
        'a great zebra idea',
        parentId: 'n1',
        order: 1,
      );
      await _open(tester, _note('n2', ['((idea))']));
    });

    expect(find.text('a great zebra idea'), findsOneWidget);
    expect(find.text('Alpha'), findsWidgets); // note name on the card
    expect(find.text('((idea))'), findsNothing);
  });

  testWidgets('a reference to a missing block reads "Deleted block"', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _open(tester, _note('n2', ['((gone))']));
    });

    expect(find.text('Deleted block'), findsOneWidget);
  });

  testWidgets('a block referenced elsewhere shows its reference count', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await _block('n1', 'note', 'Alpha');
      await _block('n1t', 'heading1', 'Alpha', parentId: 'n1', order: 0);
      await _block(
        'idea',
        'paragraph',
        'a great zebra idea',
        parentId: 'n1',
        order: 1,
      );
      await _block('n2', 'note', 'Beta');
      await _block('n2t', 'heading1', 'Beta', parentId: 'n2', order: 0);
      await _block('r1', 'paragraph', '((idea))', parentId: 'n2', order: 1);

      final note = _note('n1', ['a great zebra idea']);
      note.children![1] = BlockNode.fromBlockAndContent(
        (await BlockDatabase.instance.getBlockById('idea'))!,
        note.children![1].blockContent,
      );
      await _open(tester, note);
    });

    expect(find.byIcon(Icons.link), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });
}
