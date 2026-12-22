import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir; // app data
  late Directory src; // where the Markdown files live
  late MarkdownImporter importer;

  Future<Database> db() => BlockDatabase.instance.database;

  Future<void> write(String relative, String content) async {
    final f = File(p.join(src.path, relative));
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  Future<void> writeBytes(String relative, String content) =>
      write(relative, content);

  Future<void> wipe() async {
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
  }

  /// The workspace as nested maps: folders and notes by title, with each
  /// note's blocks as `type: text`. Media show their file name only (the
  /// reference holds a fresh id on every import).
  Future<Object> shape([String? parent]) async {
    final d = await db();
    final rows = await d.rawQuery(
      'SELECT b.id, b.type, c.content FROM block b '
      'JOIN block_content c ON c.block_id = b.id '
      'WHERE b.parent_id ${parent == null ? 'IS NULL' : '= ?'} '
      'ORDER BY b."order"',
      parent == null ? [] : [parent],
    );
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final type = r['type'] as String;
      final content = r['content'] as String;
      if (type == 'folder') {
        out.add({'folder': content, 'items': await shape(r['id'] as String)});
      } else if (type == 'note') {
        out.add({'note': content, 'blocks': await shape(r['id'] as String)});
      } else {
        final media = type == 'image' || type == 'document';
        out.add({type: media ? p.basename(content) : content});
      }
    }
    return out;
  }

  Future<List<Map<String, Object?>>> rows(
    String sql, [
    List<Object?>? args,
  ]) async => (await db()).rawQuery(sql, args);

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_import_app');
    src = await Directory.systemTemp.createTemp('cephal_import_src');
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
    AttachmentStore.instance = AttachmentStore(dir.path);
    importer = MarkdownImporter(indexMedia: false);
    await db();
    await wipe();
  });

  tearDown(() async {
    await BlockDatabase.instance.close();
    await dir.delete(recursive: true);
    await src.delete(recursive: true);
  });

  group('one file', () {
    test('becomes a note: title block first, then the blocks in order', () async {
      await write(
        'Plan.md',
        '# Plan\n\nIntro line\n\n## Steps\n- one\n- two\n\n1. first\n\n> wise\n\n```\ncode here\n```\n\nhttps://example.com\n',
      );
      final r = await importer.importPaths([p.join(src.path, 'Plan.md')]);

      expect(r.notes, 1);
      expect(r.folders, 0);
      expect(await shape(), [
        {
          'note': 'Plan',
          'blocks': [
            {'heading1': 'Plan'},
            {'paragraph': 'Intro line'},
            {'heading2': 'Steps'},
            {'listItem': 'one'},
            {'listItem': 'two'},
            {'numberedItem': 'first'},
            {'quote': 'wise'},
            {'code': 'code here'},
            {'webbookmark': 'https://example.com'},
          ],
        },
      ]);
      expect(r.firstNoteId, isNotNull);
    });

    test('a file without a title takes its file name', () async {
      await write('Grocery list.md', 'milk\neggs\n');
      await importer.importPaths([p.join(src.path, 'Grocery list.md')]);
      expect(await shape(), [
        {
          'note': 'Grocery list',
          'blocks': [
            {'heading1': 'Grocery list'},
            {'paragraph': 'milk'},
            {'paragraph': 'eggs'},
          ],
        },
      ]);
    });

    test('front matter gives the title, the dates and the tags', () async {
      await write(
        'x.md',
        '---\nid: old-id\ntitle: "Real: title"\ncreated: 2026-03-02T09:14:00.000Z\n'
            'updated: 2026-11-05T18:00:00.000Z\ntags: [project/cephal, idea]\n---\n'
            '# Real: title\nBody #idea\n',
      );
      await importer.importPaths([p.join(src.path, 'x.md')]);

      final note =
          (await rows("SELECT b.* FROM block b WHERE b.type = 'note'")).single;
      expect(note['id'], isNot('old-id')); // ids are never reused
      expect(
        note['created_at'],
        DateTime.utc(2026, 3, 2, 9, 14).millisecondsSinceEpoch,
      );
      expect(
        note['updated_at'],
        DateTime.utc(2026, 11, 5, 18).millisecondsSinceEpoch,
      );
      expect(await shape(), [
        {
          'note': 'Real: title',
          'blocks': [
            {'heading1': 'Real: title'},
            {'paragraph': 'Body #idea'},
            {'paragraph': '#project/cephal'},
          ],
        },
      ]);
      final tags = await rows(
        'SELECT DISTINCT tag FROM block_tags ORDER BY tag',
      );
      expect(tags.map((r) => r['tag']), ['idea', 'project/cephal']);
    });

    test(
      'is searchable and its tags, links and references are indexed',
      () async {
        await write(
          'A.md',
          '# A\nsee [[B]] and #topic\n```\n#nottag [[nolink]]\n```\n',
        );
        await write('B.md', '# B\nHello unique-word\n');
        // A links to B, which is imported after it.
        await importer.importPaths([
          p.join(src.path, 'A.md'),
          p.join(src.path, 'B.md'),
        ]);

        final tags = await rows('SELECT tag FROM block_tags');
        expect(tags.map((r) => r['tag']), ['topic']);
        final links = await rows(
          'SELECT s.content AS src, t.content AS target FROM links l '
          'JOIN block_content s ON s.block_id = l.source_block_id '
          'JOIN block_content t ON t.block_id = l.target_note_id',
        );
        expect(links, [
          {'src': 'see [[B]] and #topic', 'target': 'B'},
        ]);
        final hits = await rows(
          "SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH 'unique'",
        );
        expect(hits, hasLength(1));
      },
    );

    test('a title already used gets a (2)', () async {
      await write('one/Note.md', '# Same\nfirst');
      await write('two/Note.md', '# Same\nsecond');
      await importer.importPaths([
        p.join(src.path, 'one/Note.md'),
        p.join(src.path, 'two/Note.md'),
      ]);
      final titles = await rows(
        "SELECT c.content AS t FROM block b JOIN block_content c ON c.block_id = b.id WHERE b.type = 'note' ORDER BY b.\"order\"",
      );
      expect(titles.map((r) => r['t']), ['Same', 'Same (2)']);
    });

    test('lands in the folder asked for, after what is already there', () async {
      await write('Dest/first.md', '# First');
      await importer.importPaths([p.join(src.path, 'Dest')]);
      final folder =
          (await rows("SELECT id FROM block WHERE type='folder'")).single['id']
              as String;
      await write('M.md', '# M');
      await write('O.md', '# O');
      await importer.importPaths([p.join(src.path, 'M.md')], parentId: folder);
      await importer.importPaths([p.join(src.path, 'O.md')], parentId: folder);
      final kids = await rows(
        "SELECT c.content AS t FROM block b JOIN block_content c ON c.block_id = b.id WHERE b.parent_id = ? AND b.type = 'note' ORDER BY b.\"order\"",
        [folder],
      );
      expect(kids.map((r) => r['t']), ['First', 'M', 'O']);
    });
  });

  group('media', () {
    test('relative images and PDFs are copied into the app', () async {
      await write(
        'notes/Trip.md',
        '# Trip\n![view](pics/lake%20view.png)\n[guide](guide.pdf)\n',
      );
      await writeBytes('notes/pics/lake view.png', 'PNGDATA');
      await writeBytes('notes/guide.pdf', 'PDFDATA');
      await importer.importPaths([p.join(src.path, 'notes/Trip.md')]);

      final media = await rows(
        "SELECT b.type, c.content FROM block b JOIN block_content c ON c.block_id = b.id WHERE b.type IN ('image','document') ORDER BY b.type",
      );
      expect(media.map((r) => r['type']), ['document', 'image']);
      for (final m in media) {
        final ref = m['content'] as String;
        expect(AttachmentStore.isManaged(ref), true);
        expect(File(AttachmentStore.instance.resolve(ref)).existsSync(), true);
      }
      expect(
        File(
          AttachmentStore.instance.resolve(media.last['content'] as String),
        ).readAsStringSync(),
        'PNGDATA',
      );
    });

    test('a missing or remote file stays as a line of text', () async {
      await write(
        'T.md',
        '# T\n![gone](nowhere.png)\n![web](https://x.org/a.png)\n',
      );
      await importer.importPaths([p.join(src.path, 'T.md')]);
      expect(await shape(), [
        {
          'note': 'T',
          'blocks': [
            {'heading1': 'T'},
            {'paragraph': '![gone](nowhere.png)'},
            {'paragraph': '![web](https://x.org/a.png)'},
          ],
        },
      ]);
    });
  });

  group('folders', () {
    test('become folders, recursively, in name order', () async {
      await write('Vault/Work/Projects/Sprint.md', '# Sprint\nplan');
      await write('Vault/Work/Meeting.md', '# Meeting\nnotes');
      await write('Vault/Home.md', '# Home');
      await write('Vault/Readme.txt', 'not markdown');
      await write('Vault/.obsidian/config.md', '# hidden');
      await write('Vault/assets/logo.png', 'img');
      await write('Vault/Empty/.keep', '');

      final r = await importer.importPaths([p.join(src.path, 'Vault')]);

      expect(r.folders, 3); // Vault, Work, Projects
      expect(r.notes, 3);
      expect(await shape(), [
        {
          'folder': 'Vault',
          'items': [
            {
              'note': 'Home',
              'blocks': [
                {'heading1': 'Home'},
              ],
            },
            {
              'folder': 'Work',
              'items': [
                {
                  'note': 'Meeting',
                  'blocks': [
                    {'heading1': 'Meeting'},
                    {'paragraph': 'notes'},
                  ],
                },
                {
                  'folder': 'Projects',
                  'items': [
                    {
                      'note': 'Sprint',
                      'blocks': [
                        {'heading1': 'Sprint'},
                        {'paragraph': 'plan'},
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ]);
    });

    test('something that is not Markdown is counted, not imported', () async {
      await write('a.txt', 'x');
      await write('pics/p.png', 'x');
      final r = await importer.importPaths([
        p.join(src.path, 'a.txt'),
        p.join(src.path, 'pics'),
        p.join(src.path, 'missing.md'),
      ]);
      expect(r.notes + r.folders, 0);
      expect(r.skipped, 3);
      expect(await shape(), isEmpty);
    });
  });

  test('a backup archive comes back as the same notes', () async {
    // A small workspace written as Markdown, imported, exported as a backup
    // archive, its notes/ folder imported again after wiping everything.
    await write(
      'Work/Sprint 12.md',
      '# Sprint 12\n\n## Goals\n\n- Ship it #work/sprint\n- Test it\n\n1. Code\n2. Review\n\n> Done is better than perfect\n',
    );
    await write(
      'Work/Meeting.md',
      '# Meeting\n\nTalked about [[Sprint 12]]\n\n```\nx = 1\n```\n',
    );
    await write(
      'Recipes/Pasta.md',
      '# Pasta\n\nBoil water #food/italian\n\n![pasta](img/pasta.jpg)\n',
    );
    await write('Recipes/img/pasta.jpg', 'JPG');
    await write('Ideas.md', '# Ideas\n\nhttps://example.com\n');
    await importer.importPaths([
      p.join(src.path, 'Work'),
      p.join(src.path, 'Recipes'),
      p.join(src.path, 'Ideas.md'),
    ]);
    final original = await shape();
    final tagsBefore = await rows('SELECT tag FROM block_tags ORDER BY tag');
    expect(await rows('SELECT * FROM links'), hasLength(1));

    final zip = p.join(dir.path, 'backup.zip');
    await BackupService(baseDir: dir.path).create(zip);

    // Unpack only the readable part, as a user would.
    final out = Directory(p.join(src.path, 'unzipped'))..createSync();
    final archive = ZipDecoder().decodeBytes(File(zip).readAsBytesSync());
    for (final f in archive) {
      if (!f.isFile ||
          !(f.name.startsWith('notes/') || f.name.startsWith('attachments/')))
        continue;
      File(p.join(out.path, f.name))
        ..createSync(recursive: true)
        ..writeAsBytesSync(f.content as List<int>);
    }
    await wipe();
    await Directory(p.join(dir.path, 'attachments')).delete(recursive: true);
    expect(await shape(), isEmpty);

    final notes = p.join(out.path, 'notes');
    final top = [for (final e in Directory(notes).listSync()) e.path]..sort();
    final r = await importer.importPaths(top);

    expect(r.notes, 4);
    // Folders and notes come back by name; the order among siblings is the
    // alphabetical order of the files, so compare as sets of the same names.
    List<Object?> sorted(Object? shape) => [
      for (final e
          in (shape as List)..sort(
            (a, b) => '${(a as Map).values.first}'.compareTo(
              '${(b as Map).values.first}',
            ),
          ))
        e is Map && e.containsKey('items')
            ? {'folder': e['folder'], 'items': sorted(e['items'])}
            : e,
    ];
    expect(sorted(await shape()), sorted(original));
    expect(await rows('SELECT tag FROM block_tags ORDER BY tag'), tagsBefore);
    expect(await rows('SELECT * FROM links'), hasLength(1));
    final media = await rows(
      "SELECT c.content FROM block b JOIN block_content c ON c.block_id = b.id WHERE b.type = 'image'",
    );
    expect(
      File(
        AttachmentStore.instance.resolve(media.single['content'] as String),
      ).readAsStringSync(),
      'JPG',
    );
  });
}
