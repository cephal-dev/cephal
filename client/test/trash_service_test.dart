import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late Directory tmp;
final trash = TrashService.instance;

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

/// A note `id` titled [title] with a title block `<id>-t` and the paragraphs.
Future<void> _note(
  String id,
  String title,
  List<String> paragraphs, {
  String? folder,
  double order = 1,
}) async {
  await _block(id, 'note', title, parentId: folder, order: order);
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

Future<bool> _exists(String id) async =>
    (await db.query('block', where: 'id = ?', whereArgs: [id])).isNotEmpty;

Future<String?> _text(String id) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [id],
  );
  return rows.isEmpty ? null : rows.single['content'] as String?;
}

Future<Set<String>> _found(String word) async => {
  for (final r in await db.rawQuery(
    'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
    [word],
  ))
    r['block_id'] as String,
};

Future<List<String>> _linkTargets(String source) async => [
  for (final r in await db.query(
    'links',
    where: 'source_block_id = ?',
    whereArgs: [source],
  ))
    r['target_note_id'] as String,
];

Future<List<String>> _childIds(String parent) async => [
  for (final r in await db.query(
    'block',
    columns: ['id'],
    where: 'parent_id = ?',
    whereArgs: [parent],
    orderBy: '"order"',
  ))
    r['id'] as String,
];

void main() {
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cephal_trash_');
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
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await tmp.delete(recursive: true);
  });

  test(
    'creating the tables twice (a migration on a new database) is harmless',
    () async {
      await TrashService.onCreate(db, BlockDatabase.schemaVersion);
      await TrashService.onCreate(db, BlockDatabase.schemaVersion);
      expect(await trash.count(), 0);
    },
  );

  group('moving to the trash', () {
    test(
      'a folder goes with everything under it, out of every table',
      () async {
        await _block('f', 'folder', 'Projects');
        await _block('sub', 'folder', 'Old', parentId: 'f');
        await _note('n', 'Plan zebra', ['one', 'two'], folder: 'sub');
        await db.insert('block_tags', {'block_id': 'n-1', 'tag': 'idea'});
        await _note('other', 'Other', ['see [[Plan zebra]]']);
        await db.insert('links', {
          'id': 'l1',
          'source_block_id': 'other-1',
          'target_note_id': 'n',
          'created_at': 1,
        });

        final item = await trash.moveToTrash('f');

        expect(item.title, 'Projects');
        expect(item.type, BlockType.folder);
        expect(item.blockCount, 6);
        for (final id in ['f', 'sub', 'n', 'n-t', 'n-1', 'n-2']) {
          expect(await _exists(id), isFalse, reason: id);
          expect(await _text(id), isNull, reason: id);
        }
        expect(await _found('zebra'), {'other-1'});
        expect(await db.query('block_tags'), isEmpty);
        // The link into the trashed note is gone, the note linking is not.
        expect(await db.query('links'), isEmpty);
        expect(await _exists('other-1'), isTrue);
        expect(await _text('other-1'), 'see [[Plan zebra]]');
      },
    );

    test('the item says what and where it was', () async {
      await _block('f', 'folder', 'Projects');
      await _note('n', 'Plan', ['one'], folder: 'f');

      final item = await trash.moveToTrash('n-1');

      expect(item.title, 'one');
      expect(item.place, 'Projects / Plan');
      expect(item.blockCount, 1);
      final listed = await trash.list();
      expect(listed.map((i) => i.id), [item.id]);
      expect(await trash.count(), 1);
    });

    test('most recent first', () async {
      await _note('a', 'A', []);
      await _note('b', 'B', []);
      final t0 = DateTime(2026, 1, 1);
      await trash.moveToTrash('a', now: t0);
      await trash.moveToTrash('b', now: t0.add(const Duration(days: 1)));

      expect((await trash.list()).map((i) => i.title), ['B', 'A']);
    });

    test('a block that does not exist is refused', () async {
      expect(() => trash.moveToTrash('nope'), throwsStateError);
      expect(await trash.count(), 0);
    });

    test('references to a trashed block survive it', () async {
      await _note('a', 'A', ['target']);
      await _note('b', 'B', ['((a-1))']);
      await db.insert('block_references', {
        'source_block_id': 'b-1',
        'target_block_id': 'a-1',
      });

      await trash.moveToTrash('a');

      expect(
        await db.query(
          'block_references',
          where: 'target_block_id = ?',
          whereArgs: ['a-1'],
        ),
        hasLength(1),
      );
    });
  });

  group('restoring', () {
    test('everything comes back as it was', () async {
      await _block('f', 'folder', 'Projects', order: 4);
      await _note('n', 'Plan zebra', ['one', 'link to [[Other]]'], folder: 'f');
      await _note('other', 'Other', ['back to [[Plan zebra]]']);
      await db.insert('block_tags', {'block_id': 'n-1', 'tag': 'idea/x'});
      await db.insert('block_property', {
        'id': 'p1',
        'block_id': 'n-1',
        'key': 'k',
        'value': 'v',
        'created_at': 1,
        'updated_at': 1,
      });
      await _block(
        'quoter',
        'paragraph',
        '((n-2))',
        parentId: 'other',
        order: 9,
      );
      await db.insert('block_references', {
        'source_block_id': 'quoter',
        'target_block_id': 'n-2',
      });
      await db.insert('block_references', {
        'source_block_id': 'n-1',
        'target_block_id': 'quoter',
      });

      final item = await trash.moveToTrash('f');
      final restored = await trash.restore(item.id);

      expect(restored.blockId, 'f');
      expect(restored.parentId, isNull);
      expect(restored.renamed, isEmpty);
      expect(await _childIds('f'), ['n']);
      expect(await _childIds('n'), ['n-t', 'n-1', 'n-2']);
      expect(await _text('n-2'), 'link to [[Other]]');
      expect(await _found('zebra'), containsAll(['n', 'n-t', 'other-1']));
      expect(
        await db.query('block_tags', where: 'block_id = ?', whereArgs: ['n-1']),
        hasLength(1),
      );
      expect(
        await db.query(
          'block_property',
          where: 'block_id = ?',
          whereArgs: ['n-1'],
        ),
        hasLength(1),
      );
      expect(
        await db.query(
          'block_references',
          where: 'source_block_id = ?',
          whereArgs: ['n-1'],
        ),
        hasLength(1),
      );
      // Links, in both directions.
      expect(await _linkTargets('n-2'), ['other']);
      expect(await _linkTargets('other-1'), ['n']);
      expect(await trash.count(), 0);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['f'],
        )).single['order'],
        4,
      );
    });

    test('a block goes back into its note, at its place', () async {
      await _note('n', 'Plan', ['one', 'two', 'three']);
      final item = await trash.moveToTrash('n-2');
      expect(await _childIds('n'), ['n-t', 'n-1', 'n-3']);

      final restored = await trash.restore(item.id);

      expect(restored.parentId, 'n');
      expect(await _childIds('n'), ['n-t', 'n-1', 'n-2', 'n-3']);
    });

    test('a note whose title was taken meanwhile gets (2)', () async {
      await _note('n', 'Plan', ['one']);
      final item = await trash.moveToTrash('n');
      await _note('new', 'Plan', []);

      final restored = await trash.restore(item.id);

      expect(restored.renamed, [('Plan', 'Plan (2)')]);
      expect(await _text('n'), 'Plan (2)');
      expect(await _text('n-t'), 'Plan (2)');
      expect(await _text('new'), 'Plan');
    });

    test('a folder whose parent is gone goes to the root', () async {
      await _block('f', 'folder', 'Outer');
      await _block('inner', 'folder', 'Inner', parentId: 'f');
      final item = await trash.moveToTrash('inner');
      await trash.moveToTrash('f');

      final restored = await trash.restore(item.id);

      expect(restored.parentId, isNull);
      expect(
        (await db.query(
          'block',
          where: 'id = ?',
          whereArgs: ['inner'],
        )).single['parent_id'],
        isNull,
      );
      expect(restored.inNewNote, isFalse);
    });

    test('a block whose note is gone goes into a new note', () async {
      await _note('n', 'Plan', ['precious']);
      final item = await trash.moveToTrash('n-1');
      await trash.moveToTrash('n');

      final restored = await trash.restore(item.id);

      expect(restored.inNewNote, isTrue);
      expect(await _text(restored.parentId!), 'Restored blocks');
      expect(await _text('n-1'), 'precious');
      expect(await _childIds(restored.parentId!), hasLength(2));
    });

    test('restoring twice, or something not there, is refused', () async {
      await _note('n', 'Plan', []);
      final item = await trash.moveToTrash('n');
      await trash.restore(item.id);

      expect(() => trash.restore(item.id), throwsStateError);
    });

    test('a title with LIKE characters still finds its links', () async {
      await _note('n', '100%_done', []);
      await _note('o', 'Other', ['see [[100%_done]]']);
      final item = await trash.moveToTrash('n');

      await trash.restore(item.id);

      expect(await _linkTargets('o-1'), ['n']);
    });
  });

  group('erasing', () {
    test('purge removes one item', () async {
      await _note('a', 'A', []);
      await _note('b', 'B', []);
      final a = await trash.moveToTrash('a');
      await trash.moveToTrash('b');

      await trash.purge(a.id);

      expect((await trash.list()).map((i) => i.title), ['B']);
    });

    test('empty clears the trash', () async {
      await _note('a', 'A', []);
      await _note('b', 'B', []);
      await trash.moveToTrash('a');
      await trash.moveToTrash('b');

      expect(await trash.empty(), 2);
      expect(await trash.count(), 0);
    });

    test('only items older than 30 days expire', () async {
      await _note('old', 'Old', []);
      await _note('young', 'Young', []);
      final now = DateTime(2026, 6, 30);
      await trash.moveToTrash(
        'old',
        now: now.subtract(const Duration(days: 31)),
      );
      await trash.moveToTrash(
        'young',
        now: now.subtract(const Duration(days: 29)),
      );

      expect(await trash.purgeExpired(now: now), 1);
      expect((await trash.list()).map((i) => i.title), ['Young']);
    });

    test('an item expires at exactly 30 days', () async {
      await _note('a', 'A', []);
      final now = DateTime(2026, 6, 30);
      final item = await trash.moveToTrash(
        'a',
        now: now.subtract(const Duration(days: 30)),
      );

      expect(item.expiresAt, now);
      expect(await trash.purgeExpired(now: now), 1);
    });
  });

  group('attachments', () {
    Future<(String, File)> media(String id, {String? parent}) async {
      final src = File(p.join(tmp.path, 'src', 'scan.pdf'));
      await src.parent.create(recursive: true);
      await src.writeAsString('pdf');
      final reference = await AttachmentStore.instance.import(src.path);
      await _block(id, 'document', reference, parentId: parent);
      return (reference, File(AttachmentStore.instance.resolve(reference)));
    }

    test('the file stays while the item is in the trash', () async {
      final (reference, file) = await media('d');
      await trash.moveToTrash('d');

      await AttachmentStore.instance.deleteIfUnreferenced(db, reference);

      expect(await file.exists(), isTrue);
    });

    test('purging the item deletes the file', () async {
      final (_, file) = await media('d');
      final item = await trash.moveToTrash('d');

      await trash.purge(item.id);

      expect(await file.exists(), isFalse);
    });

    test('restoring keeps the file and its text index', () async {
      final (reference, file) = await media('d');
      await db.insert('block_property', {
        'id': 'p',
        'block_id': 'd',
        'key': 'extracted_text',
        'value': 'invoice walrus',
        'created_at': 1,
        'updated_at': 1,
      });
      final item = await trash.moveToTrash('d');
      await trash.restore(item.id);

      expect(await file.exists(), isTrue);
      expect(await _text('d'), reference);
      expect(await _found('walrus'), {'d'});
      expect(await db.query('trash_attachment'), isEmpty);
    });

    test('a file also used by a live block survives a purge', () async {
      final (reference, file) = await media('d');
      await _block('d2', 'document', reference);
      final item = await trash.moveToTrash('d');

      await trash.purge(item.id);

      expect(await file.exists(), isTrue);
    });
  });
}
