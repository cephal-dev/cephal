import 'dart:math';
import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// One device of a sync test: its own database file.
class Replica {
  Replica(this.name, this.db);

  final String name;
  final Database db;

  SyncRecorder get recorder => SyncRecorder.of(db);
  SyncApplier get applier => SyncApplier.of(db);

  static Future<Replica> open(Directory dir, String name) async {
    final db = await databaseFactoryFfi.openDatabase(
      p.join(dir.path, '$name.db'),
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          // No wait for the disk after each write: a test never outlives a
          // power cut, and the Windows runner takes tens of milliseconds per
          // flush, which put the convergence test past its timeout (#180).
          await db.execute('PRAGMA synchronous = OFF');
        },
      ),
    );
    return Replica(name, db);
  }

  /// Runs [action] with this replica as the app's database, so the app's
  /// services act on it.
  Future<T> run<T>(Future<T> Function() action) {
    BlockDatabase.useDatabaseForTesting(db);
    return action();
  }

  Future<void> block(
    String id,
    String type,
    String? content, {
    String? parentId,
    double order = 1,
  }) async {
    await db.insert('block', {
      'id': id,
      'parent_id': parentId,
      'type': type,
      'order': order,
      'created_at': 1,
      'updated_at': 1,
    });
    await db.insert('block_content', {
      'id': 'c-$id-$name',
      'block_id': id,
      'content': content,
      'created_at': 1,
      'updated_at': 1,
    });
    await db.rawInsert(
      'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
      // A file's reference is not searchable: its extracted text is.
      [
        const {'image', 'document', 'file', 'audio'}.contains(type)
            ? ''
            : content ?? '',
        id,
      ],
    );
  }

  /// A note: its block, a heading with the title, then paragraphs `<id>-1`…
  Future<void> note(
    String id,
    String title,
    List<String> paragraphs, {
    String? parentId,
    double order = 1,
  }) async {
    await block(id, 'note', title, parentId: parentId, order: order);
    await block('$id-t', 'heading1', title, parentId: id, order: 0);
    for (var i = 0; i < paragraphs.length; i++) {
      await block(
        '$id-${i + 1}',
        'paragraph',
        paragraphs[i],
        parentId: id,
        order: i + 1.0,
      );
    }
  }

  /// The text of a block, as a save writes it: content and search index.
  Future<void> setText(String id, String text) async {
    await db.update(
      'block_content',
      {'content': text},
      where: 'block_id = ?',
      whereArgs: [id],
    );
    await db.delete(
      'block_content_fts',
      where: 'block_id = ?',
      whereArgs: [id],
    );
    await db.insert('block_content_fts', {'content': text, 'block_id': id});
  }

  /// Every note's title from its first block, as a save copies it.
  Future<void> retitle() => db.transaction((txn) async {
    final notes = await txn.rawQuery('''
      SELECT b.id, c.content FROM block b
      JOIN block_content c ON c.block_id = b.id WHERE b.type = 'note'
    ''');
    for (final n in notes) {
      final first = await txn.rawQuery(
        '''
        SELECT c.content FROM block b JOIN block_content c ON c.block_id = b.id
        WHERE b.parent_id = ? ORDER BY b."order", b.id LIMIT 1
        ''',
        [n['id']],
      );
      final title =
          first.isEmpty ? '' : (first.first['content'] as String?) ?? '';
      if (title == n['content']) continue;
      await txn.update(
        'block_content',
        {'content': title},
        where: 'block_id = ?',
        whereArgs: [n['id']],
      );
      await txn.delete(
        'block_content_fts',
        where: 'block_id = ?',
        whereArgs: [n['id']],
      );
      await txn.insert('block_content_fts', {
        'content': title,
        'block_id': n['id'],
      });
    }
  });

  /// Tags, references and links of every block, as saves build them.
  Future<void> reindex() => db.transaction((txn) async {
    final rows = await txn.rawQuery('''
      SELECT b.id, b.type, c.content FROM block b
      JOIN block_content c ON c.block_id = b.id WHERE b.type != 'note'
    ''');
    for (final r in rows) {
      final id = r['id'] as String;
      final text = r['type'] == 'code' ? '' : (r['content'] as String?) ?? '';
      await TagDatabase.syncTags(txn, {id: BlockParser.extractTags(text)});
      await BlockReferenceDatabase.syncRefs(txn, {
        id: BlockParser.extractBlockRefIds(text),
      });
      await LinkDatabase.resyncLinks(txn, id, text);
    }
  });

  Future<void> move(String id, String? parentId, double order) => db.update(
    'block',
    {'parent_id': parentId, 'order': order},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<String?> text(String id) async {
    final rows = await db.query(
      'block_content',
      columns: ['content'],
      where: 'block_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first['content'] as String?;
  }

  Future<bool> exists(String id) async =>
      (await db.query('block', where: 'id = ?', whereArgs: [id])).isNotEmpty;

  Future<String?> parentOf(String id) async {
    final rows = await db.query(
      'block',
      columns: ['parent_id'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first['parent_id'] as String?;
  }

  Future<int> count(String table, [String where = '1 = 1']) async =>
      (await db.rawQuery(
            'SELECT COUNT(*) AS n FROM $table WHERE $where',
          )).first['n']
          as int;

  /// What a user would see, and the indexes derived from it, as text: two
  /// replicas that converged give the same.
  Future<String> snapshot() async {
    final blocks = await db.rawQuery('''
      SELECT b.id, b.parent_id, b."order" AS ord, b.type, c.content
      FROM block b LEFT JOIN block_content c ON c.block_id = b.id
      ORDER BY b.id, c.content
    ''');
    final properties = await db.rawQuery('''
      SELECT block_id, key, value FROM block_property
      WHERE key != 'text_checked' ORDER BY block_id, key, value
    ''');
    final tags = await db.rawQuery(
      'SELECT block_id, tag FROM block_tags ORDER BY block_id, tag',
    );
    final links = await db.rawQuery(
      'SELECT DISTINCT source_block_id, target_note_id FROM links '
      'ORDER BY source_block_id, target_note_id',
    );
    final search = await db.rawQuery(
      // An empty entry finds nothing: whether there is one does not matter.
      "SELECT block_id, content FROM block_content_fts WHERE content != '' "
      'ORDER BY block_id, content',
    );
    return const JsonEncoder.withIndent(' ').convert({
      'blocks': blocks,
      'properties': properties,
      'tags': tags,
      'links': links,
      'search': search,
    });
  }
}

final _watched = Platform.environment['CEPHAL_SYNC_FUZZ_DUMP'];

void _watch(String what, SyncChanges changes) {
  final id = _watched;
  if (id == null) return;
  for (final b in changes.blocks.where((b) => b.id == id)) {
    // ignore: avoid_print
    print(
      '  $what block ${b.parentId}/${b.order} pos@${b.positionStamp} max@${b.maxStamp}',
    );
  }
  for (final t in changes.tombstones.where((t) => t.blockId == id)) {
    // ignore: avoid_print
    print('  $what tombstone @${t.stamp} seen=${t.seen}');
  }
}

/// Sessions between [a] and [b], each way, until neither has anything new
/// for the other. Returns the number of rounds.
/// With [repair], what is left without a parent is repaired once both are
/// equal, as a session does (sync design §5.3).
Future<int> sync(
  Replica a,
  Replica b, {
  int maxRounds = 10,
  bool repair = false,
}) async {
  for (var round = 1; round <= maxRounds; round++) {
    final ab = await a.applier.changesFor(await b.applier.vector());
    _watch('${a.name}->${b.name}', ab);
    if (!ab.isEmpty) await b.applier.apply(ab);
    final ba = await b.applier.changesFor(await a.applier.vector());
    _watch('${b.name}->${a.name}', ba);
    if (!ba.isEmpty) await a.applier.apply(ba);
    if (ab.isEmpty && ba.isEmpty) {
      if (!repair) return round;
      // As a session does after its batches (sync design §5.3): what is
      // left without a parent goes to the Inbox, and that is synced too.
      var repaired = 0;
      for (final r in [a, b]) {
        repaired += await r.run(
          () => r.applier.repairOrphans(recoveredTitle: 'Recovered blocks'),
        );
      }
      if (repaired == 0) return round;
    }
  }
  fail('${a.name} and ${b.name} did not settle in $maxRounds rounds');
}

/// Syncs every pair until all are equal, then checks the recorders hold
/// the live tables.
Future<void> settle(List<Replica> replicas) async {
  for (var pass = 0; pass < 4; pass++) {
    var quiet = true;
    for (var i = 0; i < replicas.length; i++) {
      for (var j = i + 1; j < replicas.length; j++) {
        if (await sync(replicas[i], replicas[j], repair: true) > 1) {
          quiet = false;
        }
      }
    }
    if (quiet) break;
  }
  for (final r in replicas) {
    await r.recorder.flush();
    expect(await r.recorder.mismatches(), isEmpty, reason: r.name);
  }
}

/// Every replica shows the same.
Future<void> expectConverged(List<Replica> replicas) async {
  final first = await replicas.first.snapshot();
  for (final r in replicas.skip(1)) {
    final other = await r.snapshot();
    if (other != first) {
      final x = first.split('\n'), y = other.split('\n');
      for (var i = 0; i < x.length && i < y.length; i++) {
        if (x[i] != y[i]) {
          // ignore: avoid_print
          print(
            '${replicas.first.name} vs ${r.name} at line $i:\n'
            '${x.sublist(max(0, i - 6), min(x.length, i + 3)).join('\n')}\n---\n'
            '${y.sublist(max(0, i - 6), min(y.length, i + 3)).join('\n')}',
          );
          break;
        }
      }
    }
    expect(
      await r.snapshot(),
      first,
      reason: '${r.name} vs ${replicas.first.name}',
    );
  }
}
