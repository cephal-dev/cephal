@Tags(['benchmark'])
@Timeout(Duration(minutes: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cost of recording changes for sync (sync design §6, §8.2) on the 50 000
/// notes of CEPHAL_BENCH_DIR (see `fifty_thousand_notes_test.dart`). Run
/// with `flutter test test/benchmark/sync_recorder_benchmark_test.dart
/// --tags benchmark`.
final benchDir = Platform.environment['CEPHAL_BENCH_DIR'];

void main() {
  test(
    'sync recorder on 50 000 notes',
    () async {
      final report = StringBuffer();
      void line(String s) {
        report.writeln(s);
        // ignore: avoid_print
        print(s);
      }

      SharedPreferences.setMockInitialValues({});
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('cephal_sync_bench');
      await databaseFactoryFfi.setDatabasesPath(dir.path);
      BlockDatabase.useDatabaseForTesting(null);
      AttachmentStore.instance = AttachmentStore(dir.path);
      final db = await BlockDatabase.instance.database;
      final recorder = SyncRecorder.of(db);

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

      final off = await load(0, 1000, 'off');
      for (var f = 1; f < 50; f++) {
        await load(f * 1000, (f + 1) * 1000, 'n');
      }
      final blocks =
          (await db.rawQuery('SELECT COUNT(*) AS n FROM block')).first['n']
              as int;

      var sw = Stopwatch()..start();
      await recorder.enable();
      line(
        '- turning sync on for $blocks blocks: '
        '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
      final size = File(p.join(dir.path, BlockDatabase.fileName)).lengthSync();
      line('- database file after: ${(size / 1e6).toStringAsFixed(0)} MB');

      final on = await load(0, 1000, 'on');
      sw = Stopwatch()..start();
      final stamped = await recorder.flush();
      line(
        '- 1 000 notes inserted with sync off: ${off.inMilliseconds} ms, '
        'on: ${on.inMilliseconds} ms (the triggers), then recorded in '
        '${sw.elapsedMilliseconds} ms ($stamped blocks)',
      );

      // A save: every block of a note written again, one changed.
      final ids = [
        for (final r in await db.query(
          'block',
          where: 'parent_id = ?',
          whereArgs: ['n2000'],
        ))
          r['id'] as String,
      ];
      await db.transaction((txn) async {
        for (var b = 0; b < ids.length; b++) {
          await txn.update(
            'block_content',
            {'content': b == 0 ? 'changed' : 'same $b', 'updated_at': now},
            where: 'block_id = ?',
            whereArgs: [ids[b]],
          );
        }
      });
      await recorder.flush();
      await db.transaction((txn) async {
        for (var b = 0; b < ids.length; b++) {
          await txn.update(
            'block_content',
            {'content': b == 0 ? 'changed again' : 'same $b'},
            where: 'block_id = ?',
            whereArgs: [ids[b]],
          );
        }
      });
      sw = Stopwatch()..start();
      final saved = await recorder.flush();
      line(
        '- a save of a note, one block changed: recorded in '
        '${sw.elapsedMicroseconds / 1000} ms ($saved stamped)',
      );
      expect(saved, 1);
      await db.close();
      BlockDatabase.useDatabaseForTesting(null);
      await dir.delete(recursive: true);
    },
    skip:
        benchDir == null || !File(p.join(benchDir!, 'notes.jsonl')).existsSync()
            ? 'CEPHAL_BENCH_DIR with notes.jsonl not set'
            : false,
  );
}
