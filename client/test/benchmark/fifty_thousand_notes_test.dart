@Tags(['benchmark'])
@Timeout(Duration(minutes: 60))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/graph/force_layout.dart';
import 'package:Cephal/graph/graph_parts.dart';
import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/hybrid_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Load test with 50 000 real notes (FR-15.2, FR-15.3, FR-7.8 to FR-7.14).
///
/// Needs data that is not in the repository; skipped without it:
/// - CEPHAL_BENCH_DIR: `notes.jsonl` (one note per line: `title`, `blocks`)
///   and `vectors.bin` (for each block in order, title first: a float32
///   scale and 384 int8 values, scale 0 for a block with no vector), made
///   from Simple English Wikipedia with onnxruntime and bge-micro;
/// - CEPHAL_MODEL_DIR (optional): bge-micro, to embed the queries and time
///   the Dart engine.
///
/// It writes `report.md` in CEPHAL_BENCH_DIR. Run with
/// `flutter test test/benchmark --tags benchmark`.
final benchDir = Platform.environment['CEPHAL_BENCH_DIR'];
final modelDir = Platform.environment['CEPHAL_MODEL_DIR'];

/// Looks up a passage's vector from the vectors stored for its blocks:
/// the mean of the blocks of the note (found by the title in front) whose
/// text is in the passage. The model is not run.
class _StoredEmbedder implements Embedder {
  _StoredEmbedder(this.byTitle);

  final Map<String, List<(String, Float32List)>> byTitle;

  @override
  int get dimension => 384;

  @override
  Future<List<Float32List>> embed(List<String> list) async => [
    for (final t in list)
      () {
        final blocks = byTitle[t.split(' › ').first] ?? const [];
        final mine = [
          for (final (text, v) in blocks)
            if (t.contains(text)) v,
        ];
        if (mine.isEmpty) return Vectors.normalize(Float32List(384)..[0] = 1);
        return Vectors.normalize(Vectors.mean(mine, 384));
      }(),
  ];

  /// About 1.4 tokens per word.
  @override
  Future<List<int>> countTokens(List<String> texts) async => [
    for (final t in texts) (t.split(' ').length * 1.4).ceil() + 2,
  ];

  @override
  Future<void> close() async {}
}

String _ms(Duration d) => '${(d.inMicroseconds / 1000).toStringAsFixed(1)} ms';

Duration _median(List<Duration> l) {
  final s = [...l]..sort();
  return s[s.length ~/ 2];
}

Duration _max(List<Duration> l) => l.reduce((a, b) => a > b ? a : b);

Future<(T, Duration)> _time<T>(Future<T> Function() f) async {
  final sw = Stopwatch()..start();
  final r = await f();
  return (r, sw.elapsed);
}

void main() {
  test(
    '50 000 notes: load, home, keyword and semantic search',
    () async {
      final report = StringBuffer('# 50 000 notes\n\n');
      void line(String s) {
        report.writeln(s);
        // ignore: avoid_print
        print(s);
      }

      line(
        'Machine: ${Platform.numberOfProcessors} cores, '
        '${Platform.operatingSystem}. `flutter test` runs Dart in JIT mode; '
        'a release build is compiled ahead of time.\n',
      );

      SharedPreferences.setMockInitialValues({});
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('cephal_bench');
      await databaseFactoryFfi.setDatabasesPath(dir.path);
      BlockDatabase.useDatabaseForTesting(null);
      AttachmentStore.instance = AttachmentStore(dir.path);
      final db = await BlockDatabase.instance.database;

      // ------------------------------------------------------------- load
      final notes = [
        for (final l
            in File(p.join(benchDir!, 'notes.jsonl')).readAsLinesSync())
          jsonDecode(l) as Map<String, dynamic>,
      ];
      expect(notes.length, 50000);
      final blockIds = <String>[];
      final blockNotes = <String>[];
      final blockTexts = <String>[];
      final now = DateTime.now().millisecondsSinceEpoch;

      var sw = Stopwatch()..start();
      const perFolder = 1000;
      for (var f = 0; f * perFolder < notes.length; f++) {
        final folderId = 'folder-$f';
        await db.transaction((txn) async {
          final batch = txn.batch();
          final searchable = <String, String>{};
          void add(
            String id,
            String? parent,
            String type,
            double order,
            String text,
          ) {
            batch.insert('block', {
              'id': id,
              'parent_id': parent,
              'type': type,
              'order': order,
              'created_at': now,
              'updated_at': now,
            });
            batch.insert('block_content', {
              'id': 'c-$id',
              'block_id': id,
              'content': text,
              'created_at': now,
              'updated_at': now,
            });
            searchable[id] = text;
          }

          add(folderId, null, 'folder', f.toDouble(), 'Wikipedia ${f + 1}');
          for (
            var i = f * perFolder;
            i < (f + 1) * perFolder && i < notes.length;
            i++
          ) {
            final note = notes[i];
            final noteId = 'n$i';
            final title = note['title'] as String;
            add(noteId, folderId, 'note', (i % perFolder).toDouble(), title);
            final texts = [title, ...(note['blocks'] as List).cast<String>()];
            for (var b = 0; b < texts.length; b++) {
              final id = 'n$i-$b';
              add(
                id,
                noteId,
                b == 0 ? 'heading1' : 'paragraph',
                b.toDouble(),
                texts[b],
              );
              blockIds.add(id);
              blockNotes.add(noteId);
              blockTexts.add(texts[b]);
            }
          }
          await batch.commit(noResult: true);
          await SearchIndex.setAll(txn, searchable);
        });
      }
      final loadTime = sw.elapsed;
      // The title of a note is its first block.
      final titleIndex = <String, int>{};
      for (var i = 0; i < blockIds.length; i++) {
        titleIndex.putIfAbsent(blockNotes[i], () => i);
      }
      int blockIndexOfTitle(int i) => titleIndex[blockNotes[i]]!;
      line('## Loading\n');
      line(
        '- ${notes.length} notes, ${blockIds.length} text blocks, in 50 folders: '
        '${(loadTime.inMilliseconds / 1000).toStringAsFixed(1)} s '
        '(${(notes.length / loadTime.inMilliseconds * 1000).round()} notes/s, '
        'batched inserts with the full-text index)',
      );
      final size = File(p.join(dir.path, BlockDatabase.fileName)).lengthSync();
      line('- database file: ${(size / 1e6).toStringAsFixed(0)} MB\n');

      // ------------------------------------------------------------- home
      line('## Home screen (FR-15.3)\n');
      final home = HomeStateManager();
      // The constructor starts a first load; let it end.
      await Future<void>.delayed(const Duration(seconds: 2));
      final homeTimes = <Duration>[];
      for (var r = 0; r < 3; r++) {
        homeTimes.add((await _time(home.loadBlocks)).$2);
      }
      line(
        '- `loadBlocks` (the items of the root, sorted, and the pins): median ${_ms(_median(homeTimes))}',
      );
      // 50 folders, and the "Getting started" folder of a new database.
      expect(home.nodes.length, greaterThanOrEqualTo(50));
      final (blocks, list) = await _time(BlockDatabase.instance.listHomeBlocks);
      line(
        '- for comparison, reading every note and folder (${blocks.length} '
        'rows), as the home screen did before: ${_ms(list)}',
      );
      final (contents, text) = await _time(
        () => BlockContentDatabase.instance.selectListBlockContent(blocks),
      );
      line('  - their text: ${_ms(text)}');
      final sw2 = Stopwatch()..start();
      BlockNode.buildRootNodes(blocks, contents);
      line('  - building the tree: ${_ms(sw2.elapsed)}');
      final (_, folder) = await _time(
        () => home.loadFolderContents('folder-7', 'Wikipedia 8'),
      );
      line('- opening a folder of 1 000 notes: ${_ms(folder)}\n');

      // ----------------------------------------------------------- keyword
      line('## Keyword search (FR-15.2, target under 100 ms)\n');
      const keywordQueries = [
        'football',
        'river',
        'album',
        'Paris',
        'volcano',
        'computer program',
        'United States',
        'species of',
        'xylophone',
        'zzzzqx',
      ];
      final keywordTimes = <Duration>[];
      line('| query | results | time |\n|---|---|---|');
      for (final q in keywordQueries) {
        // Warm once, then time.
        await BlockContentDatabase.instance.searchBlocks(q);
        final (r, t) = await _time(
          () => BlockContentDatabase.instance.searchBlocks(q),
        );
        keywordTimes.add(t);
        line('| $q | ${r.length} | ${_ms(t)} |');
      }
      line(
        '\nMedian ${_ms(_median(keywordTimes))}, slowest ${_ms(_max(keywordTimes))}.\n',
      );

      // A filter as large as a tag shared by half the notes.
      final half = {for (var i = 0; i < 25000; i++) 'n$i'};
      await BlockContentDatabase.instance.searchBlocks('river', noteIds: half);
      final (filtered, filteredTime) = await _time(
        () =>
            BlockContentDatabase.instance.searchBlocks('river', noteIds: half),
      );
      line(
        '- "river" in 25 000 filtered notes (a tag on half of them): '
        '${filtered.length} results, ${_ms(filteredTime)}\n',
      );

      // ------------------------------------------------------------- graph
      line('## Graph (FR-8.1, FR-8.2, FR-8.5)\n');
      // The Wikipedia notes have no links: give each two links to other
      // notes, more often to the first ones (a few hubs, as in real notes),
      // and one of 200 tags.
      final random = math.Random(8);
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (var i = 0; i < notes.length; i++) {
          for (var k = 0; k < 2; k++) {
            final hub = random.nextDouble() < 0.3;
            var t = hub ? random.nextInt(200) : random.nextInt(notes.length);
            if (t == i) t = (t + 1) % notes.length;
            batch.insert('links', {
              'id': 'link-$i-$k',
              'source_block_id': 'n$i-1',
              'target_note_id': 'n$t',
              'created_at': now,
            });
          }
          batch.insert('block_tags', {
            'block_id': 'n$i-1',
            'tag': 'topic${i % 200}',
          });
        }
        await batch.commit(noResult: true);
      });
      line('- ${notes.length * 2} links and one of 200 tags per note, added');
      await GraphService.global(db);
      final (global, globalTime) = await _time(() => GraphService.global(db));
      expect(global.sampled, isTrue);
      expect(global.nodes.length, lessThanOrEqualTo(GraphService.sampleSize));
      expect(global.totalNotes, greaterThanOrEqualTo(notes.length));
      line(
        '- global graph, sampled: ${global.noteCount} notes and '
        '${global.nodes.length - global.noteCount} tags of '
        '${global.totalNotes} notes, ${global.edges.length} edges: '
        '${_ms(globalTime)}',
      );
      final (tagged, taggedTime) = await _time(
        () => GraphService.global(
          db,
          filter: const GraphFilter(tags: {'topic7'}),
        ),
      );
      line(
        '- filtered on one tag: ${tagged.totalNotes} notes: ${_ms(taggedTime)}',
      );
      final (recent, recentTime) = await _time(
        () => GraphService.global(
          db,
          filter: GraphFilter(
            changedSince: DateTime.now().subtract(const Duration(days: 7)),
          ),
        ),
      );
      line(
        '- filtered on the last 7 days (${recent.totalNotes} notes): '
        '${_ms(recentTime)}',
      );
      final layoutInput = layoutInputFor(global);
      final (_, layoutTime) = await _time(
        () async => ForceLayout.run(layoutInput),
      );
      final (_, isolateTime) = await _time(
        () => ForceLayout.compute(layoutInput),
      );
      line(
        '- its layout: ${_ms(layoutTime)} (${_ms(isolateTime)} in an isolate, '
        'off the UI thread)',
      );
      for (final (id, depth) in [('n5', 1), ('n5', 2), ('n30000', 2)]) {
        final (local, localTime) = await _time(
          () => GraphService.local(db, id, depth: depth),
        );
        final (_, localLayout) = await _time(
          () async => ForceLayout.run(layoutInputFor(local, fixedId: id)),
        );
        line(
          '- local graph of ${id == 'n5' ? 'a hub' : 'an ordinary note'}, '
          '$depth level${depth > 1 ? 's' : ''}: ${local.noteCount} notes, '
          '${local.edges.length} edges: ${_ms(localTime)}, '
          'layout ${_ms(localLayout)}',
        );
      }
      line('');

      // ---------------------------------------------------------- semantic
      line('## Semantic index (FR-7.8, FR-7.14)\n');
      final bytes = File(p.join(benchDir!, 'vectors.bin')).readAsBytesSync();
      expect(bytes.length, blockIds.length * 388);
      final data = ByteData.sublistView(bytes);
      // Passages get the mean of the stored vectors of their blocks: the
      // vectors were made one per block.
      final byTitle = <String, List<(String, Float32List)>>{};
      for (var i = 0; i < blockIds.length; i++) {
        final scale = data.getFloat32(i * 388, Endian.little);
        if (scale == 0) continue;
        final title = SemanticIndex.prepare(blockTexts[blockIndexOfTitle(i)]);
        (byTitle[title] ??= []).add((
          SemanticIndex.prepare(blockTexts[i]),
          Vectors.dequantize(
            Uint8List.sublistView(bytes, i * 388 + 4, i * 388 + 388),
            scale,
          ),
        ));
      }
      final stored = _StoredEmbedder(byTitle);
      final index = SemanticIndex(pause: Duration.zero)..useEmbedder(stored);
      final (embedded, catchUp) = await _time(index.update);
      final counts = await index.counts();
      expect(counts.notes, greaterThanOrEqualTo(50000));
      line(
        '- the first update over 50 000 notes: each note cut into passages, '
        '$embedded passages written (their vectors looked up, not computed): '
        '${_ms(catchUp)}',
      );
      final (_, second) = await _time(index.update);
      line('- the next update, nothing changed: ${_ms(second)}');
      await db.update(
        'block_content',
        {
          'content': 'A new sentence about rivers and boats.',
          'updated_at': DateTime.now().millisecondsSinceEpoch + 5000,
        },
        where: 'block_id = ?',
        whereArgs: ['n123-1'],
      );
      final (one, saved) = await _time(() => index.updateNotes({'n123'}));
      expect(one, 1);
      line(
        '- after a save, the update of that note only (cut again, one passage '
        'embedded): ${_ms(saved)}',
      );
      final size2 = File(p.join(dir.path, BlockDatabase.fileName)).lengthSync();
      line(
        '- database file with the vectors: ${(size2 / 1e6).toStringAsFixed(0)} MB '
        '(+${((size2 - size) / 1e6).toStringAsFixed(0)} MB)\n',
      );

      if (modelDir == null) {
        line(
          'CEPHAL_MODEL_DIR not set: no query can be embedded, the semantic search is not timed.',
        );
      } else {
        final local = await LocalEmbedder.load(modelDir!);
        final engine = SemanticIndex(pause: Duration.zero)..useEmbedder(local);

        line('## Semantic search (FR-7.9, FR-7.10)\n');
        const queries = [
          'planets that go around the sun',
          'famous football players from Brazil',
          'a rock band from England',
          'illness caused by a virus',
          'how volcanoes erupt',
          'composers of classical music',
          'a small town in France',
          'chemical elements that are metals',
        ];
        // The first search reads the 50 000 note vectors into memory.
        final (_, first) = await _time(() => engine.search('warm up'));
        line(
          '- first search, reading the 50 000 note vectors into memory: ${_ms(first)}',
        );
        final searchTimes = <Duration>[];
        final embedTimes = <Duration>[];
        line(
          '\n| query | best notes (similarity) | embed | search |\n|---|---|---|---|',
        );
        for (final q in queries) {
          final (_, e) = await _time(() => local.embed([q]));
          final (found, t) = await _time(() => engine.search(q, limit: 3));
          embedTimes.add(e);
          searchTimes.add(t - e);
          line(
            '| $q | ${found.map((m) => '${m.noteTitle} (${m.similarity.toStringAsFixed(2)})').join(', ')} '
            '| ${_ms(e)} | ${_ms(t - e)} |',
          );
          expect(found, isNotEmpty, reason: q);
        }
        line(
          '\nSearch without the query vector: median ${_ms(_median(searchTimes))}, '
          'slowest ${_ms(_max(searchTimes))}. The query vector: median '
          '${_ms(_median(embedTimes))}.\n',
        );

        final relatedTimes = <Duration>[];
        line('| note | related notes |\n|---|---|');
        for (final i in [7, 1234, 22222, 40001, 49999]) {
          final (found, t) = await _time(() => engine.related('n$i'));
          relatedTimes.add(t);
          line(
            '| ${notes[i]['title']} | ${found.take(3).map((m) => '${m.noteTitle} (${m.similarity.toStringAsFixed(2)})').join(', ')} |',
          );
        }
        line('\nRelated notes: median ${_ms(_median(relatedTimes))}.\n');

        // ------------------------------------------------- hybrid search
        line('## Hybrid search: which finds the right note (FR-7.9)\n');
        line(
          '30 queries written by hand, each with the note that answers it. '
          'Hit@1 and hit@5: share of queries whose note is first, or in the '
          'first five; MRR: mean of 1 / rank (0 past rank 10).\n',
        );
        const evaluation = {
          'exact name': {
            'Saturn': 'Saturn',
            'Damon Albarn': 'Damon Albarn',
            "Kepler's laws": "Kepler's laws",
            'Hong Kong flu': 'Hong Kong flu',
            'malaria': 'Malaria',
            'calculus': 'Calculus',
            'glacier': 'Glacier',
            'penguin': 'Penguin',
            'Olympic Games': 'Olympic Games',
            'telephone': 'Telephone',
          },
          'rephrased': {
            'ringed planet sixth from the sun': 'Saturn',
            'the biggest gas giant': 'Jupiter',
            'mountain that spits molten rock': 'Volcano',
            'the 1968 pandemic that started in Asia': 'Hong Kong flu',
            'disease spread by mosquito bites': 'Malaria',
            'insects that make honey': 'Bee',
            'birds that swim but cannot fly': 'Penguin',
            'the force that makes things fall down': 'Gravity',
            'study of the mind and behaviour': 'Psychology',
            'two-wheeled vehicle you pedal': 'Bicycle',
          },
          'mixed': {
            'Albarn English singer': 'Damon Albarn',
            'Rome capital of Italy': 'Rome',
            'potato vegetable plant': 'Potato',
            'Egypt country in Africa': 'Egypt',
            'tennis racket sport': 'Tennis',
            'camera taking photographs': 'Camera',
            'radio signals over long distance': 'Radio',
            'Islam religion of Muslims': 'Islam',
            'mathematics numbers and shapes': 'Mathematics',
            'lake large body of water': 'Lake',
          },
        };
        final idOf = {
          for (var i = 0; i < notes.length; i++)
            notes[i]['title'] as String: 'n$i',
        };
        int? rankIn(List<String> ids, String target) {
          final i = ids.indexOf(target);
          return i == -1 ? null : i + 1;
        }

        List<String> unique(Iterable<String> ids) => {...ids}.toList();
        const weights = [0.5, 0.8, 1.0, 1.5];
        final methods = [
          'bm25',
          'semantic',
          for (final w in weights) 'hybrid $w',
        ];
        final ranks = {
          for (final c in evaluation.keys)
            c: {for (final m in methods) m: <int?>[]},
        };
        final misses = <String>[];
        for (final MapEntry(key: group, value: queries) in evaluation.entries) {
          for (final MapEntry(key: q, value: title) in queries.entries) {
            final target = idOf[title]!;
            final words = await BlockContentDatabase.instance.searchBlocks(q);
            final meaning = await engine.search(q, limit: 20);
            ranks[group]!['bm25']!.add(
              rankIn(unique(words.map((r) => r.noteId)), target),
            );
            ranks[group]!['semantic']!.add(
              rankIn([for (final m in meaning) m.noteId], target),
            );
            for (final w in weights) {
              final fused = HybridSearch.fuse(words, meaning, meaningWeight: w);
              ranks[group]!['hybrid $w']!.add(
                rankIn([for (final r in fused) r.noteId], target),
              );
            }
            final h = rankIn([
              for (final r in HybridSearch.fuse(words, meaning)) r.noteId,
            ], target);
            if (h == null || h > 5)
              misses.add('"$q" → $title: hybrid rank ${h ?? '–'}');
          }
        }
        String score(List<int?> r) {
          final n = r.length;
          final at1 = r.where((x) => x == 1).length / n;
          final at5 = r.where((x) => x != null && x <= 5).length / n;
          final mrr =
              r.fold<double>(
                0,
                (a, x) => a + (x != null && x <= 10 ? 1 / x : 0),
              ) /
              n;
          return '${(at1 * 100).round()} % / ${(at5 * 100).round()} % / ${mrr.toStringAsFixed(2)}';
        }

        line('| method | ${evaluation.keys.join(' | ')} | all |');
        line('|---|${evaluation.keys.map((_) => '---|').join()}---|');
        for (final m in methods) {
          final all = [for (final c in evaluation.keys) ...ranks[c]![m]!];
          line(
            '| $m${m == 'hybrid ${HybridSearch.meaningWeight}' ? ' (used)' : ''} | '
            '${evaluation.keys.map((c) => score(ranks[c]![m]!)).join(' | ')} | ${score(all)} |',
          );
        }
        line(
          '\nEach cell: hit@1 / hit@5 / MRR. "hybrid w": meaning weighs w, words 1.\n',
        );
        if (misses.isNotEmpty) {
          line('Not in the first five with the hybrid search:\n');
          for (final m in misses) {
            line('- $m');
          }
          line('');
        }

        // The Dart engine on real blocks: speed, and the same vectors as the
        // ones made by onnxruntime.
        line('## Dart engine on 200 blocks\n');
        sw = Stopwatch()..start();
        var tokens = 0;
        var worst = 1.0;
        var compared = 0;
        for (var k = 0; k < 200; k++) {
          final i = (k * 1229) % blockIds.length;
          final text = SemanticIndex.prepare(blockTexts[i]);
          final scale = data.getFloat32(i * 388, Endian.little);
          final v = local.embedOne(text);
          tokens += text.split(' ').length;
          if (scale == 0) continue;
          final ref = Vectors.dequantize(
            Uint8List.sublistView(bytes, i * 388 + 4, i * 388 + 388),
            scale,
          );
          final cos = Vectors.dot(v, Vectors.normalize(ref));
          if (cos < worst) worst = cos;
          compared++;
        }
        final perBlock = sw.elapsedMilliseconds / 200;
        line(
          '- ${perBlock.toStringAsFixed(0)} ms per block on one core (about '
          '${(tokens / 200).toStringAsFixed(0)} words each, cut at 128 tokens)',
        );
        line(
          '- the whole index of ${blockIds.length} blocks would take about '
          '${(perBlock * blockIds.length / 3600000).toStringAsFixed(1)} h in '
          'the background',
        );
        line(
          '- against onnxruntime on $compared blocks: lowest cosine '
          '${worst.toStringAsFixed(4)} (1 is identical; the stored vectors are '
          'rounded to bytes)\n',
        );
        expect(worst, greaterThan(0.99));
        await local.close();
      }

      File(p.join(benchDir!, 'report.md')).writeAsStringSync(report.toString());
      home.dispose();
      await BlockDatabase.instance.close();
      await dir.delete(recursive: true);
    },
    skip:
        benchDir != null && File(p.join(benchDir!, 'vectors.bin')).existsSync()
            ? false
            : 'set CEPHAL_BENCH_DIR to the 50 000-note data to run',
  );
}
