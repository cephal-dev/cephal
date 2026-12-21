import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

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
  await SearchIndex.set(db, id, content ?? '');
}

Future<void> _link(String sourceBlockId, String targetNoteId) =>
    db.insert('links', {
      'id': 'l-$sourceBlockId-$targetNoteId',
      'source_block_id': sourceBlockId,
      'target_note_id': targetNoteId,
      'created_at': 1,
    });

Future<String?> _content(String blockId) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
  return rows.single['content'] as String?;
}

void main() {
  sqfliteFfiInit();

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    await _block('target', 'note', 'Target');
    await _block('other', 'note', 'Other');
    await _block('src', 'note', 'Source');
    await _block(
      'b1',
      'paragraph',
      'see [[Target]] and [[Other]]',
      parentId: 'src',
      order: 2,
    );
    await _block(
      'b2',
      'paragraph',
      'also [[target]]',
      parentId: 'src',
      order: 1,
    );
    await _block(
      'b3',
      'paragraph',
      'unrelated [[Other]]',
      parentId: 'src',
      order: 3,
    );
    await _link('b1', 'target');
    await _link('b1', 'other');
    await _link('b2', 'target');
    await _link('b3', 'other');
  });

  tearDown(() => db.close());

  test('a save writes only the links that changed', () async {
    BlockDatabase.useDatabaseForTesting(db);
    addTearDown(() => BlockDatabase.useDatabaseForTesting(null));
    // Written twice by an older version.
    await db.insert('links', {
      'id': 'twice',
      'source_block_id': 'b3',
      'target_note_id': 'other',
      'created_at': 1,
    });
    await LinkDatabase.instance.syncLinksForBlocks({
      'b1': ['target', 'target'],
      'b2': ['target', 'other'],
      'b3': ['other'],
      // More blocks than one statement takes.
      for (var i = 0; i < 1000; i++) 'none-$i': const [],
    });
    final rows = await db.query(
      'links',
      orderBy: 'source_block_id, target_note_id DESC',
    );
    expect(
      [for (final r in rows) (r['source_block_id'], r['target_note_id'])],
      [('b1', 'target'), ('b2', 'target'), ('b2', 'other'), ('b3', 'other')],
    );
    // The links that stay are the same rows.
    expect(rows[0]['id'], 'l-b1-target');
    expect(rows[1]['id'], 'l-b2-target');
  });

  group('rewriteLinkText', () {
    test(
      'rewrites only links to the renamed note, case-insensitively',
      () async {
        final changed = await LinkDatabase.rewriteLinkText(
          db,
          'Target',
          'Goal',
        );

        expect(changed..sort(), ['b1', 'b2']);
        expect(await _content('b1'), 'see [[Goal]] and [[Other]]');
        expect(await _content('b2'), 'also [[Goal]]');
        expect(await _content('b3'), 'unrelated [[Other]]');
      },
    );

    test('keeps the full-text index in sync', () async {
      await LinkDatabase.rewriteLinkText(db, 'Target', 'Goal');

      final fts = await db.rawQuery(
        "SELECT content FROM block_content_fts WHERE block_id = 'b2'",
      );
      expect(fts.single['content'], 'also [[Goal]]');
    });

    test('rewrites links that were never indexed in the links table', () async {
      await _block('b4', 'paragraph', 'old [[Target]]', parentId: 'src');

      final changed = await LinkDatabase.rewriteLinkText(db, 'Target', 'Goal');

      expect(changed, contains('b4'));
      expect(await _content('b4'), 'old [[Goal]]');
    });

    test('returns nothing when no block links to the note', () async {
      expect(await LinkDatabase.rewriteLinkText(db, 'Source', 'New'), isEmpty);
    });
  });

  group('backlinksFor', () {
    test(
      'lists linking blocks with their note title, in block order',
      () async {
        final backlinks = await LinkDatabase.backlinksFor(db, 'target');

        expect(backlinks.map((b) => b.sourceBlockId), ['b2', 'b1']);
        expect(backlinks.first.sourceNoteId, 'src');
        expect(backlinks.first.sourceNoteTitle, 'Source');
        expect(backlinks.first.content, 'also [[target]]');
      },
    );

    test('excludes links coming from inside the note itself', () async {
      await _block('self', 'paragraph', 'me [[Target]]', parentId: 'target');
      await _link('self', 'target');

      final backlinks = await LinkDatabase.backlinksFor(db, 'target');

      expect(backlinks.map((b) => b.sourceBlockId), ['b2', 'b1']);
    });

    test('is empty for a note nobody links to', () async {
      expect(await LinkDatabase.backlinksFor(db, 'src'), isEmpty);
    });
  });

  group('mentions (FR-5.9)', () {
    setUp(() async {
      // A second note with a title block, then text that names "Target".
      await _block('n2', 'note', 'Notes');
      await _block('n2t', 'heading1', 'Notes', parentId: 'n2', order: 0);
      await _block(
        'm1',
        'paragraph',
        'I met target yesterday',
        parentId: 'n2',
        order: 1,
      );
      await _block(
        'm2',
        'paragraph',
        'targets are not it',
        parentId: 'n2',
        order: 2,
      );
      await _block(
        'm3',
        'paragraph',
        'already [[Target]] here',
        parentId: 'n2',
        order: 3,
      );
      await _block(
        'm4',
        'heading1',
        'Target as a title',
        parentId: 'other',
        order: 0,
      );
    });

    test('lists plain mentions, not links, longer words or titles', () async {
      final mentions = await LinkDatabase.mentionsFor(db, 'target', 'Target');

      expect(mentions.map((m) => m.sourceBlockId), ['m1']);
      expect(mentions.single.sourceNoteTitle, 'Notes');
    });

    test('a note never mentions itself', () async {
      await _block(
        'self',
        'paragraph',
        'Target again',
        parentId: 'target',
        order: 2,
      );

      final mentions = await LinkDatabase.mentionsFor(db, 'target', 'Target');

      expect(mentions.map((m) => m.sourceBlockId), ['m1']);
    });

    test('an empty title has no mentions', () async {
      expect(await LinkDatabase.mentionsFor(db, 'target', ' '), isEmpty);
    });

    test('linking rewrites the text, the index and the links table', () async {
      final text = await LinkDatabase.linkMentionsInBlock(db, 'm1', 'Target');

      expect(text, 'I met [[Target]] yesterday');
      expect(await _content('m1'), 'I met [[Target]] yesterday');
      final fts = await db.rawQuery(
        "SELECT content FROM block_content_fts WHERE block_id = 'm1'",
      );
      expect(fts.single['content'], 'I met [[Target]] yesterday');
      final backlinks = await LinkDatabase.backlinksFor(db, 'target');
      expect(backlinks.map((b) => b.sourceBlockId), contains('m1'));
      expect(await LinkDatabase.mentionsFor(db, 'target', 'Target'), isEmpty);
    });

    test('linking a block with no mention changes nothing', () async {
      expect(
        await LinkDatabase.linkMentionsInBlock(db, 'm3', 'Target'),
        isNull,
      );
    });
  });
}
