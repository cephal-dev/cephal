import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
late Directory tmp;
late AttachmentStore store;

Future<void> _addBlock(
  String id,
  String type,
  String? content, {
  String? parentId,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': 1.0,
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
}

Future<File> _source(String name, [String body = 'data']) async {
  final dir = await Directory(p.join(tmp.path, 'src')).create(recursive: true);
  return File(p.join(dir.path, name)).writeAsString(body);
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cephal_attachments_');
    store = AttachmentStore(p.join(tmp.path, 'app'));
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  test('import copies the file and returns a relative reference', () async {
    final source = await _source('photo.png', 'pixels');

    final reference = await store.import(source.path);

    expect(AttachmentStore.isManaged(reference), isTrue);
    expect(p.posix.basename(reference), 'photo.png');
    expect(await File(store.resolve(reference)).readAsString(), 'pixels');
    expect(await source.exists(), isTrue);
  });

  test('two imports of the same name do not collide', () async {
    final source = await _source('a.pdf');

    final first = await store.import(source.path);
    final second = await store.import(source.path);

    expect(first, isNot(second));
  });

  test('resolve leaves legacy absolute paths untouched', () {
    expect(store.resolve('/home/me/a.png'), '/home/me/a.png');
    expect(AttachmentStore.isManaged('/home/me/a.png'), isFalse);
  });

  group('deleteIfUnreferenced', () {
    test('removes the file and its folder when no block uses it', () async {
      final reference = await store.import((await _source('a.pdf')).path);
      final file = File(store.resolve(reference));

      await store.deleteIfUnreferenced(db, reference);

      expect(await file.exists(), isFalse);
      expect(await file.parent.exists(), isFalse);
    });

    test('keeps the file while another block references it', () async {
      final reference = await store.import((await _source('a.pdf')).path);
      await _addBlock('d1', 'document', reference);

      await store.deleteIfUnreferenced(db, reference);

      expect(await File(store.resolve(reference)).exists(), isTrue);
    });

    test('never deletes legacy external files', () async {
      final external = await _source('mine.pdf');

      await store.deleteIfUnreferenced(db, external.path);

      expect(await external.exists(), isTrue);
    });
  });

  test('referencesInSubtree finds media at any depth, once each', () async {
    await _addBlock('f1', 'folder', 'Folder');
    await _addBlock('f2', 'folder', 'Sub', parentId: 'f1');
    await _addBlock('i1', 'image', 'attachments/x/a.png', parentId: 'f2');
    await _addBlock('i2', 'image', 'attachments/x/a.png', parentId: 'f1');
    await _addBlock('d1', 'document', 'attachments/y/b.pdf', parentId: 'f1');
    await _addBlock('l1', 'document', '/legacy/c.pdf', parentId: 'f1');
    await _addBlock('other', 'image', 'attachments/z/o.png');

    final refs = await AttachmentStore.referencesInSubtree(db, 'f1');

    expect(refs..sort(), ['attachments/x/a.png', 'attachments/y/b.pdf']);
  });

  group('migrateLegacy', () {
    test('copies existing files and rewrites the block content', () async {
      final legacy = await _source('old.png', 'legacy');
      await _addBlock('i1', 'image', legacy.path);
      await _addBlock('i2', 'image', '/does/not/exist.png');
      await _addBlock('n1', 'note', legacy.path);

      final migrated = await store.migrateLegacy(db);

      expect(migrated, 1);
      final row =
          (await db.query(
            'block_content',
            where: 'block_id = ?',
            whereArgs: ['i1'],
          )).single;
      final reference = row['content'] as String;
      expect(AttachmentStore.isManaged(reference), isTrue);
      expect(await File(store.resolve(reference)).readAsString(), 'legacy');

      final missing = await db.query(
        'block_content',
        where: 'block_id = ?',
        whereArgs: ['i2'],
      );
      expect(missing.single['content'], '/does/not/exist.png');
    });

    test('is idempotent', () async {
      final legacy = await _source('old.png');
      await _addBlock('i1', 'image', legacy.path);

      await store.migrateLegacy(db);

      expect(await store.migrateLegacy(db), 0);
    });
  });
}
