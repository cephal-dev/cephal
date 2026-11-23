import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
final versions = NoteVersions.instance;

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

Future<void> _note(String id, String title, List<String> text) async {
  await _block(id, 'note', title);
  await _block('$id-t', 'heading1', title, parentId: id, order: 0);
  for (var i = 0; i < text.length; i++) {
    await _block(
      '$id-${i + 1}',
      'paragraph',
      text[i],
      parentId: id,
      order: i + 1,
    );
  }
}

Future<void> _setText(String id, String text) async {
  await db.update(
    'block_content',
    {'content': text},
    where: 'block_id = ?',
    whereArgs: [id],
  );
  await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [id]);
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [text, id],
  );
}

Future<List<String>> _texts(String noteId) async => [
  for (final b in await versions.currentBlocks(noteId)) b.text,
];

Future<Set<String>> _found(String word) async => {
  for (final r in await db.rawQuery(
    'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
    [word],
  ))
    r['block_id'] as String,
};

final t0 = DateTime(2026, 11, 23, 10);
DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

void main() {
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  group('taking versions', () {
    test('keeps the note as it is, with its title', () async {
      await _note('n', 'Plan', ['one', 'two']);

      expect(
        await versions.snapshotIfDue(db, 'n', force: true, now: t0),
        isTrue,
      );

      final list = await versions.list('n');
      expect(list, hasLength(1));
      expect(list.single.title, 'Plan');
      expect(list.single.blockCount, 3);
      expect(list.single.createdAt, t0);
      expect(list.single.reason, NoteVersions.reasonAuto);
      final blocks = await versions.blocksOf(list.single.id);
      expect(blocks.map((b) => b.text), ['Plan', 'one', 'two']);
      expect(blocks.first.type, BlockType.heading1);
      expect(blocks.map((b) => b.id), ['n-t', 'n-1', 'n-2']);
    });

    test('not twice within five minutes, again after', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      await _setText('n-1', 'two');

      expect(await versions.snapshotIfDue(db, 'n', now: at(4)), isFalse);
      expect(await versions.snapshotIfDue(db, 'n', now: at(5)), isTrue);
      expect(await versions.list('n'), hasLength(2));
    });

    test('forcing ignores the delay', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      await _setText('n-1', 'two');

      expect(
        await versions.snapshotIfDue(db, 'n', force: true, now: at(1)),
        isTrue,
      );
    });

    test('a note that did not change is not kept twice', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);

      expect(
        await versions.snapshotIfDue(db, 'n', force: true, now: at(60)),
        isFalse,
      );
      expect(await versions.list('n'), hasLength(1));
    });

    test(
      'a note with nothing in it, or not saved yet, has nothing to keep',
      () async {
        expect(await versions.snapshotIfDue(db, 'nope', force: true), isFalse);
        await _block('empty', 'note', 'Empty');
        expect(await versions.snapshotIfDue(db, 'empty', force: true), isFalse);
      },
    );

    test(
      'the most recent first, and a type change counts as a change',
      () async {
        await _note('n', 'Plan', ['one']);
        await versions.snapshotIfDue(db, 'n', force: true, now: t0);
        await db.update(
          'block',
          {'type': 'quote'},
          where: 'id = ?',
          whereArgs: ['n-1'],
        );
        await versions.snapshotIfDue(db, 'n', force: true, now: at(10));

        final list = await versions.list('n');
        expect(list.map((v) => v.createdAt), [at(10), t0]);
      },
    );

    test('versions of two notes stay apart', () async {
      await _note('a', 'A', ['x']);
      await _note('b', 'B', ['y']);
      await versions.snapshotIfDue(db, 'a', force: true, now: t0);
      await versions.snapshotIfDue(db, 'b', force: true, now: t0);

      expect((await versions.list('a')).single.title, 'A');
      expect((await versions.list('b')).single.title, 'B');
    });
  });

  group('keeping them', () {
    test('only for 30 days', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      await _setText('n-1', 'two');
      await versions.snapshotIfDue(db, 'n', force: true, now: at(60 * 24 * 29));

      expect(
        await versions.purgeExpired(now: t0.add(const Duration(days: 31))),
        1,
      );
      expect(await versions.list('n'), hasLength(1));
    });

    test('taking a new one clears the old ones of that note', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      await _setText('n-1', 'two');
      await versions.snapshotIfDue(
        db,
        'n',
        force: true,
        now: t0.add(const Duration(days: 31)),
      );

      expect(await versions.list('n'), hasLength(1));
    });

    test('at most 200 per note', () async {
      await _note('n', 'Plan', ['0']);
      for (var i = 1; i <= 205; i++) {
        await _setText('n-1', '$i');
        await versions.snapshotIfDue(db, 'n', force: true, now: at(i * 10));
      }
      final list = await versions.list('n');
      expect(list, hasLength(200));
      // The newest are the ones kept.
      expect((await versions.blocksOf(list.first.id)).last.text, '205');
    });

    test('erasing a note for good takes its history with it', () async {
      await _note('n', 'Plan', ['secret']);
      await _note('other', 'Other', ['fine']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      await versions.snapshotIfDue(db, 'other', force: true, now: t0);

      final item = await TrashService.instance.moveToTrash('n');
      // In the trash the history is still there: a restore brings it back.
      expect(await versions.list('n'), hasLength(1));
      await TrashService.instance.purge(item.id);

      expect(await versions.list('n'), isEmpty);
      expect(await versions.list('other'), hasLength(1));
    });
  });

  group('comparing', () {
    test('says what restoring would change', () async {
      await _note('n', 'Plan', ['one', 'two', 'three']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      final old = (await versions.list('n')).single;
      await _setText('n-1', 'ONE');
      await db.delete('block', where: 'id = ?', whereArgs: ['n-2']);
      await _block('n-9', 'paragraph', 'new', parentId: 'n', order: 9);

      final diff = NoteVersions.diff(
        await versions.blocksOf(old.id),
        await versions.currentBlocks('n'),
      );

      expect(diff.map((e) => e.kind), [
        DiffKind.same,
        DiffKind.changed,
        DiffKind.onlyInVersion,
        DiffKind.same,
        DiffKind.onlyNow,
      ]);
      expect(diff[1].version!.text, 'one');
      expect(diff[1].current!.text, 'ONE');
      expect(diff[2].version!.text, 'two');
      expect(diff[4].current!.text, 'new');
    });

    test('identical states show no difference', () async {
      await _note('n', 'Plan', ['one']);
      await versions.snapshotIfDue(db, 'n', force: true, now: t0);
      final old = (await versions.list('n')).single;

      final diff = NoteVersions.diff(
        await versions.blocksOf(old.id),
        await versions.currentBlocks('n'),
      );
      expect(diff.every((e) => e.kind == DiffKind.same), isTrue);
    });
  });

  group('restoring', () {
    Future<NoteVersion> keep(String note, DateTime when) async {
      await versions.snapshotIfDue(db, note, force: true, now: when);
      return (await versions.list(note)).first;
    }

    test('puts the old text back, in the old order', () async {
      await _note('n', 'Plan', ['one', 'two', 'three']);
      final old = await keep('n', t0);
      await _setText('n-1', 'CHANGED');
      await db.update(
        'block',
        {'order': 9},
        where: 'id = ?',
        whereArgs: ['n-2'],
      );

      await versions.restore(old.id, now: at(30));

      expect(await _texts('n'), ['Plan', 'one', 'two', 'three']);
    });

    test('a block deleted since comes back with its id', () async {
      await _note('n', 'Plan', ['one', 'two']);
      final old = await keep('n', t0);
      await db.delete('block', where: 'id = ?', whereArgs: ['n-2']);

      await versions.restore(old.id, now: at(30));

      expect(await _texts('n'), ['Plan', 'one', 'two']);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['n-2'],
        )).single['parent_id'],
        'n',
      );
      expect(await _found('two'), {'n-2'});
    });

    test('a block added since is taken out', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      await _block('n-9', 'paragraph', 'added later', parentId: 'n', order: 9);

      await versions.restore(old.id, now: at(30));

      expect(await _texts('n'), ['Plan', 'one']);
      expect(await _found('added'), isEmpty);
    });

    test('a block that moved to another note is not stolen back', () async {
      await _note('n', 'Plan', ['one', 'moved']);
      await _note('other', 'Other', []);
      final old = await keep('n', t0);
      await db.update(
        'block',
        {'parent_id': 'other', 'order': 5},
        where: 'id = ?',
        whereArgs: ['n-2'],
      );

      await versions.restore(old.id, now: at(30));

      // It stays where it went; the note gets a copy of its text with a new id.
      expect(await _texts('n'), ['Plan', 'one', 'moved']);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['n-2'],
        )).single['parent_id'],
        'other',
      );
    });

    test('the state before is kept, so a restore can be undone', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      await _setText('n-1', 'edited');

      final restored = await versions.restore(old.id, now: at(30));
      expect(await _texts('n'), ['Plan', 'one']);

      final safety = await versions.byId(restored.safetyVersionId!);
      expect(safety!.reason, NoteVersions.reasonBeforeRestore);
      await versions.restore(safety.id, now: at(31));
      expect(await _texts('n'), ['Plan', 'edited']);
    });

    test('an older title is a rename: links to the note follow', () async {
      await _note('n', 'Old name', ['one']);
      final old = await keep('n', t0);
      await _setText('n-t', 'New name');
      await _setText('n', 'New name');
      await _note('linker', 'Linker', ['see [[New name]]']);
      await db.insert('links', {
        'id': 'l',
        'source_block_id': 'linker-1',
        'target_note_id': 'n',
        'created_at': 1,
      });

      final restored = await versions.restore(old.id, now: at(30));

      expect(restored.renamedFrom, 'New name');
      expect(await _texts('n'), ['Old name', 'one']);
      expect(
        (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: ['n'],
        )).single['content'],
        'Old name',
      );
      expect(
        (await db.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: ['linker-1'],
        )).single['content'],
        'see [[Old name]]',
      );
      expect(await _found('Old'), containsAll(['n', 'n-t']));
    });

    test('a title taken meanwhile becomes (2)', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      await _setText('n-t', 'Other');
      await _setText('n', 'Other');
      await _note('x', 'Plan', []);

      final restored = await versions.restore(old.id, now: at(30));

      expect(restored.title, 'Plan (2)');
      expect(await _texts('n'), ['Plan (2)', 'one']);
    });

    test('tags and links are worked out again', () async {
      await _note('n', 'Plan', ['see [[Target]] #keep']);
      await _note('t', 'Target', []);
      final old = await keep('n', t0);
      await _setText('n-1', 'plain');
      await db.delete('block_tags');
      await db.delete('links');

      await versions.restore(old.id, now: at(30));

      expect(
        [for (final r in await db.query('block_tags')) r['tag']],
        ['keep'],
      );
      expect(
        [for (final r in await db.query('links')) r['target_note_id']],
        ['t'],
      );
    });

    test('an image taken out goes to the trash, its file is kept', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      await _block(
        'n-img',
        'image',
        'attachments/x/a.png',
        parentId: 'n',
        order: 9,
      );

      await versions.restore(old.id, now: at(30));

      final trash = await TrashService.instance.list();
      expect(trash.map((i) => i.type), [BlockType.image]);
    });

    test('open editors are told the note changed', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      final events = <NotesRefactored>[];
      final sub = RefactoringEvents.stream.listen(events.add);

      await versions.restore(old.id, now: at(30));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(events.single.changed, {'n'});
    });

    test('a version of a note that is gone cannot be restored', () async {
      await _note('n', 'Plan', ['one']);
      final old = await keep('n', t0);
      await db.delete('block', where: 'id = ?', whereArgs: ['n']);

      expect(() => versions.restore(old.id), throwsStateError);
      expect(() => versions.restore('nope'), throwsStateError);
    });
  });
}
