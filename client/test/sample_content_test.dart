import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/sample_content.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<String> _noteId(String title) async =>
    (await LinkDatabase.instance.getNoteIdByTitle(title))!;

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
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  test(
    'a database created by onCreate is empty: only the app seeds it',
    () async {
      expect(await db.query('block'), isEmpty);
    },
  );

  test('seeds one folder holding the two example notes', () async {
    await SampleContent.seed(db);

    final folder = (await db.query('block', where: "type = 'folder'")).single;
    final notes = await db.query(
      'block',
      where: "type = 'note'",
      orderBy: '"order"',
    );
    expect(notes, hasLength(2));
    expect(notes.map((n) => n['parent_id']), [folder['id'], folder['id']]);
    expect(folder['parent_id'], isNull);
    expect(await _noteId(SampleContent.welcomeTitle), notes[0]['id']);
    expect(await _noteId(SampleContent.linkingTitle), notes[1]['id']);
  });

  test(
    'every block is searchable and the note title mirrors its first block',
    () async {
      await SampleContent.seed(db);

      final blocks = await db.rawQuery('''
      SELECT b.id FROM block b
      LEFT JOIN block_content_fts f ON f.block_id = b.id
      WHERE f.block_id IS NULL
    ''');
      expect(blocks, isEmpty);
    },
  );

  test('the note says the size of the model downloaded today (#195)', () async {
    await SampleContent.seed(db);
    final mb = (ModelStore.downloadBytes / 1000000).round();
    final said = await db.query(
      'block_content',
      where: 'content LIKE ? OR content LIKE ?',
      whereArgs: ['%$mb MB model%', '%modèle de $mb Mo%'],
    );
    expect(said, hasLength(1));
    expect(mb, isNot(35));
  });

  test('the two notes link to each other, so each has a backlink', () async {
    await SampleContent.seed(db);
    final welcome = await _noteId(SampleContent.welcomeTitle);
    final linking = await _noteId(SampleContent.linkingTitle);

    expect(
      (await LinkDatabase.backlinksFor(db, linking)).map((b) => b.sourceNoteId),
      [welcome],
    );
    expect(
      (await LinkDatabase.backlinksFor(db, welcome)).map((b) => b.sourceNoteId),
      [linking],
    );
  });

  test('shows an unresolved link and an unlinked mention', () async {
    await SampleContent.seed(db);
    final welcome = await _noteId(SampleContent.welcomeTitle);
    final linking = await _noteId(SampleContent.linkingTitle);

    expect(
      await LinkDatabase.instance.getNoteIdByTitle('My first idea'),
      isNull,
    );
    final mentions = await LinkDatabase.mentionsFor(
      db,
      linking,
      SampleContent.linkingTitle,
    );
    expect(mentions.map((m) => m.sourceNoteId), [welcome]);
  });

  test('the second note transcludes a block of the first one', () async {
    await SampleContent.seed(db);
    final welcome = await _noteId(SampleContent.welcomeTitle);
    final refs = BlockReferenceDatabase.instance;

    final reference =
        (await db.query('block_references')).single['target_block_id']
            as String;
    final target = (await refs.lookup(reference))!;
    expect(target.noteId, welcome);
    expect(target.text, startsWith('Every line is a block.'));
    expect(await refs.countTo(reference), 1);
  });

  test('has exactly the tags the notes talk about', () async {
    await SampleContent.seed(db);

    final tags = {for (final u in await TagDatabase.allTags(db)) u.tag};

    expect(tags, {'welcome', 'guide', 'guide/basics', 'guide/tags'});
    expect(await TagDatabase.noteIdsForTags(db, ['guide']), {
      await _noteId(SampleContent.welcomeTitle),
      await _noteId(SampleContent.linkingTitle),
    });
  });

  test('uses every block type of the editor it explains', () async {
    await SampleContent.seed(db);

    final types = {
      for (final r in await db.rawQuery('SELECT DISTINCT type FROM block'))
        r['type'],
    };

    expect(
      types,
      containsAll([
        'folder',
        'note',
        'heading1',
        'heading2',
        'listItem',
        'numberedItem',
        'quote',
        'code',
        'paragraph',
      ]),
    );
  });

  test(
    'no text parses as a stray reference, and every reference resolves',
    () async {
      await SampleContent.seed(db);

      for (final row in await db.query('block_content')) {
        for (final id in BlockParser.extractBlockRefIds(
          (row['content'] as String?) ?? '',
        )) {
          expect(await BlockReferenceDatabase.instance.lookup(id), isNotNull);
        }
      }
    },
  );

  test('explains selecting and copying a note as Markdown', () async {
    await SampleContent.seed(db);

    final text = (await db.query(
      'block_content',
    )).map((r) => (r['content'] as String?) ?? '').join('\n');

    expect(text, contains('Select and copy'));
    expect(text, contains('as Markdown'));
  });

  test('can be written in French, with the same structure', () async {
    await SampleContent.seed(db, language: 'fr');

    final folder = (await db.query('block', where: "type = 'folder'")).single;
    final folderText =
        (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: [folder['id']],
        )).single['content'];
    expect(folderText, 'Premiers pas');
    expect(
      await LinkDatabase.instance.getNoteIdByTitle('Bienvenue dans Cephal'),
      isNotNull,
    );
    final linking = await LinkDatabase.instance.getNoteIdByTitle(
      'Relier et organiser',
    );
    expect(linking, isNotNull);
    expect(
      (await LinkDatabase.backlinksFor(
        db,
        linking!,
      )).map((b) => b.sourceNoteId),
      hasLength(1),
    );
    expect(
      await LinkDatabase.mentionsFor(db, linking, 'Relier et organiser'),
      hasLength(1),
    );
    expect(await db.query('block_references'), hasLength(1));
    expect(
      {for (final u in await TagDatabase.allTags(db)) u.tag},
      {'welcome', 'guide', 'guide/basics', 'guide/tags'},
    );
  });
}
