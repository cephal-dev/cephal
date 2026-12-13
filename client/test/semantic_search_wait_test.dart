import 'dart:async';
import 'dart:typed_data';

import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

/// An embedder that answers each call only once the test lets it.
class GatedEmbedder implements Embedder {
  final calls = <List<String>>[];
  final _gates = <Completer<void>>[];

  /// Lets the oldest call waiting answer.
  void release() => _gates.removeAt(0).complete();

  @override
  int get dimension => 384;

  @override
  Future<List<Float32List>> embed(List<String> texts) async {
    calls.add(texts);
    final gate = Completer<void>();
    _gates.add(gate);
    await gate.future;
    return [
      for (final _ in texts) Vectors.normalize(Float32List(384)..[0] = 1),
    ];
  }

  @override
  Future<List<int>> countTokens(List<String> texts) async => [
    for (final t in texts) t.split(' ').length + 2,
  ];

  @override
  Future<void> close() async {}
}

Future<void> _block(
  String id,
  String type,
  String content, {
  String? parentId,
}) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': 1,
    'created_at': now,
    'updated_at': now,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': now,
    'updated_at': now,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content, id],
  );
}

/// Waits until [done], for at most five seconds.
Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!done() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// The words of a search are shown as soon as they are found, whatever the
/// model does (the meaning took seconds on an iPhone).
void main() {
  late SemanticIndex previous;
  late GatedEmbedder embedder;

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
    await _block('dune', 'note', 'Dune');
    await _block('dune-t', 'heading1', 'Dune', parentId: 'dune');
    await _block('p1', 'paragraph', 'Arrakis and spice', parentId: 'dune');
    previous = SemanticIndex.instance;
    embedder = GatedEmbedder();
    SemanticIndex.instance = SemanticIndex()..useEmbedder(embedder);
  });

  tearDown(() async {
    SemanticIndex.instance = previous;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  test('the words are shown while the meaning is still looked for', () async {
    final manager = HomeStateManager();
    await _until(() => manager.nodes.isNotEmpty);

    manager.onSearchChanged('spice arrakis');
    await _until(() => embedder.calls.isNotEmpty && !manager.isSearching);
    expect(manager.isSearching, isFalse);
    expect(manager.isSemanticSearching, isTrue);
    expect(manager.hybridResults!.map((r) => r.noteId), ['dune']);

    embedder.release();
    await _until(() => !manager.isSemanticSearching);
    expect(manager.isSemanticSearching, isFalse);
    expect(manager.hybridResults!.map((r) => r.noteId), ['dune']);
  });

  test('a query overtaken while it waits never reaches the model', () async {
    final index = SemanticIndex.instance;
    final first = index.searchLatest('spice from arrakis');
    final second = index.searchLatest('spice from arrakis dunes');
    final third = index.searchLatest('the spice must flow');
    await _until(() => embedder.calls.isNotEmpty);
    embedder.release();
    expect(await first, isNotNull);
    expect(await second, isNull);
    await _until(() => embedder.calls.length == 2);
    embedder.release();
    expect(await third, isNotNull);
    expect(embedder.calls.map((c) => c.single), [
      SemanticIndex.prepare('spice from arrakis'),
      SemanticIndex.prepare('the spice must flow'),
    ]);
  });
}
