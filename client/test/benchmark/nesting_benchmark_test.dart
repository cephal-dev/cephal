@Tags(['benchmark'])
@Timeout(Duration(minutes: 60))
library;

import 'dart:io';
import 'dart:math';

import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The recursive queries of nested blocks on a large workspace (nesting
/// design §9, FR-3.28, FR-15.x).
///
/// It makes its own data: CEPHAL_NESTING_NOTES notes (50 000 by default) of
/// 20 blocks, with tags, links and to-dos, in a file database. Each query is
/// timed on the flat workspace, then again after about 40 % of the blocks
/// are nested under an earlier block of their note (up to 4 levels), so the
/// table shows what nesting costs. It prints the table, and writes it to
/// CEPHAL_NESTING_REPORT when set. It takes about 10 minutes, so it runs only
/// when CEPHAL_NESTING_NOTES is set, like the other load tests run only with
/// their data: `CEPHAL_NESTING_NOTES=50000 flutter test
/// test/benchmark/nesting_benchmark_test.dart --tags benchmark`.
final _wanted = Platform.environment['CEPHAL_NESTING_NOTES'];
final _notes = int.tryParse(_wanted ?? '') ?? 50000;
const _blocksPerNote = 20;

void main() {
  sqfliteFfiInit();

  test('recursive queries on ${_notes ~/ 1000}k notes', () async {
    final dir = await Directory.systemTemp.createTemp('cephal_nesting_');
    final db = await databaseFactoryFfi.openDatabase(
      '${dir.path}/bench.db',
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    await db.execute('PRAGMA journal_mode = WAL');
    await db.execute('PRAGMA synchronous = OFF');
    BlockDatabase.useDatabaseForTesting(db);
    final random = Random(42);
    final words = [for (var i = 0; i < 5000; i++) 'w$i'];
    String sentence() => [
      for (var i = 0; i < 8; i++) words[random.nextInt(words.length)],
    ].join(' ');

    // Every content block, by note, for nesting later.
    final blocksOf = <String, List<String>>{};
    final built = Stopwatch()..start();
    for (var start = 0; start < _notes; start += 1000) {
      await db.transaction((txn) async {
        final batch = txn.batch();
        final searchable = <String, String>{};
        for (var n = start; n < min(start + 1000, _notes); n++) {
          final note = 'n$n';
          void block(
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
              'created_at': 1,
              'updated_at': 1,
            });
            batch.insert('block_content', {
              'id': 'c$id',
              'block_id': id,
              'content': text,
              'created_at': 1,
              'updated_at': 1,
            });
            searchable[id] = text;
          }

          block(note, null, 'note', n.toDouble(), 'Note $n');
          block('${note}t', note, 'heading1', 0, 'Note $n');
          final ids = <String>[];
          for (var b = 1; b < _blocksPerNote; b++) {
            final id = '${note}b$b';
            final roll = random.nextInt(100);
            var text = sentence();
            var type = 'paragraph';
            if (roll < 5) {
              final tag = 'topic/${random.nextInt(50)}';
              text = '$text #$tag';
              batch.insert('block_tags', {'block_id': id, 'tag': tag});
            } else if (roll < 10) {
              // A few popular notes get most links, as in real notes.
              final target =
                  'n${random.nextInt(random.nextBool() ? 100 : _notes)}';
              text = '$text [[Note ${target.substring(1)}]]';
              batch.insert('links', {
                'id': 'l$id',
                'source_block_id': id,
                'target_note_id': target,
                'created_at': 1,
              });
            } else if (roll < 15) {
              type = 'todoItem';
            }
            block(id, note, type, b.toDouble(), text);
            ids.add(id);
          }
          blocksOf[note] = ids;
        }
        await batch.commit(noResult: true);
        await SearchIndex.setAll(txn, searchable);
      });
    }
    built.stop();

    final timings = <String, List<String>>{};
    Future<void> measure(String phase) async {
      Future<void> time(
        String name,
        int runs,
        Future<void> Function(int) run,
      ) async {
        await run(0); // warm up
        final samples = <int>[];
        for (var i = 1; i <= runs; i++) {
          final watch = Stopwatch()..start();
          await run(i);
          samples.add(watch.elapsedMicroseconds);
        }
        samples.sort();
        final median = samples[samples.length ~/ 2] / 1000;
        (timings[name] ??= []).add('${median.toStringAsFixed(1)} ms');
      }

      await time('Open a note (20 blocks)', 50, (i) async {
        await BlockDatabase.instance.getBlocksByNoteId(
          'n${(i * 997) % _notes}',
        );
      });
      await time('Search, a common word (50 results)', 20, (i) async {
        await BlockContentDatabase.instance.searchBlocks('w${i % 50}');
      });
      await time('Search, a rare word', 20, (i) async {
        await BlockContentDatabase.instance.searchBlocks('w${4900 + i}');
      });
      await time('A tag page', 20, (i) async {
        await TagDatabase.blocksForTag(db, 'topic/${i % 50}');
      });
      await time('Notes with a tag (home filter)', 10, (i) async {
        await TagDatabase.noteIdsForTags(db, ['topic']);
      });
      await time('Backlinks of a popular note', 20, (i) async {
        await LinkDatabase.backlinksFor(db, 'n${i % 100}');
      });
      await time('Tasks view (all open to-dos)', 5, (i) async {
        await TaskService.instance.load();
      });
    }

    await measure('flat');

    // Nest about 40 % of the blocks under an earlier block of their note,
    // at most 4 levels deep.
    var nested = 0;
    final keys = blocksOf.keys.toList();
    for (var start = 0; start < keys.length; start += 2000) {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final note in keys.skip(start).take(2000)) {
          final ids = blocksOf[note]!;
          final depth = <String, int>{};
          for (var i = 1; i < ids.length; i++) {
            if (random.nextInt(100) >= 40) continue;
            final parent = ids[random.nextInt(i)];
            final level = (depth[parent] ?? 0) + 1;
            if (level > 4) continue;
            depth[ids[i]] = level;
            batch.update(
              'block',
              {'parent_id': parent},
              where: 'id = ?',
              whereArgs: [ids[i]],
            );
            nested++;
          }
        }
        await batch.commit(noResult: true);
      });
    }
    await measure('nested');

    final blocks = _notes * _blocksPerNote;
    final report =
        StringBuffer()
          ..writeln('# Nesting benchmark (FR-3.28, nesting design §9)')
          ..writeln()
          ..writeln(
            '$_notes notes, $blocks content blocks, made by '
            '`test/benchmark/nesting_benchmark_test.dart` in '
            '${built.elapsed.inSeconds} s; $nested blocks '
            '(${(100 * nested / blocks).toStringAsFixed(0)} %) then nested up to '
            '4 levels. Median of each query, SQLite through '
            '`sqflite_common_ffi` on ${Platform.operatingSystem}.',
          )
          ..writeln()
          ..writeln('| Query | Flat | Nested |')
          ..writeln('|---|---|---|');
    for (final MapEntry(:key, :value) in timings.entries) {
      report.writeln('| $key | ${value[0]} | ${value[1]} |');
    }
    // ignore: avoid_print
    print(report);
    final out = Platform.environment['CEPHAL_NESTING_REPORT'];
    if (out != null) await File(out).writeAsString(report.toString());

    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    // CEPHAL_NESTING_KEEP: where to keep the database, to read query plans.
    final keep = Platform.environment['CEPHAL_NESTING_KEEP'];
    if (keep != null) await File('${dir.path}/bench.db').copy(keep);
    await dir.delete(recursive: true);
  }, skip: _wanted == null ? 'CEPHAL_NESTING_NOTES not set' : null);
}
