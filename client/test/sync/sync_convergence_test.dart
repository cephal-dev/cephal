import 'dart:io';
import 'dart:math';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

/// Convergence of the merge engine (sync design §12): three replicas make
/// random changes and sync in random pairs; once every pair has synced,
/// every replica shows the same, no block has lost its parent and no
/// folder is inside itself. `CEPHAL_FUZZ_ROUNDS` runs more seeds.
final rounds =
    int.tryParse(Platform.environment['CEPHAL_SYNC_FUZZ_ROUNDS'] ?? '') ?? 12;

const _words = [
  'alpha',
  'beta',
  'gamma',
  'delta',
  '#tag',
  '[[N a1]]',
  'é',
  '🙂',
];

class _Fuzz {
  _Fuzz(this.random, this.replicas);

  final Random random;
  final List<Replica> replicas;
  var _next = 0;

  T pick<T>(List<T> list) => list[random.nextInt(list.length)];

  Future<List<String>> ids(Replica r, String where) async => [
    for (final row in await r.db.rawQuery(
      'SELECT id FROM block WHERE $where ORDER BY id',
    ))
      row['id'] as String,
  ];

  Future<void> step(Replica r) async {
    final notes = await ids(r, "type = 'note'");
    final folders = await ids(r, "type = 'folder'");
    final texts = await ids(r, "type IN ('paragraph', 'todoItem', 'heading1')");
    final id = '${r.name}${_next++}';
    final op = random.nextInt(15);
    if (Platform.environment['CEPHAL_SYNC_FUZZ_DUMP'] != null) {
      // ignore: avoid_print
      print('op $op on ${r.name}');
    }
    switch (op) {
      case 0 || 1 || 2:
        if (texts.isEmpty) return;
        final target = pick(texts);
        final text = await r.text(target) ?? '';
        final at = random.nextInt(text.runes.length + 1);
        final runes = text.runes.toList();
        if (runes.isNotEmpty && random.nextBool()) {
          final end = min(runes.length, at + 1 + random.nextInt(4));
          runes.removeRange(min(at, runes.length - 1), end);
        } else {
          runes.insertAll(at, ' ${pick(_words)}'.runes);
        }
        await r.setText(target, String.fromCharCodes(runes));
      case 3:
        if (notes.isEmpty) return;
        await r.block(
          id,
          'paragraph',
          pick(_words),
          parentId: pick(notes),
          order: 1 + random.nextDouble() * 5,
        );
      case 4:
        final paragraphs = await ids(r, "type IN ('paragraph', 'todoItem')");
        if (paragraphs.isEmpty) return;
        final target = pick(paragraphs);
        // As the editor does, its children take its place (FR-3.28).
        final parent = await r.parentOf(target);
        await r.db.transaction((txn) async {
          await txn.update(
            'block',
            {'parent_id': parent},
            where: 'parent_id = ?',
            whereArgs: [target],
          );
          await BlockDatabase.instance.deleteBlock(target, txn: txn);
        });
      case 5:
        final paragraphs = await ids(r, "type IN ('paragraph', 'todoItem')");
        if (paragraphs.isEmpty || notes.isEmpty) return;
        await r.move(
          pick(paragraphs),
          pick(notes),
          1 + random.nextDouble() * 5,
        );
      case 6:
        await r.note(
          id,
          'N $id',
          [pick(_words)],
          parentId: folders.isEmpty || random.nextBool() ? null : pick(folders),
        );
      case 7:
        await r.block(id, 'folder', 'F $id', order: random.nextDouble());
      case 8:
        final home = [...notes, ...folders];
        if (home.isEmpty) return;
        await r.run(() => TrashService.instance.moveToTrash(pick(home)));
      case 9:
        final items = await r.run(() => TrashService.instance.list());
        if (items.isEmpty) return;
        await r.run(() => TrashService.instance.restore(pick(items).id));
      case 10:
        final home = [...notes, ...folders];
        if (home.isEmpty) return;
        final moved = pick(home);
        final into =
            folders.isEmpty || random.nextInt(3) == 0 ? null : pick(folders);
        // The app never moves a folder into itself or below itself: only
        // crossed moves on two devices make a cycle (§5.4).
        for (String? at = into; at != null; at = await r.parentOf(at)) {
          if (at == moved) return;
        }
        await r.move(moved, into, random.nextDouble() * 10);
      case 11:
        if (notes.isEmpty) return;
        final note = pick(notes);
        await r.db.delete(
          'block_property',
          where: "block_id = ? AND key = 'k'",
          whereArgs: [note],
        );
        if (random.nextBool()) {
          await r.db.insert('block_property', {
            'id': 'p$id',
            'block_id': note,
            'key': 'k',
            'value': pick(_words),
            'created_at': 1,
            'updated_at': 1,
          });
        }
      case 13:
        // Tab: nest a block under another block of its note (FR-3.28). The
        // app never nests a block under itself or below itself: only
        // crossed nesting on two devices makes a cycle (nesting design §8.3).
        final paragraphs = await ids(r, "type IN ('paragraph', 'todoItem')");
        if (paragraphs.length < 2) return;
        final moved = pick(paragraphs);
        final under = pick(paragraphs);
        Future<String?> noteOf(String id) async {
          String? at = id;
          for (var i = 0; at != null && i < 64; i++) {
            final row = await r.db.query(
              'block',
              columns: ['type', 'parent_id'],
              where: 'id = ?',
              whereArgs: [at],
            );
            if (row.isEmpty) return null;
            if (row.first['type'] == 'note') return at;
            at = row.first['parent_id'] as String?;
          }
          return null;
        }

        if (await noteOf(moved) != await noteOf(under)) return;
        for (String? at = under; at != null; at = await r.parentOf(at)) {
          if (at == moved) return;
        }
        await r.move(moved, under, random.nextDouble() * 3);
      case 14:
        // Shift+Tab to the top level of its note.
        final nested = await ids(
          r,
          "type IN ('paragraph', 'todoItem') AND parent_id IN "
          "(SELECT id FROM block WHERE type IN ('paragraph', 'todoItem'))",
        );
        if (nested.isEmpty) return;
        final moved = pick(nested);
        String? at = await r.parentOf(moved);
        for (var i = 0; at != null && i < 64; i++) {
          final row = await r.db.query(
            'block',
            columns: ['type', 'parent_id'],
            where: 'id = ?',
            whereArgs: [at],
          );
          if (row.isEmpty || row.first['type'] == 'note') break;
          at = row.first['parent_id'] as String?;
        }
        if (at == null) return;
        await r.move(moved, at, 1 + random.nextDouble() * 5);
      case 12:
        final paragraphs = await ids(r, "type IN ('paragraph', 'todoItem')");
        if (paragraphs.isEmpty) return;
        final target = pick(paragraphs);
        await r.db.rawUpdate(
          "UPDATE block SET type = CASE type WHEN 'paragraph' THEN 'todoItem' "
          "ELSE 'paragraph' END WHERE id = ?",
          [target],
        );
    }
  }
}

Future<void> _checkTree(Replica r) async {
  final orphans = await r.db.rawQuery('''
    SELECT b.id FROM block b LEFT JOIN block p ON p.id = b.parent_id
    WHERE b.parent_id IS NOT NULL AND p.id IS NULL
  ''');
  expect(orphans, isEmpty, reason: '${r.name}: orphans');
  final cycles = await r.db.rawQuery('''
    WITH RECURSIVE up(start, at, depth) AS (
      SELECT id, parent_id, 1 FROM block WHERE parent_id IS NOT NULL
      UNION ALL
      SELECT u.start, b.parent_id, u.depth + 1 FROM up u
      JOIN block b ON b.id = u.at
      WHERE b.parent_id IS NOT NULL AND u.depth < 50
    )
    SELECT start FROM up WHERE at = start LIMIT 1
  ''');
  expect(cycles, isEmpty, reason: '${r.name}: cycle');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final only = int.tryParse(
    Platform.environment['CEPHAL_SYNC_FUZZ_SEED'] ?? '',
  );
  for (
    var seed = only ?? 0;
    seed < (only == null ? rounds : only + 1);
    seed++
  ) {
    test('three replicas converge, seed $seed', () async {
      SharedPreferences.setMockInitialValues({});
      final tmp = await Directory.systemTemp.createTemp('cephal_sync_fuzz_');
      AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
      final replicas = [
        for (final name in ['a', 'b', 'c']) await Replica.open(tmp, name),
      ];
      try {
        final first = replicas.first;
        await first.block('f0', 'folder', 'Folder');
        await first.note('n0', 'Start', ['one', 'two'], parentId: 'f0');
        await first.note('n1', 'Second', ['three']);
        for (final r in replicas) {
          await r.recorder.enable();
        }
        await syncAll(replicas);

        final random = Random(seed);
        final fuzz = _Fuzz(random, replicas);
        final watch = Platform.environment['CEPHAL_SYNC_FUZZ_DUMP'];
        Future<void> trace(String what) async {
          if (watch == null) return;
          final parts = <String>[];
          for (final r in replicas) {
            final k = await r.db.query(
              'block_clock',
              where: 'block_id = ?',
              whereArgs: [watch],
            );
            final t = await r.db.query(
              'sync_tombstone',
              where: 'block_id = ?',
              whereArgs: [watch],
            );
            String short(Object? s) =>
                s == null
                    ? '-'
                    : '${(s as String).substring(9, 13)}${s.substring(19, 20)}';
            parts.add(
              k.isEmpty
                  ? '${r.name}:${t.isEmpty ? 'none' : 'dead@${short(t.first['stamp'])} seen=${t.first['seen']}'}'
                  : '${r.name}:pos=${k.first['parent_id']}/${k.first['ord']}@${short(k.first['position_stamp'])} max@${short(k.first['max_stamp'])}',
            );
          }
          // ignore: avoid_print
          print('$what  ${parts.join('  ')}');
        }

        for (var i = 0; i < 60; i++) {
          if (random.nextInt(6) == 0) {
            final x = fuzz.pick(replicas);
            final y = fuzz.pick(replicas.where((r) => r != x).toList());
            await sync(x, y);
            await trace('sync ${x.name}-${y.name}');
          } else {
            final r = fuzz.pick(replicas);
            await fuzz.step(r);
            // What a save does after an edit.
            await r.retitle();
            await r.reindex();
            await trace('step ${r.name}');
          }
        }
        await syncAll(replicas);
        if (Platform.environment['CEPHAL_SYNC_FUZZ_DUMP'] case final id?) {
          for (final r in replicas) {
            // ignore: avoid_print
            print(
              '${r.name}: ${await r.db.query('block', where: 'id = ?', whereArgs: [id])} '
              '${await r.db.query('block_clock', where: 'block_id = ?', whereArgs: [id])} '
              '${await r.db.query('sync_tombstone', where: 'block_id = ?', whereArgs: [id])}',
            );
          }
        }
        await expectConverged(replicas);
        for (final r in replicas) {
          await _checkTree(r);
        }
      } finally {
        for (final r in replicas) {
          await r.db.close();
        }
        BlockDatabase.useDatabaseForTesting(null);
        await tmp.delete(recursive: true);
      }
    });
  }
}
