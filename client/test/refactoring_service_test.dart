import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
final service = RefactoringService.instance;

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

/// A note with a title block `<id>-t` and the given paragraphs, `<id>-1`...
Future<void> _note(
  String id,
  String title,
  List<String> paragraphs, {
  String? folder,
}) async {
  await _block(id, 'note', title, parentId: folder, order: 1);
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

Future<List<String>> _childIds(String noteId) async {
  final rows = await db.query(
    'block',
    columns: ['id'],
    where: 'parent_id = ?',
    whereArgs: [noteId],
    orderBy: '"order" ASC',
  );
  return [for (final r in rows) r['id'] as String];
}

Future<String?> _text(String blockId) async {
  final rows = await db.query(
    'block_content',
    where: 'block_id = ?',
    whereArgs: [blockId],
  );
  return rows.isEmpty ? null : rows.single['content'] as String?;
}

Future<bool> _exists(String id) async =>
    (await db.query('block', where: 'id = ?', whereArgs: [id])).isNotEmpty;

Future<List<String>> _linkTargets(String sourceBlockId) async {
  final rows = await db.query(
    'links',
    where: 'source_block_id = ?',
    whereArgs: [sourceBlockId],
  );
  return [for (final r in rows) r['target_note_id'] as String];
}

Future<Map<String, Object?>> _row(String id) async =>
    (await db.query('block', where: 'id = ?', whereArgs: [id])).single;

Future<RefactoringProblem?> _problem(Future<Object?> Function() run) async {
  try {
    await run();
  } on RefactoringException catch (e) {
    return e.problem;
  }
  return null;
}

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
    await _block('folder', 'folder', 'Folder');
    await _note('a', 'Alpha', [
      'one',
      'two',
      'three',
      'four',
    ], folder: 'folder');
    await _note('b', 'Beta', ['b-one']);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  group('moveBlocks (FR-10.4)', () {
    test(
      'appends the blocks, in order, to the end of the target note',
      () async {
        final result = await service.moveBlocks(['a-3', 'a-1'], 'b');

        expect(await _childIds('b'), ['b-t', 'b-1', 'a-1', 'a-3']);
        expect(await _childIds('a'), ['a-t', 'a-2', 'a-4']);
        expect(result.blockCount, 2);
        expect(result.newNoteId, isNull);
      },
    );

    test(
      'a block keeps its id, its text, its tags and its references',
      () async {
        await db.insert('block_tags', {'block_id': 'a-1', 'tag': 'idea'});
        await _block('ref', 'paragraph', '((a-1))', parentId: 'b', order: 9);
        await db.insert('block_references', {
          'source_block_id': 'ref',
          'target_block_id': 'a-1',
        });

        await service.moveBlocks(['a-1'], 'b');

        expect(await _text('a-1'), 'one');
        expect(
          await db.query(
            'block_tags',
            where: 'block_id = ?',
            whereArgs: ['a-1'],
          ),
          hasLength(1),
        );
        expect(
          await db.query(
            'block_references',
            where: 'target_block_id = ?',
            whereArgs: ['a-1'],
          ),
          hasLength(1),
        );
      },
    );

    test('the title block cannot move', () async {
      expect(
        await _problem(() => service.moveBlocks(['a-t'], 'b')),
        RefactoringProblem.titleBlock,
      );
      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
    });

    test('refuses the note it is already in, a folder, nothing', () async {
      expect(
        await _problem(() => service.moveBlocks(['a-1'], 'a')),
        RefactoringProblem.sameNote,
      );
      expect(
        await _problem(() => service.moveBlocks(['a-1'], 'folder')),
        RefactoringProblem.notANote,
      );
      expect(
        await _problem(() => service.moveBlocks([], 'b')),
        RefactoringProblem.noBlocks,
      );
      expect(
        await _problem(() => service.moveBlocks(['missing'], 'b')),
        RefactoringProblem.noBlocks,
      );
    });

    test('a refused move changes nothing', () async {
      await _problem(() => service.moveBlocks(['a-1', 'a-t'], 'b'));
      expect(await _childIds('b'), ['b-t', 'b-1']);
      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
    });

    test('undo puts the blocks back where they were', () async {
      final result = await service.moveBlocks(['a-2', 'a-3'], 'b');
      await result.undo();

      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
      expect(await _childIds('b'), ['b-t', 'b-1']);
    });
  });

  group('moveIntoNote (FR-4.3)', () {
    test('a link of the home screen becomes the last block of a note, '
        'and Undo puts it back in its folder', () async {
      await _block(
        'link',
        'webbookmark',
        'https://example.org',
        parentId: 'folder',
        order: 5,
      );

      final result = await service.moveIntoNote('link', 'b');

      expect(await _childIds('b'), ['b-t', 'b-1', 'link']);
      expect(await _childIds('folder'), ['a']);

      await result.undo();

      expect(await _childIds('b'), ['b-t', 'b-1']);
      expect((await _row('link'))['parent_id'], 'folder');
      expect((await _row('link'))['order'], 5);
    });

    test('an image at the root goes into a note too', () async {
      await _block('img', 'image', 'attachments/x.png');

      await service.moveIntoNote('img', 'a');

      expect((await _childIds('a')).last, 'img');
    });

    test('refuses a block already in a note, a note, or a target that is '
        'not a note', () async {
      await _block('link', 'webbookmark', 'https://example.org');

      expect(
        await _problem(() => service.moveIntoNote('a-1', 'b')),
        RefactoringProblem.notANote,
      );
      expect(
        await _problem(() => service.moveIntoNote('a', 'b')),
        RefactoringProblem.notANote,
      );
      expect(
        await _problem(() => service.moveIntoNote('link', 'folder')),
        RefactoringProblem.notANote,
      );
      expect((await _row('link'))['parent_id'], isNull);
    });
  });

  group('noteFromItem (FR-4.3)', () {
    test('a PDF of a folder goes into a new note that takes its place, and '
        'Undo puts it back', () async {
      await _block(
        'pdf',
        'document',
        'attachments/report.pdf',
        parentId: 'folder',
        order: 7,
      );

      final result = await service.noteFromItem('pdf', 'Alpha');
      final note = result.newNoteId!;

      // The title was taken: it gets a number (FR-2.6).
      expect(await _text(note), 'Alpha (2)');
      expect((await _row(note))['parent_id'], 'folder');
      expect((await _row(note))['order'], 7);
      final children = await _childIds(note);
      expect(children, hasLength(2));
      expect(await _text(children.first), 'Alpha (2)');
      expect(children.last, 'pdf');

      await result.undo();

      expect(await _exists(note), isFalse);
      expect((await _row('pdf'))['parent_id'], 'folder');
      expect((await _row('pdf'))['order'], 7);
    });

    test('refuses an image, a block of a note, or an empty title', () async {
      await _block('img', 'image', 'attachments/x.png');
      await _block('link', 'webbookmark', 'https://example.org');

      expect(
        await _problem(() => service.noteFromItem('img', 'Picture')),
        RefactoringProblem.notANote,
      );
      expect(
        await _problem(() => service.noteFromItem('a-1', 'One')),
        RefactoringProblem.notANote,
      );
      expect(
        await _problem(() => service.noteFromItem('link', '  ')),
        RefactoringProblem.emptyTitle,
      );
    });

    test('a link\'s page goes under it, folded; Undo takes it away', () async {
      await _block(
        'link',
        'webbookmark',
        'https://example.org',
        parentId: 'folder',
      );

      final result = await service.noteFromItem(
        'link',
        'Example',
        pageText: 'First paragraph.\n\n## A heading\n\nSecond #tag.',
      );
      final note = result.newNoteId!;
      expect(await _childIds(note), [isNot('link'), 'link']);
      final page = await _childIds('link');
      expect(
        [for (final id in page) await _text(id)],
        ['First paragraph.', 'A heading', 'Second #tag.'],
      );
      expect((await _row(page[1]))['type'], 'heading2');
      final folded = await db.query(
        'block_property',
        where: 'block_id = ? AND key = ?',
        whereArgs: ['link', BlockPropertyDatabase.keyCollapsed],
      );
      expect(folded, hasLength(1));
      final tags = await db.query(
        'block_tags',
        where: 'tag = ?',
        whereArgs: ['tag'],
      );
      expect(tags.single['block_id'], page[2]);

      await result.undo();

      expect((await _row('link'))['parent_id'], 'folder');
      expect(await _childIds('link'), isEmpty);
      for (final id in page) {
        expect(await _exists(id), isFalse);
      }
      expect(
        await db.query(
          'block_property',
          where: 'block_id = ?',
          whereArgs: ['link'],
        ),
        isEmpty,
      );
    });
  });

  group('takeOutOfNote (derived text design §4)', () {
    test('a link goes to the note\'s folder, its page stays in the note; '
        'Undo puts both back', () async {
      await _block(
        'link',
        'webbookmark',
        'https://example.org',
        parentId: 'a',
        order: 1.5,
      );
      await _block('p1', 'paragraph', 'page one', parentId: 'link', order: 0);
      await _block('p2', 'paragraph', 'page two', parentId: 'link', order: 1);
      await BlockPropertyDatabase.setValue(
        db,
        'link',
        BlockPropertyDatabase.keyCollapsed,
        '1',
      );

      final result = await service.takeOutOfNote('link');

      final link = await _row('link');
      expect(link['parent_id'], 'folder');
      // After the note, the last item of the folder.
      expect((link['order'] as num) > 1, isTrue);
      // The page took the link's place, between "one" and "two".
      expect(await _childIds('a'), [
        'a-t',
        'a-1',
        'p1',
        'p2',
        'a-2',
        'a-3',
        'a-4',
      ]);
      expect(
        await db.query(
          'block_property',
          where: 'block_id = ?',
          whereArgs: ['link'],
        ),
        isEmpty,
      );

      await result.undo();

      expect((await _row('link'))['parent_id'], 'a');
      expect((await _row('link'))['order'], 1.5);
      expect(await _childIds('link'), ['p1', 'p2']);
      expect(await _childIds('a'), ['a-t', 'a-1', 'link', 'a-2', 'a-3', 'a-4']);
      expect(
        await db.query(
          'block_property',
          where: 'block_id = ?',
          whereArgs: ['link'],
        ),
        hasLength(1),
      );
    });

    test('a nested PDF of a note at the root goes to the root; '
        'a recording, a paragraph or a home item stay', () async {
      await _block('pdf', 'document', 'attachments/r.pdf', parentId: 'b-1');
      await _block('rec', 'audio', 'attachments/r.wav', parentId: 'b');
      await _block('home', 'document', 'attachments/h.pdf', parentId: 'folder');

      await service.takeOutOfNote('pdf');
      expect((await _row('pdf'))['parent_id'], isNull);

      for (final id in ['rec', 'b-1', 'home']) {
        expect(
          await _problem(() => service.takeOutOfNote(id)),
          RefactoringProblem.notANote,
          reason: id,
        );
      }
    });
  });

  group('promoteBlocks (FR-10.1)', () {
    test('makes a note in the same folder and leaves a link', () async {
      final result = await service.promoteBlocks(['a-2'], 'Two');
      final noteId = result.newNoteId!;

      final note = await _row(noteId);
      expect(note['type'], 'note');
      expect(note['parent_id'], 'folder');
      expect(await _text(noteId), 'Two');

      final children = await _childIds(noteId);
      expect(children, hasLength(2));
      expect(await _text(children.first), 'Two');
      expect((await _row(children.first))['type'], 'heading1');
      expect(children.last, 'a-2');
      expect(await _text('a-2'), 'two');

      // The link takes the place of the block.
      final source = await _childIds('a');
      expect(source, hasLength(5));
      final link = source[2];
      expect(link, isNot('a-2'));
      expect(await _text(link), '[[Two]]');
      expect(await _linkTargets(link), [noteId]);
      expect(source.where((id) => id == 'a-2'), isEmpty);
    });

    test('the new note can be found by search', () async {
      final result = await service.promoteBlocks(['a-1'], 'Found me');
      final rows = await db.rawQuery(
        'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
        ['Found'],
      );
      expect(rows.map((r) => r['block_id']), contains(result.newNoteId));
    });

    test('several blocks keep their order', () async {
      final result = await service.promoteBlocks(['a-3', 'a-1'], 'Mixed');
      expect(await _childIds(result.newNoteId!), [
        (await _childIds(result.newNoteId!)).first,
        'a-1',
        'a-3',
      ]);
    });

    test('the title must be free and not empty', () async {
      expect(
        await _problem(() => service.promoteBlocks(['a-1'], '  ')),
        RefactoringProblem.emptyTitle,
      );
      expect(
        await _problem(() => service.promoteBlocks(['a-1'], 'beta')),
        RefactoringProblem.titleTaken,
      );
      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
    });

    test('undo removes the note and the link', () async {
      final result = await service.promoteBlocks(['a-2'], 'Two');
      final noteId = result.newNoteId!;
      await result.undo();

      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
      expect(await _exists(noteId), isFalse);
      expect(await db.query('links'), isEmpty);
      final fts = await db.rawQuery(
        'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
        ['Two'],
      );
      expect(fts.map((r) => r['block_id']), isNot(contains(noteId)));
    });
  });

  group('splitNote (FR-10.2)', () {
    test('moves the blocks from the cursor on and leaves a link', () async {
      final result = await service.splitNote('a', 'a-3', 'Second half');
      final noteId = result.newNoteId!;

      final children = await _childIds(noteId);
      expect(children.sublist(1), ['a-3', 'a-4']);
      expect(result.blockCount, 2);

      final source = await _childIds('a');
      expect(source.sublist(0, 3), ['a-t', 'a-1', 'a-2']);
      expect(source, hasLength(4));
      expect(await _text(source.last), '[[Second half]]');
    });

    test('cannot split at the title', () async {
      expect(
        await _problem(() => service.splitNote('a', 'a-t', 'Nope')),
        RefactoringProblem.titleBlock,
      );
      expect(
        await _problem(() => service.splitNote('a', 'missing', 'Nope')),
        RefactoringProblem.noBlocks,
      );
    });

    test('undo joins the note back together', () async {
      final result = await service.splitNote('a', 'a-2', 'Rest');
      await result.undo();
      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4']);
      expect(await _exists(result.newNoteId!), isFalse);
    });
  });

  group('mergeNotes (FR-10.3)', () {
    test('appends the blocks and deletes the merged note', () async {
      final result = await service.mergeNotes('b', 'a');

      expect(await _childIds('a'), ['a-t', 'a-1', 'a-2', 'a-3', 'a-4', 'b-1']);
      expect(await _exists('b'), isFalse);
      expect(await _exists('b-t'), isFalse);
      expect(result.blockCount, 1);
    });

    test('links to the merged note now point to the target', () async {
      await _note('c', 'Gamma', []);
      await _block(
        'linker',
        'paragraph',
        'see [[Beta]] and [[beta]] and [[Alpha]]',
        parentId: 'c',
        order: 5,
      );
      await db.insert('links', {
        'id': 'l1',
        'source_block_id': 'linker',
        'target_note_id': 'b',
        'created_at': 1,
      });

      await service.mergeNotes('b', 'a');

      expect(
        await _text('linker'),
        'see [[Alpha]] and [[Alpha]] and [[Alpha]]',
      );
      expect(await _linkTargets('linker'), ['a']);
    });

    test('a note cannot merge into itself, or into a folder', () async {
      expect(
        await _problem(() => service.mergeNotes('a', 'a')),
        RefactoringProblem.sameNote,
      );
      expect(
        await _problem(() => service.mergeNotes('a', 'folder')),
        RefactoringProblem.notANote,
      );
      expect(await _exists('a'), isTrue);
    });

    test('undo brings the note, its title and its links back', () async {
      await _block(
        'linker',
        'paragraph',
        'see [[Beta]]',
        parentId: 'a',
        order: 9,
      );
      await db.insert('links', {
        'id': 'l1',
        'source_block_id': 'linker',
        'target_note_id': 'b',
        'created_at': 1,
      });
      await db.insert('block_tags', {'block_id': 'b-1', 'tag': 'keep'});

      final result = await service.mergeNotes('b', 'a');
      expect(await _text('linker'), 'see [[Alpha]]');
      await result.undo();

      expect(await _exists('b'), isTrue);
      expect(await _text('b'), 'Beta');
      expect(await _childIds('b'), ['b-t', 'b-1']);
      expect(await _text('b-t'), 'Beta');
      expect((await _row('b-t'))['type'], 'heading1');
      expect(await _childIds('a'), [
        'a-t',
        'a-1',
        'a-2',
        'a-3',
        'a-4',
        'linker',
      ]);
      expect(await _text('linker'), 'see [[Beta]]');
      expect(await _linkTargets('linker'), ['b']);
      expect(
        await db.query('block_tags', where: 'block_id = ?', whereArgs: ['b-1']),
        hasLength(1),
      );
    });
  });
}
