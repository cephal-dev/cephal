import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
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
    await TagDatabase.syncTags(db, {
      id: BlockParser.extractTags(content ?? ''),
    });
  }
}

Future<String?> _content(String blockId) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
  return rows.single['content'] as String?;
}

Future<List<String>> _tagsOf(String blockId) async => [
  for (final r in await db.query(
    'block_tags',
    where: 'block_id = ?',
    whereArgs: [blockId],
    orderBy: 'tag',
  ))
    r['tag'] as String,
];

void main() {
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    await _block('n1', 'note', 'Alpha');
    await _block('n2', 'note', 'Beta');
    await _block('h2', 'heading1', 'Beta #topic', parentId: 'n2', order: 0);
    await _block(
      'a1',
      'paragraph',
      'about #topic/sub and #idea',
      parentId: 'n1',
      order: 1,
    );
    await _block('a2', 'paragraph', 'more #idea', parentId: 'n1', order: 2);
    await _block('b1', 'paragraph', 'only #topic here', parentId: 'n2');
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  test('syncTags replaces the previous tags of a block', () async {
    await TagDatabase.syncTags(db, {
      'a1': ['new'],
    });

    expect(await _tagsOf('a1'), ['new']);
  });

  test('tags are removed with their block (cascade)', () async {
    await db.delete('block', where: 'id = ?', whereArgs: ['a1']);

    expect(await _tagsOf('a1'), isEmpty);
  });

  group('allTags', () {
    test(
      'counts blocks and distinct notes, parents include children',
      () async {
        final usages = {
          for (final u in await TagDatabase.allTags(db)) u.tag: u,
        };

        expect(usages.keys.toSet(), {'topic', 'topic/sub', 'idea'});
        expect(usages['idea']!.blockCount, 2);
        expect(usages['idea']!.noteCount, 1);
        // a1 (topic/sub), b1 and the title h2 carry topic or a child.
        expect(usages['topic']!.blockCount, 3);
        expect(usages['topic']!.noteCount, 2);
        expect(usages['topic/sub']!.blockCount, 1);
      },
    );

    test('is sorted by usage then name', () async {
      final tags = [for (final u in await TagDatabase.allTags(db)) u.tag];

      expect(tags, ['topic', 'idea', 'topic/sub']);
    });
  });

  group('noteIdsForTags', () {
    test('a single tag includes nested tags', () async {
      expect(await TagDatabase.noteIdsForTags(db, ['topic']), {'n1', 'n2'});
      expect(await TagDatabase.noteIdsForTags(db, ['topic/sub']), {'n1'});
    });

    test('several tags must all be present (AND)', () async {
      expect(await TagDatabase.noteIdsForTags(db, ['topic', 'idea']), {'n1'});
      expect(await TagDatabase.noteIdsForTags(db, ['idea', 'nope']), isEmpty);
    });

    test('no tag gives no note', () async {
      expect(await TagDatabase.noteIdsForTags(db, []), isEmpty);
    });
  });

  group('searchBlocks restricted to notes', () {
    test('only blocks of the given notes are returned', () async {
      final search = BlockContentDatabase.instance;

      expect((await search.searchBlocks('more')).map((r) => r.noteId), ['n1']);
      expect(await search.searchBlocks('more', noteIds: {'n2'}), isEmpty);
      expect(
        (await search.searchBlocks(
          'more',
          noteIds: {'n1'},
        )).map((r) => r.noteId),
        ['n1'],
      );
    });

    test('no matching note means no result', () async {
      expect(
        await BlockContentDatabase.instance.searchBlocks('more', noteIds: {}),
        isEmpty,
      );
    });
  });

  group('blocksForTag', () {
    test('includes nested tags and groups by note', () async {
      final blocks = await TagDatabase.blocksForTag(db, 'topic');

      expect(blocks.map((b) => b.blockId), containsAll(['a1', 'b1', 'h2']));
      expect(blocks.map((b) => b.noteId).toSet(), {'n1', 'n2'});
      expect(blocks.firstWhere((b) => b.blockId == 'a1').noteTitle, 'Alpha');
    });

    test('a tag in the title block belongs to that note', () async {
      final blocks = await TagDatabase.blocksForTag(db, 'topic');

      expect(blocks.firstWhere((b) => b.blockId == 'h2').noteId, 'n2');
    });

    test('does not match a longer tag that only shares a prefix', () async {
      await _block('x', 'paragraph', '#topical', parentId: 'n1', order: 3);

      final blocks = await TagDatabase.blocksForTag(db, 'topic');

      expect(blocks.map((b) => b.blockId), isNot(contains('x')));
    });
  });

  group('rewriteTag', () {
    test('renames the tag and its children in text, index and FTS', () async {
      final changed = await TagDatabase.rewriteTag(
        db,
        'topic',
        (text) => BlockParser.renameTag(text, 'topic', 'theme'),
      );

      expect(changed, 3); // a1, b1, h2
      expect(await _content('a1'), 'about #theme/sub and #idea');
      expect(await _content('b1'), 'only #theme here');
      expect(await _tagsOf('a1'), ['idea', 'theme/sub']);
      final fts = await db.rawQuery(
        "SELECT content FROM block_content_fts WHERE block_id = 'b1'",
      );
      expect(fts.single['content'], 'only #theme here');
      expect(await _content('a2'), 'more #idea');
    });

    test('also rewrites the title stored in the note block', () async {
      await db.update(
        'block_content',
        {'content': 'Beta #topic'},
        where: 'block_id = ?',
        whereArgs: ['n2'],
      );

      await TagDatabase.rewriteTag(
        db,
        'topic',
        (text) => BlockParser.renameTag(text, 'topic', 'theme'),
      );

      expect(await _content('n2'), 'Beta #theme');
      expect(await _tagsOf('n2'), isEmpty);
    });

    test('deleting keeps the words as plain text', () async {
      await TagDatabase.rewriteTag(
        db,
        'idea',
        (text) => BlockParser.removeTag(text, 'idea'),
      );

      expect(await _content('a2'), 'more idea');
      expect(await _tagsOf('a2'), isEmpty);
    });
  });

  test('backfill indexes tags already present in block text', () async {
    await db.delete('block_tags');

    await TagDatabase.backfill(db);

    expect(await _tagsOf('a1'), ['idea', 'topic/sub']);
    expect(await _tagsOf('h2'), ['topic']);
    expect(await _tagsOf('n2'), isEmpty);
  });
}
