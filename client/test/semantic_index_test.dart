import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Words hashed into the vector: texts sharing words are close. Enough to
/// test the index without the model.
class BagOfWords implements Embedder {
  int calls = 0;
  int texts = 0;
  final seen = <String>[];

  @override
  int get dimension => 384;

  @override
  Future<List<Float32List>> embed(List<String> list) async {
    calls++;
    texts += list.length;
    seen.addAll(list);
    return [
      for (final t in list)
        () {
          final v = Float32List(384);
          for (final w in t.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
            if (w.length < 3) continue;
            v[w.hashCode % 384] += 1;
          }
          return Vectors.normalize(v);
        }(),
    ];
  }

  @override
  Future<List<int>> countTokens(List<String> texts) async => [
    for (final t in texts) t.split(' ').length + 2,
  ];

  @override
  Future<void> close() async {}
}

late Database db;
var _clock = 1000;

Future<void> note(String id, String title, List<String> blocks) async {
  await db.insert('block', {
    'id': id,
    'parent_id': null,
    'type': 'note',
    'order': 0,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': title,
    'created_at': 1,
    'updated_at': 1,
  });
  final all = ['$title', ...blocks];
  for (var i = 0; i < all.length; i++) {
    await block('$id-$i', id, all[i], type: i == 0 ? 'heading1' : 'paragraph');
  }
}

Future<void> block(
  String id,
  String parent,
  String text, {
  String type = 'paragraph',
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parent,
    'type': type,
    'order': 1,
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
}

Future<void> setText(String id, String text) async {
  _clock += 1000000;
  await db.update(
    'block_content',
    {
      'content': text,
      'updated_at': DateTime.now().millisecondsSinceEpoch + _clock,
    },
    where: 'block_id = ?',
    whereArgs: [id],
  );
}

void main() {
  late SemanticIndex index;
  late BagOfWords words;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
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
    words = BagOfWords();
    index = SemanticIndex(pause: Duration.zero)..useEmbedder(words);

    await note('cook', 'Bread', [
      'Bake sourdough bread with flour water salt',
      'The oven must be very hot for bread',
    ]);
    await note('stars', 'Astronomy', [
      'Neutron stars and black holes in the galaxy',
      'Telescope nights watching stars',
    ]);
    await note('code', 'Programming', [
      'Dart isolates run code in parallel',
      'ok', // too short for a vector
    ]);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  test('each note is cut into passages, and gets a mean', () async {
    // Short blocks are packed with their note's title in front: one
    // passage per note here.
    expect(await index.update(), 3);
    expect(await index.counts(), (passages: 3, notes: 3));
    final cook = await db.query(
      'chunk_embedding',
      where: "note_id = 'cook'",
    );
    expect(cook.single['block_ids'], 'cook-1 cook-2');
    expect(words.seen, contains(
      'Bread › Bake sourdough bread with flour water salt '
      'The oven must be very hot for bread',
    ));
  });

  test('a search finds notes by their closest passage, and shows the block '
      'that shares most words with the query', () async {
    await index.update();
    final found = await index.search('hot oven for bread', minSimilarity: 0.1);
    expect(found.first.noteId, 'cook');
    expect(found.first.noteTitle, 'Bread');
    expect(found.first.blockId, 'cook-2');
    expect(found.first.blockText, 'The oven must be very hot for bread');
    expect(found.first.similarity, greaterThan(0.5));
    expect(found.map((m) => m.noteId), isNot(contains('code')));
    expect(await index.search('?!'), isEmpty);
  });

  test('only what changed is embedded again', () async {
    await index.update();
    final before = words.texts;
    expect(await index.update(), 0);
    expect(words.texts, before);

    await setText('stars-1', 'Comets and stars');
    expect(await index.update(), 1);
    // The same text again: the note is cut again, its passage is the same.
    await setText('stars-1', 'Comets and stars');
    expect(await index.update(), 0);
  });

  test('after a save, only the saved note is looked at', () async {
    await index.update();
    await setText('stars-1', 'Comets and stars');
    await setText('cook-1', 'Rye bread');
    // Only "stars" was saved: the change in "cook" waits for a full check.
    expect(await index.updateNotes({'stars'}), 1);
    final found = await index.search('comets', minSimilarity: 0.1);
    expect(found.first.noteId, 'stars');
    expect(await index.update(), 1);
  });

  test('deleted, moved and code blocks follow the text', () async {
    await index.update();
    // Deleted: the note is cut again.
    await db.delete('block', where: 'id = ?', whereArgs: ['cook-2']);
    await index.update();
    var found = await index.search('oven hot', minSimilarity: 0.1);
    expect(found.where((m) => m.blockId == 'cook-2'), isEmpty);

    // Moved to another note: both are cut again.
    await db.update(
      'block',
      {'parent_id': 'code'},
      where: 'id = ?',
      whereArgs: ['stars-2'],
    );
    await index.update();
    found = await index.search('telescope nights', minSimilarity: 0.1);
    expect(found.first.noteId, 'code');
    expect(found.first.blockId, 'stars-2');

    // Turned into code: not prose.
    await db.update(
      'block',
      {'type': 'code'},
      where: 'id = ?',
      whereArgs: ['code-1'],
    );
    await index.update();
    final code = await db.query('chunk_embedding', where: "note_id = 'code'");
    expect(code.single['block_ids'], 'stars-2');

    // A whole note deleted.
    await db.delete('block', where: 'parent_id = ?', whereArgs: ['cook']);
    await db.delete('block', where: 'id = ?', whereArgs: ['cook']);
    await index.update();
    expect(await index.counts(), (passages: 2, notes: 2));
  });

  test('a long note is cut in several passages, a heading starts one',
      () async {
    final long = List.filled(70, 'river').join(' ');
    await note('trip', 'Trip', [long, long]);
    await block('trip-h', 'trip', 'Boats', type: 'heading2');
    await db.update(
      'block',
      {'order': 2},
      where: 'id = ?',
      whereArgs: ['trip-h'],
    );
    await block('trip-3', 'trip', 'Sailing on the lake');
    await db.update(
      'block',
      {'order': 3},
      where: 'id = ?',
      whereArgs: ['trip-3'],
    );
    await index.update();
    final rows = await db.query(
      'chunk_embedding',
      where: "note_id = 'trip'",
      orderBy: 'seq',
    );
    expect([for (final r in rows) r['block_ids']], [
      'trip-1',
      'trip-2',
      'trip-h trip-3',
    ]);
    expect(words.seen, contains('Trip › Boats Sailing on the lake'));
  });

  test('an image or a PDF is found by its extracted text, shown by its '
      'name (#191)', () async {
    await block(
      'pdf',
      'stars',
      'attachments/1/catalogue.pdf',
      type: 'document',
    );
    // After the note's blocks: the title is the first one.
    await db.update('block', {'order': 5}, where: "id = 'pdf'");
    await index.update();
    // No text yet: nothing to read, not even the file name.
    expect(await db.query('chunk_embedding', where: 'media = 1'), isEmpty);
    _clock += 1000000;
    await db.insert('block_property', {
      'id': 'x-pdf',
      'block_id': 'pdf',
      'key': 'extracted_text',
      'value': 'Sourdough flour catalogue of mills',
      'created_at': 1,
      'updated_at': DateTime.now().millisecondsSinceEpoch + _clock,
    });
    await index.update();
    // Cut on its own, named by its file.
    expect(
      words.seen,
      contains('Astronomy › catalogue.pdf › Sourdough flour catalogue of mills'),
    );
    final found = await index.search('sourdough mills', minSimilarity: 0.1);
    final match = found.firstWhere((m) => m.blockId == 'pdf');
    expect(match.noteId, 'stars');
    expect(match.blockText, 'catalogue.pdf');
  });

  test('related notes rank by the whole note', () async {
    await note('cook2', 'Pizza', ['Pizza dough in a hot oven with flour']);
    await index.update();
    final related = await index.related('cook', minSimilarity: 0.05);
    expect(related.first.noteId, 'cook2');
    expect(related.map((m) => m.noteId), isNot(contains('cook')));
  });

  test('turned off, no vector is kept and nothing is searched', () async {
    await index.update();
    await index.disable();
    expect(await index.counts(), (passages: 0, notes: 0));
    expect(await index.search('bread'), isEmpty);
    expect(await index.update(), 0);
    expect(index.enabled, isFalse);
  });

  test('text is read without the markup', () {
    expect(
      SemanticIndex.prepare(
        'See [[Bread]] **now** ((abc-123)) #food/italian `x`',
      ),
      'See Bread now food italian x',
    );
    expect(SemanticIndex.worthEmbedding('- ✓'), isFalse);
    expect(SemanticIndex.worthEmbedding('cat'), isTrue);
  });

  final modelDir = Platform.environment['CEPHAL_MODEL_DIR'];
  test(
    'with bge-micro, a question finds the note that answers it',
    () async {
      index = SemanticIndex(pause: Duration.zero)
        ..useEmbedder(await LocalEmbedder.load(modelDir!));
      await note('garden', 'Garden', [
        'Tomatoes need sun and regular watering in summer',
      ]);
      await note('money', 'Budget', [
        'Monthly expenses: rent, food, transport',
      ]);
      await index.update();
      // No word in common with the notes.
      final found = await index.search('how do I grow vegetables?');
      expect(found, isNotEmpty);
      expect(found.first.noteId, 'garden');
      final telescope = await index.search('looking at planets at night');
      expect(telescope.first.noteId, 'stars');
    },
    skip:
        modelDir != null && File('$modelDir/model.safetensors').existsSync()
            ? false
            : 'set CEPHAL_MODEL_DIR to run with the model',
  );
}
