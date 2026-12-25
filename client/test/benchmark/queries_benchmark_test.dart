@Tags(['benchmark'])
@Timeout(Duration(minutes: 30))
library;

import 'dart:io';

import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The heavy readings on a large workspace (FR-15.2, FR-15.3).
///
/// CEPHAL_QUERIES_DIR holds `pkm_database.db`, a copy of a database with many
/// notes, links, tags and to-dos: it is upgraded in place. Each reading is
/// run five times, the best is kept: `flutter test test/benchmark --tags
/// benchmark`.
void main() {
  final dir = Platform.environment['CEPHAL_QUERIES_DIR'];
  test('search, tasks, graphs', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(dir!);
    final db = await BlockDatabase.instance.database;

    Future<void> time(String name, Future<int> Function() read) async {
      var best = const Duration(days: 1);
      var count = 0;
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        count = await read();
        if (watch.elapsed < best) best = watch.elapsed;
      }
      // ignore: avoid_print
      print('| $name | $count | ${best.inMicroseconds / 1000} ms |');
    }

    final search = BlockContentDatabase.instance.searchBlocks;
    for (final words in ['football', 'United States', 'the', 'xylophone']) {
      await time('search "$words"', () async => (await search(words)).length);
    }
    final half = {
      for (final r in await db.rawQuery(
        "SELECT id FROM block WHERE type = 'note' LIMIT 25000",
      ))
        r['id'] as String,
    };
    await time(
      'search "river" in 25 000 notes',
      () async => (await search('river', noteIds: half)).length,
    );
    Future<int> tasks() async => (await TaskService.instance.load()).fold<int>(
      0,
      (n, g) => n + g.tasks.length,
    );
    await time('tasks', tasks);
    final linked =
        (await db.rawQuery(
              'SELECT target_note_id AS id, COUNT(*) AS n FROM links '
              'GROUP BY 1 ORDER BY 2 DESC',
            ))
            .map((r) => r['id'] as String)
            .toList();
    for (final (name, id) in [
      ('graph of the most linked note', linked.first),
      ('graph of an ordinary note', linked[linked.length ~/ 2]),
    ]) {
      await time(
        name,
        () async => (await GraphService.local(db, id)).nodes.length,
      );
    }
    await time(
      'global graph',
      () async => (await GraphService.global(db)).nodes.length,
    );
    await BlockDatabase.instance.close();
  }, skip: dir == null ? 'set CEPHAL_QUERIES_DIR' : false);
}
