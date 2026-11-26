@Tags(['benchmark'])
@Timeout(Duration(minutes: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cost of the merge engine (sync design §10) on the 50 000 notes of
/// CEPHAL_BENCH_DIR: the first sync of the whole workspace to an empty
/// device, then a session after one edit. Run with `flutter test
/// test/benchmark/sync_applier_benchmark_test.dart --tags benchmark`.
final benchDir = Platform.environment['CEPHAL_BENCH_DIR'];

Future<Database> _open(String path) => databaseFactoryFfi.openDatabase(
  path,
  options: OpenDatabaseOptions(
    version: BlockDatabase.schemaVersion,
    onCreate: BlockDatabase.onCreate,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
  ),
);

void main() {
  test(
    'merge engine on 50 000 notes',
    () async {
      void line(String s) {
        // ignore: avoid_print
        print(s);
      }

      SharedPreferences.setMockInitialValues({});
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp('cephal_apply_bench');
      AttachmentStore.instance = AttachmentStore(dir.path);
      final db = await _open(p.join(dir.path, 'a.db'));
      final other = await _open(p.join(dir.path, 'b.db'));
      BlockDatabase.useDatabaseForTesting(db);

      final notes = [
        for (final l
            in File(p.join(benchDir!, 'notes.jsonl')).readAsLinesSync())
          jsonDecode(l) as Map<String, dynamic>,
      ];
      final now = DateTime.now().millisecondsSinceEpoch;

      Future<Duration> load(int from, int to, String prefix) async {
        final sw = Stopwatch()..start();
        await db.transaction((txn) async {
          final batch = txn.batch();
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
          }

          for (var i = from; i < to; i++) {
            final note = notes[i];
            final noteId = '$prefix$i';
            final title = note['title'] as String;
            add(noteId, null, 'note', i.toDouble(), title);
            final texts = [title, ...(note['blocks'] as List).cast<String>()];
            for (var b = 0; b < texts.length; b++) {
              add(
                '$noteId-$b',
                noteId,
                b == 0 ? 'heading1' : 'paragraph',
                b.toDouble(),
                texts[b],
              );
            }
          }
          await batch.commit(noResult: true);
        });
        return sw.elapsed;
      }

      final thousands =
          int.tryParse(Platform.environment['CEPHAL_BENCH_NOTES'] ?? '') ?? 50;
      for (var f = 0; f < thousands; f++) {
        await load(f * 1000, (f + 1) * 1000, 'n');
      }
      await SyncRecorder.of(db).enable();
      await SyncRecorder.of(other).enable();
      final a = SyncApplier.of(db);
      final b = SyncApplier.of(other);

      SyncApplier.onPhase =
          (phase, took) => line('  - $phase: ${took.inMilliseconds} ms');
      var sw = Stopwatch()..start();
      final all = await a.changesFor(await b.vector());
      line(
        '- collecting the whole workspace (${all.blocks.length} blocks): '
        '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
      sw = Stopwatch()..start();
      await b.apply(all);
      line(
        '- applying it on an empty device: '
        '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
      final back = await b.changesFor(await a.vector());
      expect(back.isEmpty, isTrue);

      await db.update(
        'block_content',
        {'content': 'edited'},
        where: 'block_id = ?',
        whereArgs: ['n0-1'],
      );
      sw = Stopwatch()..start();
      final one = await a.changesFor(await b.vector());
      final collected = sw.elapsedMilliseconds;
      await b.apply(one);
      line(
        '- a session after one edit: collected in $collected ms '
        '(${one.blocks.length} block), applied in '
        '${sw.elapsedMilliseconds - collected} ms',
      );
      expect(one.blocks.length, 1);
      await db.close();
      await other.close();
      BlockDatabase.useDatabaseForTesting(null);
      await dir.delete(recursive: true);
    },
    skip:
        benchDir == null || !File(p.join(benchDir!, 'notes.jsonl')).existsSync()
            ? 'CEPHAL_BENCH_DIR with notes.jsonl not set'
            : false,
  );
}
