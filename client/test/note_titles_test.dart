import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _addNote(
  String id,
  String? title, {
  int createdAt = 1,
  String? headingId,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': null,
    'type': 'note',
    'order': 1.0,
    'created_at': createdAt,
    'updated_at': createdAt,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': title,
    'created_at': createdAt,
    'updated_at': createdAt,
  });
  if (headingId != null) {
    await db.insert('block', {
      'id': headingId,
      'parent_id': id,
      'type': 'heading1',
      'order': 0.0,
      'created_at': createdAt,
      'updated_at': createdAt,
    });
    await db.insert('block_content', {
      'id': 'c-$headingId',
      'block_id': headingId,
      'content': title,
      'created_at': createdAt,
      'updated_at': createdAt,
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
  });

  tearDown(() => db.close());

  group('findNoteByTitle', () {
    test(
      'matches trimmed and case-insensitively, including non-ASCII',
      () async {
        await _addNote('n1', 'Été Indien');

        expect(await NoteTitles.findNoteByTitle(db, '  été indien '), 'n1');
        expect(await NoteTitles.findNoteByTitle(db, 'Autre'), isNull);
      },
    );

    test('excludes the given note and ignores empty titles', () async {
      await _addNote('n1', 'A');
      await _addNote('n2', null);

      expect(
        await NoteTitles.findNoteByTitle(db, 'A', excludeId: 'n1'),
        isNull,
      );
      expect(await NoteTitles.findNoteByTitle(db, ''), isNull);
      expect(await NoteTitles.findNoteByTitle(db, '   '), isNull);
    });

    test('ignores folders and other block types', () async {
      await db.insert('block', {
        'id': 'f1',
        'parent_id': null,
        'type': 'folder',
        'order': 1.0,
        'created_at': 1,
        'updated_at': 1,
      });
      await db.insert('block_content', {
        'id': 'c-f1',
        'block_id': 'f1',
        'content': 'Same',
        'created_at': 1,
        'updated_at': 1,
      });

      expect(await NoteTitles.findNoteByTitle(db, 'Same'), isNull);
    });
  });

  test('uniqueTitle appends the first free counter', () async {
    await _addNote('n1', 'Idea');
    await _addNote('n2', 'Idea (2)');

    expect(await NoteTitles.uniqueTitle(db, 'idea'), 'idea (3)');
    expect(await NoteTitles.uniqueTitle(db, 'Fresh'), 'Fresh');
    expect(await NoteTitles.uniqueTitle(db, 'Idea', excludeId: 'n1'), 'Idea');
  });

  group('dedupeExisting', () {
    test('keeps the oldest title and renames the others everywhere', () async {
      await _addNote('old', 'Same', createdAt: 1, headingId: 'h-old');
      await _addNote('mid', 'same ', createdAt: 2, headingId: 'h-mid');
      await _addNote('new', 'SAME', createdAt: 3, headingId: 'h-new');

      await NoteTitles.dedupeExisting(db);

      expect(await _content('old'), 'Same');
      expect(await _content('mid'), 'same (2)');
      expect(await _content('h-mid'), 'same (2)');
      expect(await _content('new'), 'SAME (3)');
      expect(await _content('h-new'), 'SAME (3)');

      final fts = await db.rawQuery(
        "SELECT content FROM block_content_fts WHERE block_id = 'mid'",
      );
      expect(fts.single['content'], 'same (2)');
    });

    test('skips counters already taken by another note', () async {
      await _addNote('a', 'X', createdAt: 1);
      await _addNote('b', 'X', createdAt: 2);
      await _addNote('c', 'X (2)', createdAt: 3);

      await NoteTitles.dedupeExisting(db);

      expect(await _content('b'), 'X (3)');
      expect(await _content('c'), 'X (2)');
    });

    test('does nothing when titles are already unique', () async {
      await _addNote('a', 'A');
      await _addNote('b', 'B');

      await NoteTitles.dedupeExisting(db);

      expect(await _content('a'), 'A');
      expect(await _content('b'), 'B');
    });
  });
}
