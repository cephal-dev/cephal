import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/export/cephal_tree.dart';
import 'package:Cephal/services/export/markdown_files.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late BackupService service;

  Future<Database> db() => BlockDatabase.instance.database;

  Future<void> block(
    String id,
    String type,
    String content, {
    String? parent,
    double order = 1,
  }) async {
    final d = await db();
    await d.insert('block', {
      'id': id,
      'parent_id': parent,
      'type': type,
      'order': order,
      'created_at': DateTime.utc(2026, 3, 2, 9, 14).millisecondsSinceEpoch,
      'updated_at': DateTime.utc(2026, 11, 5, 18).millisecondsSinceEpoch,
    });
    await d.insert('block_content', {
      'id': 'c-$id',
      'block_id': id,
      'content': content,
      'created_at': 1,
      'updated_at': 1,
    });
    // A media block is searched by its extracted text, never its file name.
    await SearchIndex.set(d, id, type == 'image' ? 'scanned words' : content);
  }

  /// Folder "Projects" > two notes whose titles collide as file names, a
  /// bookmark, an image; a note at the root; tags, a link and a reference.
  Future<void> seed() async {
    final d = await db();
    for (final t in ['block_content', 'block', 'block_content_fts']) {
      await d.delete(t);
    }
    await block('f1', 'folder', 'Projects');
    await block('n1', 'note', 'Cephal: plan', parent: 'f1', order: 1);
    await block('n1t', 'heading1', 'Cephal: plan', parent: 'n1', order: 1);
    await block(
      'n1a',
      'paragraph',
      'Idea #idea/big see [[Other]] and ((n2a))',
      parent: 'n1',
      order: 2,
    );
    await block(
      'n1i',
      'image',
      'attachments/a1/pic one.png',
      parent: 'n1',
      order: 3,
    );
    await block('n1q', 'quote', 'Said "hi": yes', parent: 'n1', order: 4);
    await block('n1c', 'code', '#notatag [[nope]]', parent: 'n1', order: 5);
    // Same file name once sanitised: "Cephal_ plan".
    await block('n3-aaaa-bbbb', 'note', 'Cephal_ plan', parent: 'f1', order: 2);
    await block(
      'bm1',
      'webbookmark',
      'https://www.example.com/x',
      parent: 'f1',
      order: 3,
    );
    await block('n2', 'note', 'Other', order: 2);
    await block('n2t', 'heading1', 'Other', parent: 'n2', order: 1);
    await block('n2a', 'paragraph', 'Quoted text', parent: 'n2', order: 2);

    await d.insert('block_tags', {'block_id': 'n1a', 'tag': 'idea/big'});
    await d.insert('links', {
      'id': 'l1',
      'source_block_id': 'n1a',
      'target_note_id': 'n2',
      'created_at': 1,
    });
    await d.insert('block_references', {
      'source_block_id': 'n1a',
      'target_block_id': 'n2a',
    });
    await d.insert('block_property', {
      'id': 'p1',
      'block_id': 'n1i',
      'key': 'extracted_text',
      'value': 'scanned words',
      'created_at': 1,
      'updated_at': 1,
    });
  }

  Future<Archive> open(String zip) async =>
      ZipDecoder().decodeBytes(File(zip).readAsBytesSync());

  String text(Archive a, String name) =>
      utf8.decode(a.findFile(name)!.content as List<int>);

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_hybrid');
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
    service = BackupService(baseDir: dir.path);
    await db();
    await seed();
    final f = File(p.join(dir.path, 'attachments/a1/pic one.png'));
    await f.parent.create(recursive: true);
    await f.writeAsString('IMG');
  });

  tearDown(() async {
    await BlockDatabase.instance.close();
    await dir.delete(recursive: true);
  });

  group('the archive', () {
    test(
      'holds README, manifest v2, database, JSON, notes and files',
      () async {
        final zip = p.join(dir.path, 'b.zip');
        await service.create(zip);
        final a = await open(zip);

        expect(
          a.map((f) => f.name),
          containsAll([
            'README.txt',
            'manifest.json',
            'pkm_database.db',
            'cephal.json',
            'attachments/a1/pic one.png',
            'notes/Projects/Cephal_ plan.md',
            'notes/Other.md',
          ]),
        );
        expect(
          jsonDecode(text(a, 'manifest.json'))['formatVersion'],
          BackupService.formatVersion,
        );
        expect(text(a, 'README.txt'), contains('cephal.json'));
      },
    );

    test('the JSON is the nested tree with everything in it', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final json =
          jsonDecode(text(await open(zip), 'cephal.json'))
              as Map<String, dynamic>;

      expect(json['format'], 'cephal-tree');
      final roots = json['blocks'] as List;
      expect(roots.map((b) => b['id']), ['f1', 'n2']);

      final folder = roots.first as Map<String, dynamic>;
      expect(folder['type'], 'folder');
      final note = (folder['children'] as List).first as Map<String, dynamic>;
      expect(note['id'], 'n1');
      expect(note['createdAt'], '2026-03-02T09:14:00.000Z');
      final children = note['children'] as List;
      expect(children.map((c) => c['id']), ['n1t', 'n1a', 'n1i', 'n1q', 'n1c']);
      final paragraph = children[1] as Map<String, dynamic>;
      expect(paragraph['tags'], ['idea/big']);
      expect(paragraph['links'], ['n2']);
      expect(paragraph['references'], ['n2a']);
      expect(children[2]['properties'], {'extracted_text': 'scanned words'});
    });
  });

  group('the Markdown files', () {
    test('start with a YAML front matter', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final md = text(await open(zip), 'notes/Projects/Cephal_ plan.md');

      final lines = md.split('\n');
      expect(lines.first, '---');
      expect(lines, contains('id: n1'));
      expect(lines, contains('type: note'));
      expect(lines, contains('title: "Cephal: plan"'));
      expect(lines, contains('created: 2026-03-02T09:14:00.000Z'));
      expect(lines, contains('updated: 2026-11-05T18:00:00.000Z'));
      expect(lines, contains('tags: ["idea/big"]'));
      expect(lines.indexOf('---', 1), greaterThan(0));
    });

    test(
      'keep links and tags as typed, quote references, point to files',
      () async {
        final zip = p.join(dir.path, 'b.zip');
        await service.create(zip);
        final md = text(await open(zip), 'notes/Projects/Cephal_ plan.md');

        expect(md, contains('# Cephal: plan'));
        expect(md, contains('Idea #idea/big see [[Other]] and Quoted text'));
        // notes/Projects/x.md → ../../attachments/...
        expect(
          md,
          contains('![pic one.png](../../attachments/a1/pic%20one.png)'),
        );
        expect(md, contains('> Said "hi": yes'));
        expect(md, contains('```\n#notatag [[nope]]\n```'));
        // The code block is not read for tags.
        expect(md, contains('tags: ["idea/big"]'));
        expect(md, isNot(contains('notatag"')));
      },
    );

    test('a note at the root reaches attachments with one ../', () async {
      final d = await db();
      await block(
        'n2i',
        'image',
        'attachments/a2/p.png',
        parent: 'n2',
        order: 3,
      );
      await d.update(
        'block',
        {'type': 'image'},
        where: 'id = ?',
        whereArgs: ['n2i'],
      );
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      expect(
        text(await open(zip), 'notes/Other.md'),
        contains('![p.png](../attachments/a2/p.png)'),
      );
    });

    test('titles that collide as file names get a short id', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final names = (await open(zip)).map((f) => f.name).toList();
      expect(names, contains('notes/Projects/Cephal_ plan.md'));
      expect(names, contains('notes/Projects/Cephal_ plan-n3aaaabb.md'));
    });

    test('a bookmark becomes a small file', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final a = await open(zip);
      final name = a
          .map((f) => f.name)
          .firstWhere((n) => n.contains('example.com'));
      expect(name, 'notes/Projects/example.com-bm100000.md');
      expect(text(a, name), contains('<https://www.example.com/x>'));
    });

    test('accented and emoji names survive the zip', () async {
      final d = await db();
      await block('n9', 'note', 'Été à Paris 🌍', order: 9);
      await block('n9t', 'heading1', 'Été à Paris 🌍', parent: 'n9');
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final a = await open(zip);
      expect(a.findFile('notes/Été à Paris 🌍.md'), isNotNull);
      expect(
        text(a, 'notes/Été à Paris 🌍.md'),
        contains('title: "Été à Paris 🌍"'),
      );
      expect(d.isOpen, true);
    });

    test('file names are safe on every system', () {
      String s(String t) => MarkdownFiles.sanitizeName(t, fallback: 'X');
      expect(s('a/b\\c:d*e?f"g<h>i|j'), 'a_b_c_d_e_f_g_h_i_j');
      expect(s('  ..hidden.  '), 'hidden');
      expect(s(''), 'X');
      expect(s('...'), 'X');
      expect(s('CON'), '_CON');
      expect(s('a' * 300).length, 100);
    });
  });

  group('restore from the JSON', () {
    /// Rewrites the archive with the database replaced by garbage.
    Future<String> withBrokenDatabase(String zip) async {
      final a = await open(zip);
      final out = Archive();
      for (final f in a) {
        out.addFile(
          f.name == 'pkm_database.db'
              ? ArchiveFile.string('pkm_database.db', 'garbage')
              : ArchiveFile.bytes(f.name, f.content as List<int>),
        );
      }
      final path = p.join(dir.path, 'broken.zip');
      File(path).writeAsBytesSync(ZipEncoder().encode(out));
      return path;
    }

    Future<void> expectSeeded() async {
      final d = await db();
      final blocks = await d.query('block', orderBy: 'id');
      expect(blocks.length, 12);
      final n1 =
          (await d.query('block', where: 'id = ?', whereArgs: ['n1'])).single;
      expect(n1['parent_id'], 'f1');
      expect(n1['type'], 'note');
      expect(
        n1['created_at'],
        DateTime.utc(2026, 3, 2, 9, 14).millisecondsSinceEpoch,
      );
      expect(n1['order'], 1.0);
      expect(
        (await d.query(
          'block_content',
          where: 'block_id = ?',
          whereArgs: ['n1a'],
        )).single['content'],
        'Idea #idea/big see [[Other]] and ((n2a))',
      );
      expect(await d.query('block_tags'), [
        {'block_id': 'n1a', 'tag': 'idea/big'},
      ]);
      final links = await d.query('links');
      expect(links.single['source_block_id'], 'n1a');
      expect(links.single['target_note_id'], 'n2');
      expect(await d.query('block_references'), [
        {'source_block_id': 'n1a', 'target_block_id': 'n2a'},
      ]);
      expect(
        (await d.query('block_property')).single['value'],
        'scanned words',
      );
      // Searchable again: a text block by its words, an image by its OCR text.
      Future<List<Object?>> search(String q) async => [
        for (final r in await d.rawQuery(
          'SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?',
          [q],
        ))
          r['block_id'],
      ];
      expect(await search('Quoted'), ['n2a']);
      expect(await search('scanned'), ['n1i']);
      expect(await search('pic'), isEmpty);
    }

    test(
      'rebuilds an identical workspace when the database is damaged',
      () async {
        final zip = p.join(dir.path, 'b.zip');
        await service.create(zip);
        final broken = await withBrokenDatabase(zip);

        // Change things so we can see the restore did something.
        await (await db()).delete('block');

        final source = await service.restore(broken);

        expect(source, RestoreSource.tree);
        await expectSeeded();
        expect(
          File(
            p.join(dir.path, 'attachments/a1/pic one.png'),
          ).readAsStringSync(),
          'IMG',
        );
      },
    );

    test('an intact database is used first', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      expect(await service.restore(zip), RestoreSource.database);
      await expectSeeded();
    });

    test('works with no database entry at all', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final out = Archive();
      for (final f in await open(zip)) {
        if (f.name == 'pkm_database.db') continue;
        out.addFile(ArchiveFile.bytes(f.name, f.content as List<int>));
      }
      final path = p.join(dir.path, 'nodb.zip');
      File(path).writeAsBytesSync(ZipEncoder().encode(out));

      expect(await service.restore(path), RestoreSource.tree);
      await expectSeeded();
    });

    test(
      'a damaged database and a bad JSON is refused, nothing changes',
      () async {
        final zip = p.join(dir.path, 'b.zip');
        await service.create(zip);
        final out = Archive();
        for (final f in await open(zip)) {
          out.addFile(switch (f.name) {
            'pkm_database.db' => ArchiveFile.string(f.name, 'garbage'),
            'cephal.json' => ArchiveFile.string(f.name, '{"format": "nope"}'),
            _ => ArchiveFile.bytes(f.name, f.content as List<int>),
          });
        }
        final path = p.join(dir.path, 'bad.zip');
        File(path).writeAsBytesSync(ZipEncoder().encode(out));

        await expectLater(
          service.restore(path),
          throwsA(isA<BackupException>()),
        );
        await expectSeeded();
      },
    );

    test('a version 1 archive (database only) still restores', () async {
      final zip = p.join(dir.path, 'b.zip');
      await service.create(zip);
      final out = Archive();
      for (final f in await open(zip)) {
        if (f.name == 'manifest.json') {
          out.addFile(
            ArchiveFile.string(
              f.name,
              jsonEncode({
                'format': 'cephal-backup',
                'formatVersion': 1,
                'dbVersion': BlockDatabase.schemaVersion,
              }),
            ),
          );
        } else if (f.name == 'pkm_database.db' ||
            f.name.startsWith('attachments/')) {
          out.addFile(ArchiveFile.bytes(f.name, f.content as List<int>));
        }
      }
      final path = p.join(dir.path, 'v1.zip');
      File(path).writeAsBytesSync(ZipEncoder().encode(out));

      expect(await service.restore(path), RestoreSource.database);
      await expectSeeded();
    });

    test('an archive from a newer format is refused', () async {
      final path = p.join(dir.path, 'v9.zip');
      File(path).writeAsBytesSync(
        ZipEncoder().encode(
          Archive()
            ..addFile(
              ArchiveFile.string(
                'manifest.json',
                jsonEncode({
                  'format': 'cephal-backup',
                  'formatVersion': 99,
                  'dbVersion': BlockDatabase.schemaVersion,
                }),
              ),
            )
            ..addFile(ArchiveFile.string('cephal.json', '{}')),
        ),
      );
      await expectLater(
        service.restore(path),
        throwsA(
          isA<BackupException>().having(
            (e) => e.kind,
            'kind',
            BackupErrorKind.tooNew,
          ),
        ),
      );
    });
  });

  group('a realistic workspace', () {
    final scratch = Platform.environment['CEPHAL_DUMP_DIR'];

    // (id, type, text) of the blocks of a note; the first is the title.
    Future<void> note(
      String id,
      String title,
      String? parent,
      double order,
      List<(String, String)> blocks,
    ) async {
      await block(id, 'note', title, parent: parent, order: order);
      await block('$id-t', 'heading1', title, parent: id, order: 1);
      var i = 2.0;
      for (final (type, text) in blocks) {
        await block('$id-${i.toInt()}', type, text, parent: id, order: i++);
      }
    }

    Future<void> index(String blockId, {List<String> tags = const []}) async {
      final d = await db();
      for (final t in tags) {
        await d.insert('block_tags', {'block_id': blockId, 'tag': t});
      }
    }

    Future<void> workspace() async {
      final d = await db();
      for (final t in ['block_content', 'block', 'block_content_fts']) {
        await d.delete(t);
      }
      await d.delete('block_tags');
      await d.delete('links');
      await d.delete('block_references');
      await d.delete('block_property');

      await block('work', 'folder', 'Work', order: 1);
      await block('proj', 'folder', 'Projects', parent: 'work', order: 1);
      await block('perso', 'folder', 'Personal', order: 2);
      await block('cook', 'folder', 'Recipes', parent: 'perso', order: 1);
      await block('inbox', 'folder', 'Inbox', order: 3);

      await note('sprint', 'Sprint 12', 'proj', 1, [
        ('heading2', 'Goals'),
        ('listItem', 'Ship the backup #work/sprint'),
        ('listItem', 'Fix the slash menu'),
        ('heading2', 'Steps'),
        ('numberedItem', 'Write the code'),
        ('numberedItem', 'Review it'),
        ('quote', 'Done is better than perfect'),
      ]);
      await note('meet', 'Meeting 2026-11-04', 'work', 2, [
        ('paragraph', 'Talked about [[Sprint 12]] and the roadmap.'),
        ('paragraph', 'Action: ((sprint-3))'),
      ]);
      await note('pasta', 'Pasta', 'cook', 1, [
        ('paragraph', 'Boil water. Add salt. #food/italian'),
        ('code', 'water: 1L\nsalt: 10g'),
        ('image', 'attachments/img1/pasta photo.jpg'),
      ]);
      await note('ideas', 'Ideas', null, 4, [
        ('paragraph', 'Read about CRDTs #idea'),
        ('document', 'attachments/doc1/crdt-paper.pdf'),
      ]);
      await block(
        'bm',
        'webbookmark',
        'https://www.sqlite.org/',
        parent: 'inbox',
        order: 1,
      );
      await note('quick', 'Untitled', 'inbox', 2, []);

      await index('sprint-3', tags: ['work/sprint']);
      await index('pasta-2', tags: ['food/italian']);
      await index('ideas-2', tags: ['idea']);
      await d.insert('links', {
        'id': 'lk',
        'source_block_id': 'meet-2',
        'target_note_id': 'sprint',
        'created_at': 1,
      });
      await d.insert('block_references', {
        'source_block_id': 'meet-3',
        'target_block_id': 'sprint-3',
      });
      await d.insert('block_property', {
        'id': 'pr',
        'block_id': 'pasta-4',
        'key': 'extracted_text',
        'value': 'boil salt water',
        'created_at': 1,
        'updated_at': 1,
      });
      await d.update(
        'block_content_fts',
        {'content': 'boil salt water'},
        where: 'block_id = ?',
        whereArgs: ['pasta-4'],
      );

      for (final f in ['img1/pasta photo.jpg', 'doc1/crdt-paper.pdf']) {
        final file = File(p.join(dir.path, 'attachments', f));
        await file.parent.create(recursive: true);
        await file.writeAsString('FILE:$f');
      }
    }

    Future<Map<String, dynamic>> tree() async {
      final d = await db();
      final json = CephalTree.toJson(
        await WorkspaceSnapshot.read(d),
        now: DateTime.utc(2026),
      );
      return jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
    }

    Future<Object?> fts(String q) async => [
      for (final r in await (await db()).rawQuery(
        'SELECT block_id FROM block_content_fts '
        'WHERE block_content_fts MATCH ? ORDER BY block_id',
        [q],
      ))
        r['block_id'],
    ];

    Future<void> deleteEverything() async {
      final d = await db();
      for (final t in [
        'block_content_fts',
        'block_tags',
        'links',
        'block_references',
        'block_property',
        'block_content',
        'block',
      ]) {
        await d.delete(t);
      }
      await Directory(p.join(dir.path, 'attachments')).delete(recursive: true);
    }

    for (final viaJson in [false, true]) {
      test(
        'export, delete everything, import: the notes come back as they were '
        '(${viaJson ? 'from cephal.json' : 'from the database'})',
        () async {
          await workspace();
          final before = await tree();
          final searchBefore = [
            await fts('Goals'),
            await fts('boil'),
            await fts('CRDTs'),
          ];
          expect(searchBefore.every((r) => (r as List).isNotEmpty), true);

          var zip = p.join(dir.path, 'out', 'full.zip');
          await service.create(zip);
          if (viaJson) {
            final broken = Archive();
            for (final f in await open(zip)) {
              broken.addFile(
                f.name == 'pkm_database.db'
                    ? ArchiveFile.string(f.name, 'garbage')
                    : ArchiveFile.bytes(f.name, f.content as List<int>),
              );
            }
            zip = p.join(dir.path, 'out', 'broken.zip');
            File(zip).writeAsBytesSync(ZipEncoder().encode(broken));
          }

          await deleteEverything();
          expect((await tree())['blocks'], isEmpty);

          final source = await service.restore(zip);

          expect(source, viaJson ? RestoreSource.tree : RestoreSource.database);
          expect(await tree(), before);
          expect([
            await fts('Goals'),
            await fts('boil'),
            await fts('CRDTs'),
          ], searchBefore);
          final d = await db();
          expect(await d.query('block_tags', orderBy: 'tag'), hasLength(3));
          expect(await d.query('links'), hasLength(1));
          expect(await d.query('block_references'), hasLength(1));
          expect(
            File(
              p.join(dir.path, 'attachments/img1/pasta photo.jpg'),
            ).readAsStringSync(),
            'FILE:img1/pasta photo.jpg',
          );
          expect(
            File(
              p.join(dir.path, 'attachments/doc1/crdt-paper.pdf'),
            ).readAsStringSync(),
            'FILE:doc1/crdt-paper.pdf',
          );
        },
      );
    }

    test('the Markdown files are readable and well formed', () async {
      await workspace();
      final zip = p.join(dir.path, 'full.zip');
      await service.create(zip);
      final a = await open(zip);
      final md = {
        for (final f in a)
          if (f.name.startsWith('notes/')) f.name: text(a, f.name),
      };

      expect(
        md.keys.toList()..sort(),
        [
          'notes/Ideas.md',
          'notes/Inbox/Untitled.md',
          'notes/Inbox/sqlite.org-bm100000.md'.replaceAll(
            'bm100000',
            'bm000000',
          ),
          'notes/Personal/Recipes/Pasta.md',
          'notes/Work/Meeting 2026-11-04.md',
          'notes/Work/Projects/Sprint 12.md',
        ]..sort(),
      );

      expect(
        md['notes/Work/Projects/Sprint 12.md'],
        '---\n'
        'id: sprint\n'
        'type: note\n'
        'title: "Sprint 12"\n'
        'created: 2026-03-02T09:14:00.000Z\n'
        'updated: 2026-11-05T18:00:00.000Z\n'
        'tags: ["work/sprint"]\n'
        '---\n'
        '# Sprint 12\n'
        '\n'
        '## Goals\n'
        '\n'
        '- Ship the backup #work/sprint\n'
        '- Fix the slash menu\n'
        '\n'
        '## Steps\n'
        '\n'
        '1. Write the code\n'
        '2. Review it\n'
        '\n'
        '> Done is better than perfect\n',
      );

      expect(
        md['notes/Work/Meeting 2026-11-04.md'],
        contains(
          '# Meeting 2026-11-04\n\n'
          'Talked about [[Sprint 12]] and the roadmap.\n\n'
          'Action: Ship the backup #work/sprint\n',
        ),
      );

      expect(
        md['notes/Personal/Recipes/Pasta.md'],
        contains(
          '# Pasta\n\n'
          'Boil water. Add salt. #food/italian\n\n'
          '```\nwater: 1L\nsalt: 10g\n```\n\n'
          '![pasta photo.jpg](../../../attachments/img1/pasta%20photo.jpg)\n',
        ),
      );
      expect(
        md['notes/Ideas.md'],
        contains('[crdt-paper.pdf](../attachments/doc1/crdt-paper.pdf)'),
      );
      // An empty note is still a valid file.
      expect(md['notes/Inbox/Untitled.md'], startsWith('---\nid: quick\n'));

      // Every file: front matter first, closed, no stray blank line first.
      for (final entry in md.entries) {
        final lines = entry.value.split('\n');
        expect(lines.first, '---', reason: entry.key);
        expect(lines.indexOf('---', 1), greaterThan(1), reason: entry.key);
        expect(entry.value.endsWith('\n'), true, reason: entry.key);
        expect(entry.value, isNot(contains('\n\n\n')), reason: entry.key);
      }

      if (scratch != null) {
        final out = Directory(scratch)..createSync(recursive: true);
        for (final f in a) {
          if (f.isFile &&
              !f.name.startsWith('attachments/') &&
              f.name != 'pkm_database.db') {
            File(p.join(out.path, f.name))
              ..createSync(recursive: true)
              ..writeAsBytesSync(f.content as List<int>);
          }
        }
      }
    });
  });
}
