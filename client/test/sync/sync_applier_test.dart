import 'dart:io';

import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/sample_content.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_harness.dart';

late Directory tmp;
late Replica a;
late Replica b;

/// Both replicas turn sync on, then sync once: they start equal.
Future<void> _start() async {
  await a.recorder.enable();
  await b.recorder.enable();
  await sync(a, b);
  await expectConverged([a, b]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('cephal_sync_apply_');
    AttachmentStore.instance = AttachmentStore(p.join(tmp.path, 'app'));
    a = await Replica.open(tmp, 'a');
    b = await Replica.open(tmp, 'b');
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
    BlockDatabase.useDatabaseForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('a workspace reaches an empty device whole', () async {
    await a.block('f', 'folder', 'Projects');
    await a.note('n1', 'Plan', ['Read #book', 'See [[Ideas]]'], parentId: 'f');
    await a.note('n2', 'Ideas', ['One idea']);
    await a.block(
      'img',
      'image',
      'attachments/x/pic.png',
      parentId: 'n2',
      order: 5,
    );
    await a.db.insert('block_property', {
      'id': 'p1',
      'block_id': 'n2',
      'key': 'status',
      'value': 'draft',
      'created_at': 1,
      'updated_at': 1,
    });
    await a.reindex();
    await _start();

    expect(await b.text('n1'), 'Plan');
    expect(await b.text('img'), 'attachments/x/pic.png');
    expect(await b.count('block_tags', "tag = 'book'"), 1);
    expect(await b.count('links', "target_note_id = 'n2'"), 1);
    expect(await b.count('block_property', "key = 'status'"), 1);
  });

  test('concurrent edits of one paragraph keep both', () async {
    await a.note('n', 'Note', ['The cat sat']);
    await _start();

    await a.setText('n-1', 'The black cat sat');
    await b.setText('n-1', 'The cat sat down');
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await a.text('n-1'), 'The black cat sat down');
  });

  test('a save that changes nothing sends nothing', () async {
    await a.note('n', 'Note', ['Same']);
    await _start();
    await a.setText('n-1', 'Same');
    final changes = await a.applier.changesFor(await b.applier.vector());
    expect(changes.isEmpty, isTrue);
  });

  test('concurrent moves: the later one wins, on both', () async {
    await a.block('f', 'folder', 'F');
    await a.block('g', 'folder', 'G', order: 2);
    await a.note('n', 'Note', ['x']);
    await _start();

    await a.move('n', 'f', 1);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.move('n', 'g', 1);
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await a.parentOf('n'), 'g');
  });

  test('a type change and a text edit both apply', () async {
    await a.note('n', 'Note', ['buy milk']);
    await _start();
    await a.db.update(
      'block',
      {'type': 'todoItem'},
      where: 'id = ?',
      whereArgs: ['n-1'],
    );
    await b.setText('n-1', 'buy milk and eggs');
    await sync(a, b);
    await expectConverged([a, b]);
    final row = await b.db.query('block', where: "id = 'n-1'");
    expect(row.first['type'], 'todoItem');
    expect(await b.text('n-1'), 'buy milk and eggs');
  });

  test('a delete nobody objects to reaches the other device', () async {
    await a.note('n', 'Note', ['x', 'y']);
    await a.note('m', 'Other', ['z'], order: 2);
    await _start();

    await a.run(() => TrashService.instance.moveToTrash('n'));
    await b.setText('m-1', 'z edited');
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await b.exists('n'), isFalse);
    expect(await b.exists('n-1'), isFalse);
    // In the trash of b as well, so it can be brought back there.
    expect(await b.count('trash_item', "block_id = 'n'"), 1);
    expect(await b.count('sync_tombstone'), 4);
  });

  test(
    'a note deleted while edited elsewhere comes back whole (FR-12.6)',
    () async {
      await a.note('n', 'Note', ['first', 'second']);
      await _start();

      await a.run(() => TrashService.instance.moveToTrash('n'));
      await b.setText('n-2', 'second, edited');
      await sync(a, b);
      await expectConverged([a, b]);
      for (final id in ['n', 'n-t', 'n-1', 'n-2']) {
        expect(await a.exists(id), isTrue, reason: id);
      }
      expect(await a.text('n-2'), 'second, edited');
      expect(await a.text('n'), 'Note');
      // Out of a's trash: it is back.
      expect(await a.count('trash_item'), 0);
      expect(await a.count('sync_tombstone'), 0);
    },
  );

  test('a paragraph deleted while edited elsewhere comes back', () async {
    await a.note('n', 'Note', ['keep', 'gone']);
    await _start();
    await a.run(() async {
      final db = await BlockDatabase.instance.database;
      await db.transaction(
        (txn) => BlockDatabase.instance.deleteBlock('n-2', txn: txn),
      );
    });
    await b.setText('n-2', 'gone? no');
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await a.text('n-2'), 'gone? no');
  });

  test('a paragraph deleted alone stays deleted, its note stays', () async {
    await a.note('n', 'Note', ['keep', 'gone']);
    await _start();
    await a.db.transaction(
      (txn) => BlockDatabase.instance.deleteBlock('n-2', txn: txn),
    );
    await b.setText('n-1', 'keep, edited');
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await b.exists('n-2'), isFalse);
    expect(await b.text('n-1'), 'keep, edited');
  });

  test(
    'a folder deleted while one of its notes was edited keeps that note only',
    () async {
      await a.block('f', 'folder', 'Folder');
      await a.note('n1', 'Edited', ['x'], parentId: 'f');
      await a.note('n2', 'Untouched', ['y'], parentId: 'f', order: 2);
      await _start();

      await a.run(() => TrashService.instance.moveToTrash('f'));
      await b.setText('n1-1', 'x edited');
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.exists('f'), isTrue);
      expect(await a.parentOf('n1'), 'f');
      expect(await a.exists('n2'), isFalse);
      expect(await b.exists('n2'), isFalse);
    },
  );

  test(
    'a note moved into a folder deleted elsewhere keeps the folder',
    () async {
      await a.block('f', 'folder', 'Folder');
      await a.note('n', 'Note', ['x']);
      await _start();

      await a.run(() => TrashService.instance.moveToTrash('f'));
      await b.move('n', 'f', 1);
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.exists('f'), isTrue);
      expect(await a.parentOf('n'), 'f');
    },
  );

  test('a restore from the trash comes back on the other device', () async {
    await a.note('n', 'Note', ['x']);
    await _start();
    final item = await a.run(() => TrashService.instance.moveToTrash('n'));
    await sync(a, b);
    expect(await b.exists('n'), isFalse);
    await a.run(() => TrashService.instance.restore(item.id));
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await b.exists('n-1'), isTrue);
  });

  test('crossed moves do not leave a cycle (§5.4)', () async {
    await a.block('f', 'folder', 'F');
    await a.block('g', 'folder', 'G', order: 2);
    await _start();
    await a.move('f', 'g', 1);
    await b.move('g', 'f', 1);
    await sync(a, b);
    await expectConverged([a, b]);
    final pf = await a.parentOf('f');
    final pg = await a.parentOf('g');
    expect(pf == 'g' && pg == 'f', isFalse);
    expect(pf == null || pg == null, isTrue);
  });

  group('tables (FR-3.24, table design §8)', () {
    /// A table `tb` in a note `n`: columns `c0`.., rows `r0`.., cells by
    /// `TableTree.cellId`.
    Future<void> table(Replica r, List<List<String>> rows) async {
      await r.note('n', 'Note', []);
      await r.block('tb', 'table', '', parentId: 'n', order: 1);
      final width = rows.first.length;
      for (var c = 0; c < width; c++) {
        await r.block('c$c', 'tableColumn', '', parentId: 'tb', order: c + 1);
      }
      for (var i = 0; i < rows.length; i++) {
        await r.block(
          'r$i',
          'tableRow',
          '',
          parentId: 'tb',
          order: width + i + 1.0,
        );
        for (var c = 0; c < width; c++) {
          await r.block(
            TableTree.cellId('r$i', 'c$c'),
            'tableCell',
            rows[i][c],
            parentId: 'r$i',
            order: c.toDouble(),
          );
        }
      }
    }

    String cell(int row, int column) => TableTree.cellId('r$row', 'c$column');

    Future<void> delete(Replica r, List<String> ids) => r.run(() async {
      final db = await BlockDatabase.instance.database;
      await db.transaction((txn) async {
        for (final id in ids) {
          await BlockDatabase.instance.deleteBlock(id, txn: txn);
        }
      });
    });

    test('a moved row keeps the edit made in it elsewhere', () async {
      await table(a, [
        ['A', 'B'],
        ['1', '2'],
        ['3', '4'],
      ]);
      await _start();
      await a.move('r2', 'tb', 3.5);
      await b.setText(cell(2, 1), '4 coffee');
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.text(cell(2, 1)), '4 coffee');
      expect(await a.parentOf(cell(2, 1)), 'r2');
    });

    for (final deleter in ['a', 'b']) {
      test('a column deleted on $deleter while a cell of it is edited '
          'comes back whole', () async {
        await table(a, [
          ['A', 'B'],
          ['1', '2'],
        ]);
        await _start();
        final (del, edit) = deleter == 'a' ? (a, b) : (b, a);
        await delete(del, ['c1', cell(0, 1), cell(1, 1)]);
        await edit.setText(cell(1, 1), '2 green');
        await sync(a, b, repair: true);
        await expectConverged([a, b]);
        for (final r in [a, b]) {
          expect(await r.exists('c1'), isTrue);
          expect(await r.text(cell(0, 1)), 'B');
          expect(await r.text(cell(1, 1)), '2 green');
        }
      });

      test('a row deleted on $deleter while a cell of it is edited '
          'comes back whole', () async {
        await table(a, [
          ['A', 'B'],
          ['1', '2'],
          ['3', '4'],
        ]);
        await _start();
        final (del, edit) = deleter == 'a' ? (a, b) : (b, a);
        await delete(del, ['r2', cell(2, 0), cell(2, 1)]);
        await edit.setText(cell(2, 0), '3 coffee');
        await sync(a, b, repair: true);
        await expectConverged([a, b]);
        for (final r in [a, b]) {
          expect(await r.parentOf(cell(2, 0)), 'r2');
          expect(await r.parentOf('r2'), 'tb');
          expect(await r.text(cell(2, 0)), '3 coffee');
          expect(await r.text(cell(2, 1)), '4');
        }
      });

      test('a row added while a column is deleted on $deleter keeps the '
          'column', () async {
        await table(a, [
          ['A', 'B'],
          ['1', '2'],
        ]);
        await _start();
        final (del, add) = deleter == 'a' ? (a, b) : (b, a);
        await delete(del, ['c1', cell(0, 1), cell(1, 1)]);
        await add.block('r2', 'tableRow', '', parentId: 'tb', order: 9);
        await add.block(cell(2, 0), 'tableCell', 'x', parentId: 'r2');
        await add.block(cell(2, 1), 'tableCell', 'y', parentId: 'r2', order: 2);
        await sync(a, b, repair: true);
        await expectConverged([a, b]);
        // The new row's cell in that column is an edit the delete did not
        // see: the column stays, nothing typed is lost.
        for (final r in [a, b]) {
          expect(await r.exists('c1'), isTrue);
          expect(await r.text(cell(0, 1)), 'B');
          expect(await r.text(cell(2, 1)), 'y');
        }
      });
    }

    test('a block nested in a table moves out after it', () async {
      await table(a, [
        ['A'],
        ['1'],
      ]);
      await _start();
      await b.block('p', 'paragraph', 'lost?', parentId: 'r1', order: 5);
      await sync(a, b, repair: true);
      await expectConverged([a, b]);
      expect(await a.parentOf('p'), 'n');
      expect(await a.text('p'), 'lost?');
    });
  });

  group('nested blocks (FR-3.28, nesting design §8)', () {
    test('a nested block reaches the other device under its parent', () async {
      await a.note('n', 'Plan', ['steps', 'detail']);
      await _start();
      await a.move('n-2', 'n-1', 0);
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await b.parentOf('n-2'), 'n-1');
      // A child follows its parent to another note, with no repair.
      await a.note('o', 'Other', ['x'], order: 2);
      await sync(a, b);
      await b.move('n-1', 'o', 5);
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.parentOf('n-1'), 'o');
      expect(await a.parentOf('n-2'), 'n-1');
    });

    test('crossed nesting leaves no cycle, and loses no block', () async {
      await a.note('n', 'Plan', ['x', 'y']);
      await _start();
      await a.move('n-1', 'n-2', 0);
      await b.move('n-2', 'n-1', 0);
      await sync(a, b);
      await expectConverged([a, b]);
      final px = await a.parentOf('n-1');
      final py = await a.parentOf('n-2');
      expect(px == 'n-2' && py == 'n-1', isFalse);
      // The block taken out goes into a recovered note after the session.
      await a.run(
        () => a.applier.repairOrphans(recoveredTitle: 'Recovered blocks'),
      );
      await b.run(
        () => b.applier.repairOrphans(recoveredTitle: 'Recovered blocks'),
      );
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.exists('n-1'), isTrue);
      expect(await a.exists('n-2'), isTrue);
      final rows = await a.db.rawQuery(
        "SELECT COUNT(*) AS c FROM block WHERE parent_id = ?",
        [SyncApplier.cycleParent],
      );
      expect(rows.first['c'], 0);
    });

    test(
      'children under a title or a file move out, the same on both',
      () async {
        await a.note('n', 'Plan', ['x']);
        await a.block(
          'pdf',
          'document',
          'attachments/i/a.pdf',
          parentId: 'n',
          order: 2,
        );
        await _start();
        // Something a device never makes: blocks nested under the title and
        // under a PDF.
        await a.move('n-1', 'n-t', 0);
        await b.block('k', 'paragraph', 'kid', parentId: 'pdf', order: 0);
        await sync(a, b);
        await expectConverged([a, b]);
        expect(await a.parentOf('n-1'), 'n');
        expect(await a.parentOf('k'), 'n');
      },
    );

    test(
      'a recording keeps its transcript, a link its page, an image its '
      'text, in a note; on the home screen they hold nothing (derived text §5)',
      () async {
        await a.note('n', 'Plan', ['x']);
        await a.block('rec', 'audio', 'attachments/r/a.wav', parentId: 'n');
        await a.block('web', 'webbookmark', 'https://x.example', parentId: 'n');
        await a.block('pic', 'image', 'attachments/i/a.png', parentId: 'n');
        await a.block('home', 'webbookmark', 'https://y.example');
        await a.block('photo', 'image', 'attachments/j/b.png');
        await _start();
        await b.block('t', 'paragraph', 'transcript', parentId: 'rec');
        await b.block('p', 'paragraph', 'page', parentId: 'web');
        await b.block('s', 'paragraph', 'sign', parentId: 'pic');
        await a.block('h', 'paragraph', 'stray', parentId: 'home');
        await a.block('j', 'paragraph', 'stray too', parentId: 'photo');
        await sync(a, b);
        await expectConverged([a, b]);
        for (final r in [a, b]) {
          expect(await r.parentOf('t'), 'rec');
          expect(await r.parentOf('p'), 'web');
          expect(await r.parentOf('s'), 'pic');
          expect(await r.parentOf('j'), isNot('photo'));
          expect(await r.parentOf('h'), isNot('home'));
          expect(await r.text('h'), 'stray');
        }
      },
    );
  });

  test(
    'two notes made with one title: the later is renamed, once (§5.5)',
    () async {
      await _start();
      await a.note('na', 'Courses', ['milk']);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await b.note('nb', 'Courses', ['bread']);
      await sync(a, b);
      await expectConverged([a, b]);
      expect(await a.text('na'), 'Courses');
      expect(await a.text('nb'), 'Courses (2)');
      expect(await a.text('nb-t'), 'Courses (2)');
    },
  );

  test('the Inbox made on two devices is one folder', () async {
    await a.run(() => CaptureService().ensureInbox());
    await b.run(() => CaptureService().ensureInbox());
    await a.run(() => CaptureService().createNote('From a'));
    await b.run(() => CaptureService().createNote('From b'));
    await _start();
    final inbox = IdFactory.system('inbox');
    expect(
      await a.count('block_property', "key = 'system' AND value = 'inbox'"),
      1,
    );
    expect(await a.count('block', "parent_id = '$inbox'"), 2);
  });

  test(
    'two Inbox folders with their own ids are folded into one (§5.6)',
    () async {
      for (final (r, id) in [(a, 'ia'), (b, 'ib')]) {
        await r.block(id, 'folder', 'Inbox');
        await r.db.insert('block_property', {
          'id': 'p-$id',
          'block_id': id,
          'key': 'system',
          'value': 'inbox',
          'created_at': 1,
          'updated_at': 1,
        });
        await r.note('n$id', 'Note $id', ['x'], parentId: id);
      }
      await _start();
      await syncAll([a, b]);
      await expectConverged([a, b]);
      expect(await a.exists('ia'), isTrue);
      expect(await a.exists('ib'), isFalse);
      expect(await a.parentOf('nib'), 'ia');
    },
  );

  test('the note of a day made on two devices is one note', () async {
    final day = DateTime(2026, 11, 26, 9);
    await a.recorder.enable();
    await b.recorder.enable();
    final ida = await a.run(() => DailyNoteService.instance.today(now: day));
    final idb = await b.run(() => DailyNoteService.instance.today(now: day));
    expect(ida, idb);
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await a.count('block', "parent_id = '$ida'"), 2);
    expect(
      await a.count('block_property', "key = 'system' AND value = 'journal'"),
      1,
    );
  });

  test('the sample content made on two devices is not doubled', () async {
    await SampleContent.seed(a.db);
    await SampleContent.seed(b.db);
    final before = await a.count('block');
    await _start();
    expect(await a.count('block'), before);
    expect(await b.count('block'), before);
  });

  test('the sample deleted on one device stays deleted', () async {
    await SampleContent.seed(a.db);
    await SampleContent.seed(b.db);
    await a.recorder.enable();
    await b.recorder.enable();
    final folder = IdFactory.named('sample:en:folder');
    await a.run(() => TrashService.instance.moveToTrash(folder));
    await sync(a, b);
    await expectConverged([a, b]);
    expect(await b.exists(folder), isFalse);
  });

  test('properties: last writer wins per key, removals travel', () async {
    await a.note('n', 'Note', ['x']);
    await _start();
    await a.run(() => PinService.instance.pin('n'));
    await sync(a, b);
    expect(
      await b.count('block_property', "block_id = 'n' AND key = 'pinned'"),
      1,
    );
    await b.run(() => PinService.instance.unpin('n'));
    await sync(a, b);
    await expectConverged([a, b]);
    expect(
      await a.count('block_property', "block_id = 'n' AND key = 'pinned'"),
      0,
    );
  });

  test('the text of a file travels and is searchable on the other device '
      '(#191)', () async {
    await a.note('n', 'Note', ['x']);
    await a.block('d', 'document', 'attachments/1/a.pdf', parentId: 'n');
    await a.block('i', 'image', 'attachments/2/b.png', parentId: 'n');
    await _start();
    await a.run(
      () => BlockContentDatabase.instance.indexExtractedText(
        'd',
        'quarterly zebra report',
      ),
    );
    // A photo with no words: this device's note only.
    await a.run(
      () async => BlockPropertyDatabase.setValue(
        a.db,
        'i',
        BlockPropertyDatabase.keyTextChecked,
        '1',
      ),
    );
    await sync(a, b);
    await expectConverged([a, b]);
    final found = await b.run(
      () => BlockContentDatabase.instance.searchBlocks('zebra'),
    );
    expect(found.map((r) => r.blockId), ['d']);
    expect(await b.count('block_property', "key = 'text_checked'"), 0);
  });

  test('a file renamed on a device is found by that name on the other '
      '(#251)', () async {
    await a.note('n', 'Note', ['x']);
    await a.block('d', 'document', 'attachments/1/scan.pdf', parentId: 'n');
    await a.block('new', 'image', 'attachments/2/IMG_1.jpg');
    await _start();
    await a.run(
      () => BlockContentDatabase.instance.indexExtractedText('d', 'zebra'),
    );
    final names = FileNames();
    addTearDown(names.dispose);
    for (final (id, name) in [('d', 'Lease.pdf'), ('new', 'Beach.jpg')]) {
      await a.run(() => names.rename(id, 'attachments/1/scan.pdf', name));
    }
    await sync(a, b);
    Future<List<String>> found(String word) async => [
      for (final r in await b.run(
        () => BlockContentDatabase.instance.searchBlocks(word),
      ))
        r.blockId,
    ];
    expect(await found('lease'), ['d']);
    expect(await found('zebra'), ['d']);
    expect(await found('beach'), ['new']);
  });

  test('texts extracted before they were synced are sent once '
      '(#191)', () async {
    await a.note('n', 'Note', ['x']);
    await a.block('d', 'document', 'attachments/1/a.pdf', parentId: 'n');
    await _start();
    // As an older version left it: the text written, never recorded.
    await a.run(
      () => BlockContentDatabase.instance.indexExtractedText('d', 'zebra'),
    );
    await a.db.delete('sync_dirty_property');
    await a.db.delete('sync_meta', where: "key = 'extracted_text_recorded'");
    await a.db.close();
    a = await Replica.open(tmp, 'a');

    await sync(a, b);
    expect(
      await b.count(
        'block_property',
        "block_id = 'd' AND key = 'extracted_text'",
      ),
      1,
    );
    expect(await a.recorder.mismatches(), isEmpty);
  });

  test('a note changed by a sync keeps a version first (§9)', () async {
    await a.note('n', 'Note', ['before']);
    await _start();
    await b.setText('n-1', 'after');
    await sync(a, b);
    final versions = await a.run(() => NoteVersions.instance.list('n'));
    expect(
      versions.where((v) => v.reason == NoteVersions.reasonBeforeSync),
      isNotEmpty,
    );
  });

  test('remote changes are announced', () async {
    await a.note('n', 'Note', ['x']);
    await _start();
    final events = <RemoteChanges>[];
    final sub = SyncEvents.stream.listen(events.add);
    await b.setText('n-1', 'y');
    await sync(a, b);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(events.any((e) => e.changed.contains('n')), isTrue);
  });

  test('orphans left after a session go to the Inbox', () async {
    await _start();
    await a.note('lost', 'Lost', ['x'], parentId: 'nowhere');
    await a.block('p', 'paragraph', 'alone', parentId: 'gone-note');
    await sync(a, b);
    final moved = await b.applier.repairOrphans(recoveredTitle: 'Recovered');
    expect(moved, 2);
    await sync(a, b);
    await expectConverged([a, b]);
    final inbox = await BlockPropertyDatabase.findBlockWith(
      b.db,
      'system',
      'inbox',
    );
    expect(await b.parentOf('lost'), inbox);
    final note = await b.parentOf('p');
    expect(await b.parentOf(note!), inbox);
  });
}
