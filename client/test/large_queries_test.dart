import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A workspace large enough that one `IN (...)` per id would pass SQLite's
/// limit on parameters (FR-15.3).
void main() {
  late Database db;
  const notes = 2500;

  setUp(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    final batch = db.batch();
    for (var i = 0; i < notes; i++) {
      final text = i.isEven ? 'apple pie number $i' : 'pear tart number $i';
      batch.insert('block', {
        'id': 'n$i',
        'parent_id': null,
        'type': 'note',
        'order': i.toDouble(),
        'created_at': 1,
        'updated_at': 1,
      });
      batch.insert('block_content', {
        'id': 'c$i',
        'block_id': 'n$i',
        'content': text,
        'created_at': 1,
        'updated_at': 1,
      });
      batch.rawInsert(
        'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
        [text, 'n$i'],
      );
    }
    await batch.commit(noResult: true);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  test('the text of more blocks than one statement takes', () async {
    final blocks = await BlockDatabase.instance.listHomeBlocks();
    expect(blocks, hasLength(notes));
    final contents = await BlockContentDatabase.instance.selectListBlockContent(
      blocks,
    );
    expect(contents, hasLength(notes));
  });

  test('a search filtered on more notes than one statement takes', () async {
    final ids = {for (var i = 0; i < notes; i++) 'n$i'};
    expect(ids.length, greaterThan(BlockContentDatabase.maxParameters));
    final filtered = await BlockContentDatabase.instance.searchBlocks(
      'apple',
      noteIds: ids,
    );
    final unfiltered = await BlockContentDatabase.instance.searchBlocks(
      'apple',
    );
    // Every note is in the filter: the same 50 best results either way.
    expect(filtered, hasLength(50));
    expect(
      filtered.map((r) => r.blockId).toSet(),
      unfiltered.map((r) => r.blockId).toSet(),
    );
    expect(filtered.every((r) => r.content.startsWith('apple')), isTrue);

    // Only the odd notes: no apple at all.
    final odd = {for (var i = 1; i < notes; i += 2) 'n$i'};
    expect(
      await BlockContentDatabase.instance.searchBlocks('apple', noteIds: odd),
      isEmpty,
    );
    expect(BlockType.note.name, 'note');
  });

  test(
    'a note in a folder is the note of its own title, not the folder',
    () async {
      Future<void> row(
        String id,
        String? parent,
        String type,
        String text,
      ) async {
        await db.insert('block', {
          'id': id,
          'parent_id': parent,
          'type': type,
          'order': 0,
          'created_at': 1,
          'updated_at': 1,
        });
        await db.insert('block_content', {
          'id': 'c-$id',
          'block_id': id,
          'content': text,
          'created_at': 1,
          'updated_at': 1,
        });
        await db.rawInsert(
          'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
          [text, id],
        );
      }

      await row('space', null, 'folder', 'Space');
      await row('saturn', 'space', 'note', 'Saturn');
      await row('saturn-1', 'saturn', 'paragraph', 'Saturn has rings');
      final hits = await BlockContentDatabase.instance.searchBlocks('saturn');
      expect(
        {for (final h in hits) h.blockId: h.noteId},
        {'saturn': 'saturn', 'saturn-1': 'saturn'},
      );
      expect(hits.firstWhere((h) => h.blockId == 'saturn').noteTitle, 'Saturn');
      // A filter on the note keeps its title hit.
      final filtered = await BlockContentDatabase.instance.searchBlocks(
        'saturn',
        noteIds: {'saturn'},
      );
      expect(filtered.map((h) => h.blockId).toSet(), {'saturn', 'saturn-1'});
    },
  );
}
