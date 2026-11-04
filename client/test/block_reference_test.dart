import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _block(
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
  if (type != 'note') {
    await BlockReferenceDatabase.syncRefs(db, {
      id: BlockParser.extractBlockRefIds(content ?? ''),
    });
  }
}

Future<String?> _content(String blockId) async =>
    (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [blockId],
        )).single['content']
        as String?;

void main() {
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
    await _block(
      'r2',
      'paragraph',
      'see ((idea)) and ((idea))',
      parentId: 'n2',
      order: 2,
    );
    await _block('r3', 'paragraph', '((gone))', parentId: 'n2', order: 3);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  final refs = BlockReferenceDatabase.instance;

  group('index', () {
    test('syncRefs replaces the references of a block', () async {
      await BlockReferenceDatabase.syncRefs(db, {
        'r1': ['other'],
      });

      expect(await refs.countsFor(['idea']), {'idea': 1}); // only r2 left
      expect(await refs.countsFor(['other']), {'other': 1});
    });

    test('counts blocks, not repeated mentions in one block', () async {
      expect(await refs.countTo('idea'), 2);
      expect(await refs.countTo('n1'), 0);
    });

    test('a reference outlives its deleted target', () async {
      await db.delete('block', where: 'id = ?', whereArgs: ['idea']);

      expect(await refs.lookup('idea'), isNull);
      expect(await refs.countTo('idea'), 2);
    });

    test('references go away with their source block', () async {
      await db.delete('block', where: 'id = ?', whereArgs: ['r1']);

      expect(await refs.countTo('idea'), 1);
    });

    test('backfill indexes the references already in the text', () async {
      await db.delete('block_references');

      await BlockReferenceDatabase.backfill(db);

      expect(await refs.countTo('idea'), 2);
    });
  });

  group('reads', () {
    test('lookup gives the text and the note of the block', () async {
      final block = (await refs.lookup('idea'))!;

      expect(block.text, 'a great zebra idea');
      expect(block.noteId, 'n1');
      expect(block.noteTitle, 'Alpha');
    });

    test('referencesTo lists the referencing blocks with their note', () async {
      final list = await refs.referencesTo('idea');

      expect(list.map((b) => b.sourceBlockId), ['r1', 'r2']);
      expect(list.first.sourceNoteTitle, 'Beta');
    });

    test('countIntoSubtree only counts references from outside it', () async {
      expect(await refs.countIntoSubtree('n1'), 2);
      // Deleting the referencing note itself breaks nothing outside.
      expect(await refs.countIntoSubtree('n2'), 0);
      await _block('in', 'paragraph', '((idea))', parentId: 'n1', order: 5);
      expect(await refs.countIntoSubtree('n1'), 2);
    });
  });

  group('searchReferenceable', () {
    test(
      'finds text blocks, not titles, references or the block itself',
      () async {
        await _block('zt', 'paragraph', 'zebra', parentId: 'n2', order: 9);
        await _block('zr', 'paragraph', '((idea))', parentId: 'n2', order: 10);

        final found = await refs.searchReferenceable(
          'zebra',
          excludeBlockId: 'zt',
        );

        expect(found.map((r) => r.blockId), ['idea']);
      },
    );

    test('a note title is never offered', () async {
      expect(await refs.searchReferenceable('alpha'), isEmpty);
    });
  });

  group('updateText (editing a transcluded block, FR-5.12)', () {
    test('rewrites the original, its index and its tags', () async {
      await refs.updateText('idea', 'now #fresh and unicorn');

      expect(await _content('idea'), 'now #fresh and unicorn');
      expect(
        (await db.rawQuery(
          "SELECT content FROM block_content_fts WHERE block_id = 'idea'",
        )).single['content'],
        'now #fresh and unicorn',
      );
      expect(
        (await db.query(
          'block_tags',
          where: 'block_id = ?',
          whereArgs: ['idea'],
        )).single['tag'],
        'fresh',
      );
      expect(await TagDatabase.noteIdsForTags(db, ['fresh']), {'n1'});
    });

    test('tells the open editors', () async {
      final event = BlockTextEvents.stream.first;

      await refs.updateText('idea', 'changed');

      final received = await event;
      expect(received.blockId, 'idea');
      expect(received.text, 'changed');
    });
  });
}
