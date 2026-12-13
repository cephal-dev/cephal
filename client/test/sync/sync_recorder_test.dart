import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/services/sample_content.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/fugue_text.dart';
import 'package:Cephal/sync/stamp.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late Directory tmp;
late SyncRecorder recorder;

Future<void> _block(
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
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content ?? '', id],
  );
}

Future<void> _note(String id, String title, List<String> paragraphs) async {
  await _block(id, 'note', title);
  await _block('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < paragraphs.length; i++) {
    await _block(
      '$id-${i + 1}',
      'paragraph',
      paragraphs[i],
      parentId: id,
      order: i + 1.0,
    );
  }
}

Future<void> _setText(String id, String text) => db.update(
  'block_content',
  {'content': text},
  where: 'block_id = ?',
  whereArgs: [id],
);

Future<Map<String, Object?>?> _clock(String id) async {
  final rows = await db.query(
    'block_clock',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  return rows.isEmpty ? null : rows.first;
}

Future<String?> _crdtText(String id) async {
  final rows = await db.query(
    'block_text',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  if (rows.isEmpty) return null;
  return FugueText.decode(rows.first['state'] as Uint8List, 'x').text;
}

Future<int> _count(String table) async =>
    (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).first['n'] as int;

/// Every change recorded: what the recorder holds is the live tables.
Future<void> _recorded() async {
  await recorder.flush();
  expect(await recorder.mismatches(), isEmpty);
  expect(await recorder.dirty, isFalse);
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cephal_sync_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    recorder = SyncRecorder.of(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await tmp.delete(recursive: true);
  });

  group('Stamp and Hlc', () {
    const r = '11111111-1111-4111-8111-111111111111';

    test('format, parse and order', () {
      final s = Stamp.format(1764000000000, 3, r);
      expect(s, '1764000000000-0003-$r');
      expect(Stamp.parse(s), (1764000000000, 3, r));
      expect(Stamp.zero(r).compareTo(s) < 0, isTrue);
      expect(
        Stamp.format(9, 0, r).compareTo(Stamp.format(10, 0, r)) < 0,
        isTrue,
      );
      expect(() => Stamp.parse('nonsense'), throwsFormatException);
    });

    test('never goes backwards, even when the wall clock does', () {
      var wall = 1000;
      final hlc = Hlc(r, now: () => wall);
      final first = hlc.tick();
      wall = 500;
      final second = hlc.tick();
      final third = hlc.tick(400);
      expect(first.compareTo(second) < 0, isTrue);
      expect(second.compareTo(third) < 0, isTrue);
      wall = 2000;
      expect(Stamp.parse(hlc.tick()).$1, 2000);
    });

    test('moves past a stamp received from a peer', () {
      final hlc = Hlc(r, now: () => 1000);
      const peer = '22222222-2222-4222-8222-222222222222';
      hlc.observe(Stamp.format(5000, 7, peer));
      final next = hlc.tick();
      expect(Stamp.parse(next), (5000, 8, r));
    });

    test('a full counter moves to the next millisecond', () {
      final hlc = Hlc(r, last: Stamp.format(10, 0xffff, r), now: () => 10);
      expect(Stamp.parse(hlc.tick()), (11, 0, r));
    });
  });

  test('nothing is noted while sync is off', () async {
    await _note('n', 'Title', ['one']);
    await _setText('n-1', 'two');
    expect(await _count('sync_dirty'), 0);
    expect(await recorder.enabled, isFalse);
    expect(await recorder.flush(), 0);
  });

  test('turning sync on records the workspace with the oldest stamp', () async {
    await _note('n', 'Title', ['one', 'two 😀']);
    await _block('f', 'folder', 'Folder');
    await _block('img', 'image', 'attachments/x/a.png', parentId: 'n');
    await BlockPropertyDatabase.setValue(db, 'n', 'status', 'draft');
    await BlockPropertyDatabase.setValue(db, 'img', 'extracted_text', 'OCR');
    await BlockPropertyDatabase.setValue(db, 'img', 'text_checked', '1');
    await recorder.enable();
    final replica = (await recorder.replicaId())!;
    final zero = Stamp.zero(replica);

    expect(await _count('block_clock'), 6);
    final p = await _clock('n-2');
    expect(p!['max_stamp'], zero);
    expect(await _crdtText('n-2'), 'two 😀');
    expect((await _clock('f'))!['value'], 'Folder');
    expect((await _clock('img'))!['value'], 'attachments/x/a.png');
    expect(await _crdtText('img'), isNull);
    expect(await _crdtText('n'), isNull, reason: 'a note title is derived');
    // The text of a file is synced (#191); a device's "no text here" is not.
    final props = await db.query('property_clock', orderBy: 'key');
    expect(props.map((r) => r['key']), ['extracted_text', 'status']);
    expect(props.map((r) => r['stamp']).toSet(), {zero});
    await _recorded();

    // Turning it on again changes nothing.
    await recorder.enable();
    expect(await recorder.replicaId(), replica);
  });

  test('saving blocks that did not change gets no stamp', () async {
    await _note('n', 'Title', ['one', 'two']);
    await recorder.enable();
    final before = await db.query('block_clock', orderBy: 'block_id');
    // What the editor's save does: every block written again.
    for (final id in ['n-t', 'n-1', 'n-2']) {
      final row =
          (await db.query(
            'block_content',
            where: 'block_id = ?',
            whereArgs: [id],
          )).single;
      await db.update(
        'block_content',
        {'content': row['content'], 'updated_at': 99},
        where: 'block_id = ?',
        whereArgs: [id],
      );
      await db.update(
        'block',
        {'updated_at': 99},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    // Delete and insert again, as an upsert may.
    await db.delete('block_content', where: 'block_id = ?', whereArgs: ['n-1']);
    await db.insert('block_content', {
      'id': 'c2',
      'block_id': 'n-1',
      'content': 'one',
      'created_at': 1,
      'updated_at': 1,
    });
    expect(await recorder.flush(), 0);
    expect(await db.query('block_clock', orderBy: 'block_id'), before);
  });

  test('only the registers that changed get a stamp', () async {
    await _note('n', 'Title', ['one', 'two']);
    await _note('m', 'Other', []);
    await recorder.enable();
    final zero = (await _clock('n-1'))!['max_stamp'];

    await _setText('n-1', 'one more');
    await recorder.flush();
    var c = (await _clock('n-1'))!;
    expect(c['content_stamp'], isNot(zero));
    expect(c['position_stamp'], zero);
    expect(c['type_stamp'], zero);
    expect(await _crdtText('n-1'), 'one more');
    final edited = c['content_stamp'] as String;

    await db.update(
      'block',
      {'type': 'quote'},
      where: 'id = ?',
      whereArgs: ['n-1'],
    );
    await recorder.flush();
    c = (await _clock('n-1'))!;
    expect((c['type_stamp'] as String).compareTo(edited) > 0, isTrue);
    expect(c['content_stamp'], edited);
    expect(c['position_stamp'], zero);

    await db.update(
      'block',
      {'parent_id': 'm', 'order': 5.0},
      where: 'id = ?',
      whereArgs: ['n-2'],
    );
    await recorder.flush();
    c = (await _clock('n-2'))!;
    expect(c['position_stamp'], isNot(zero));
    expect(c['parent_id'], 'm');
    expect(c['content_stamp'], zero);
    await _recorded();
  });

  test('an edit keeps the CRDT history: only the change is new', () async {
    await _note('n', 'Title', ['The quick brown fox']);
    await recorder.enable();
    await _setText('n-1', 'The quick red fox');
    await recorder.flush();
    final replica = (await recorder.replicaId())!;
    final state =
        (await db.query(
              'block_text',
              where: "block_id = 'n-1'",
            )).single['state']
            as Uint8List;
    // A peer that had the old text merges this state: it gets the edit.
    final peer = FugueText.fromText('The quick brown fox', 'peer-$replica');
    peer.merge(state);
    expect(peer.text, 'The quick red fox');
  });

  test('stamps follow the order of the writes', () async {
    await recorder.enable();
    await _note('a', 'A', []);
    await _note('b', 'B', []);
    await recorder.flush();
    final a = (await _clock('a'))!['max_stamp'] as String;
    final b = (await _clock('b'))!['max_stamp'] as String;
    expect(a.compareTo(b) < 0, isTrue);
    final own = await db.query('sync_vv');
    expect(
      own.single['stamp'],
      (await db.query('sync_meta', where: "key = 'hlc'")).single['value'],
    );
  });

  test(
    'a delete is a tombstone; a restore from the trash wins over it',
    () async {
      await _note('n', 'Title', ['one']);
      await BlockPropertyDatabase.setValue(db, 'n', 'status', 'draft');
      await recorder.enable();
      final item = await TrashService.instance.moveToTrash('n');
      await recorder.flush();
      // What was known of them stays, dead, with the properties (§4.5).
      expect((await _clock('n'))!['dead'], 1);
      expect((await _clock('n-1'))!['dead'], 1);
      expect(await _count('property_clock'), 1);
      final tombstones = await db.query('sync_tombstone', orderBy: 'block_id');
      expect(tombstones.map((t) => t['block_id']), ['n', 'n-1', 'n-t']);
      final seen = jsonDecode(tombstones.first['seen'] as String) as Map;
      expect(seen.keys, contains(await recorder.replicaId()));
      await _recorded();

      await TrashService.instance.restore(item.id);
      await recorder.flush();
      expect(await _count('sync_tombstone'), 0);
      final restored = (await _clock('n'))!['max_stamp'] as String;
      expect(
        restored.compareTo(tombstones.first['stamp'] as String) > 0,
        isTrue,
      );
      await _recorded();
    },
  );

  test('a block created and deleted before a flush leaves nothing', () async {
    await recorder.enable();
    await _block('tmp', 'paragraph', 'x');
    await db.delete('block', where: 'id = ?', whereArgs: ['tmp']);
    await recorder.flush();
    expect(await _count('sync_tombstone'), 0);
    expect(await _clock('tmp'), isNull);
  });

  test('properties: set, changed, removed; "no text" is not synced', () async {
    await _note('n', 'Title', []);
    await recorder.enable();
    await PinService.instance.pin('n');
    await BlockPropertyDatabase.setValue(db, 'n', 'status', 'draft');
    await BlockPropertyDatabase.setValue(db, 'n', 'text_checked', '1');
    await recorder.flush();
    Future<Map<String, Object?>> prop(String key) async =>
        (await db.query(
          'property_clock',
          where: 'block_id = ? AND key = ?',
          whereArgs: ['n', key],
        )).single;
    final first = (await prop('status'))['stamp'] as String;
    expect(
      await db.query('property_clock', where: "key = 'text_checked'"),
      isEmpty,
    );

    await BlockPropertyDatabase.setValue(db, 'n', 'status', 'done');
    await recorder.flush();
    final second = await prop('status');
    expect(second['value'], 'done');
    expect((second['stamp'] as String).compareTo(first) > 0, isTrue);

    await BlockPropertyDatabase.deleteValue(db, 'n', 'status');
    await PinService.instance.unpin('n');
    await recorder.flush();
    expect((await prop('status'))['value'], isNull);
    expect((await prop('pinned'))['value'], isNull);
    await _recorded();
  });

  test(
    'every service is caught: recorded state equals the live tables',
    () async {
      await SampleContent.seed(db);
      await _note('a', 'Alpha', ['Alpha #work', '- [ ] task', 'third']);
      await _note('b', 'Beta', ['Beta [[Alpha]]']);
      await recorder.enable();
      await _recorded();

      final moved = await RefactoringService.instance.moveBlocks(['a-3'], 'b');
      await _recorded();
      await moved.undo();
      await _recorded();
      await RefactoringService.instance.mergeNotes('b', 'a');
      await _recorded();
      await TagDatabase.instance.renameTag('work', 'job');
      await _recorded();
      await TaskService.instance.setDone('a-2', true);
      await _recorded();
      await MarkdownImporter(indexMedia: false).importText(
        '# Imported\n\nSome **text**\n\n- item',
        fallbackTitle: 'Imported',
      );
      await _recorded();
      await TrashService.instance.moveToTrash('a');
      await _recorded();
      expect(await _count('sync_tombstone'), greaterThan(0));
    },
  );

  test(
    'a block written while sync is being turned on keeps its edit',
    () async {
      await _note('n', 'Title', ['before']);
      // A write noted before the workspace is read: the flush records it with
      // a real stamp, not the oldest one.
      await _setText('n-1', 'after');
      await db.insert('sync_dirty', {'block_id': 'n-1', 'at': 5});
      await recorder.enable();
      final c = (await _clock('n-1'))!;
      final replica = (await recorder.replicaId())!;
      expect(c['max_stamp'], isNot(Stamp.zero(replica)));
      expect(await _crdtText('n-1'), 'after');
      await _recorded();
    },
  );

  test('after a restore, a new replica id and no version vector', () async {
    await _note('n', 'Title', ['one']);
    await recorder.enable();
    final old = await recorder.replicaId();
    await _setText('n-1', 'two');
    await recorder.flush();
    final hlcBefore =
        (await db.query('sync_meta', where: "key = 'hlc'")).single['value']
            as String;
    await recorder.afterRestore();
    final now = await recorder.replicaId();
    expect(now, isNot(old));
    expect(await _count('sync_vv'), 0);
    await _setText('n-1', 'three');
    await recorder.flush();
    final stamp = (await _clock('n-1'))!['content_stamp'] as String;
    expect(Stamp.replicaOf(stamp), now);
    expect(stamp.compareTo(hlcBefore) > 0, isTrue);
  });
}
