import 'dart:io';

import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/export/cephal_tree.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

late Database db;

Future<List<Object?>> found(String word) async => [
  for (final r in await db.rawQuery(
    'SELECT block_id FROM block_content_fts '
    'WHERE block_content_fts MATCH ? ORDER BY block_id',
    [word],
  ))
    r['block_id'],
];

Future<int> count(String table) async =>
    (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n'] as int;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('entries', () {
    setUp(() async {
      db = await openTestDatabase();
    });
    tearDown(() => db.close());

    test('a block is found by its last text only', () async {
      await SearchIndex.set(db, 'a', 'apple');
      await SearchIndex.set(db, 'b', 'apple pear');
      await SearchIndex.set(db, 'a', 'cherry');
      expect(await found('apple'), ['b']);
      expect(await found('cherry'), ['a']);
      expect(await count('block_content_fts'), 2);
    });

    test('a removed block is not found, and can come back', () async {
      await SearchIndex.setAll(db, {'a': 'apple', 'b': 'apple', 'c': 'apple'});
      await SearchIndex.remove(db, ['a', 'c', 'unknown']);
      expect(await found('apple'), ['b']);
      await SearchIndex.set(db, 'd', 'apple');
      await SearchIndex.set(db, 'a', 'apple');
      expect(await found('apple'), ['a', 'b', 'd']);
    });

    test('more blocks than one statement takes', () async {
      final ids = [for (var i = 0; i < 2000; i++) 'b$i'];
      await SearchIndex.setAll(db, {for (final id in ids) id: 'apple $id'});
      expect(await count('block_content_fts'), 2000);
      expect(await found('b1999'), ['b1999']);
      await SearchIndex.remove(db, ids.skip(1));
      expect(await found('apple'), ['b0']);
      expect(await count('search_index_row'), 1);
    });

    test('an entry is reached without reading the index', () async {
      await SearchIndex.set(db, 'a', 'apple');
      final plan = await db.rawQuery(
        'EXPLAIN QUERY PLAN DELETE FROM block_content_fts WHERE rowid IN '
        "(SELECT id FROM search_index_row WHERE block_id IN ('a'))",
      );
      final steps = plan.map((r) => '${r['detail']}').join('\n');
      // `INDEX 0:` followed by nothing is a full read of an FTS5 table.
      expect(steps, contains('VIRTUAL TABLE INDEX 0:='));
      expect(steps, contains('search_index_row USING COVERING INDEX'));
    });
  });

  group('a match in a title counts more', () {
    setUp(() async {
      db = await openTestDatabase();
      BlockDatabase.useDatabaseForTesting(db);
      await insertBlock(db, 'n', 'note', 'Fruit');
      await insertBlock(db, 'p', 'paragraph', 'apple pie', parentId: 'n');
      await insertBlock(
        db,
        'h',
        'paragraph',
        'an apple in a rather long line of words that says little',
        parentId: 'n',
        order: 2,
      );
    });
    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    Future<List<String>> ranked() async => [
      for (final r in await BlockContentDatabase.instance.searchBlocks('apple'))
        r.blockId,
    ];

    test('also when its block becomes one, whoever writes it', () async {
      expect(await ranked(), ['p', 'h']);
      await db.update('block', {'type': 'heading1'}, where: "id = 'h'");
      expect(await ranked(), ['h', 'p']);
      await db.update('block', {'type': 'paragraph'}, where: "id = 'h'");
      expect(await ranked(), ['p', 'h']);
    });

    test('also when its entry was written before the block', () async {
      await SearchIndex.set(db, 't', 'apple');
      await db.insert('block', {
        'id': 't',
        'type': 'note',
        'order': 1.0,
        'created_at': 1,
        'updated_at': 1,
      });
      expect((await ranked()).first, 't');
    });

    test('after the upgrade of a database of version 16', () async {
      final fresh = await db.query('search_index_row', orderBy: 'block_id');
      await db.execute('DROP TRIGGER search_weight_insert');
      await db.execute('DROP TRIGGER search_weight_type');
      await db.execute('ALTER TABLE search_index_row DROP COLUMN weight');
      await SearchIndex.upgradeTo17(db);
      expect(await db.query('search_index_row', orderBy: 'block_id'), fresh);
      expect(fresh.map((r) => r['weight']), [1.0, 5.0, 1.0]);
    });

    test('the text comes with each match, in a filter too', () async {
      final results = await BlockContentDatabase.instance.searchBlocks(
        'apple',
        noteIds: {'n', for (var i = 0; i < 2000; i++) 'other$i'},
      );
      expect(results.map((r) => (r.content, r.noteId, r.noteTitle)), [
        ('apple pie', 'n', 'Fruit'),
        (
          'an apple in a rather long line of words that says little',
          'n',
          'Fruit',
        ),
      ]);
    });
  });

  test('a renamed file read from cephal.json is found by its name', () async {
    db = await openTestDatabase();
    addTearDown(() => db.close());
    await CephalTree.restoreInto(db, {
      'format': CephalTree.formatName,
      'formatVersion': CephalTree.formatVersion,
      'blocks': [
        {
          'id': 'd',
          'type': 'document',
          'content': 'attachments/1/scan.pdf',
          'properties': {'_name': 'Lease.pdf', 'extracted_text': 'zebra'},
        },
      ],
    });
    expect(await found('lease'), ['d']);
    expect(await found('zebra'), ['d']);
    expect(await found('scan'), isEmpty);
  });

  test('a database of version 15 is upgraded', () async {
    final dir = await Directory.systemTemp.createTemp('cephal_index_');
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      '${dir.path}/${BlockDatabase.fileName}',
      options: OpenDatabaseOptions(
        version: 15,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    await old.execute('DROP TRIGGER search_weight_insert');
    await old.execute('DROP TRIGGER search_weight_type');
    await old.execute('DROP TABLE search_index_row');
    for (final (id, title) in [('n1', 'Apple'), ('n2', 'Pear')]) {
      await old.insert('block', {
        'id': id,
        'type': 'note',
        'order': 1.0,
        'created_at': 1,
        'updated_at': 1,
      });
      await old.insert('block_content', {
        'id': 'c-$id',
        'block_id': id,
        'content': title,
        'created_at': 1,
        'updated_at': 1,
      });
    }
    // `n1` was indexed twice: its last entry is the one kept.
    for (final (id, text) in [('n1', 'Old'), ('n2', 'Pear'), ('n1', 'Apple')]) {
      await old.insert('block_content_fts', {'content': text, 'block_id': id});
    }
    await old.close();

    db = await BlockDatabase.instance.database;
    addTearDown(() async {
      await BlockDatabase.instance.close();
      await dir.delete(recursive: true);
    });
    expect(await found('old'), isEmpty);
    expect(await found('apple'), ['n1']);
    await SearchIndex.set(db, 'n1', 'Cherry');
    final results = await BlockContentDatabase.instance.searchBlocks('cherry');
    expect(results.map((r) => r.noteId), ['n1']);
    expect(await found('apple'), isEmpty);
    expect(await count('block_content_fts'), 2);
  });
}
