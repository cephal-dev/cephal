import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/export/item_export.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir; // app data
  late Directory src; // Markdown files
  late MarkdownImporter importer;

  Future<Database> db() => BlockDatabase.instance.database;

  Future<void> write(String relative, String content) async {
    final f = File(p.join(src.path, relative));
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  Future<String> idOf(String title, String type) async {
    final rows = await (await db()).rawQuery(
      'SELECT b.id FROM block b JOIN block_content c ON c.block_id = b.id '
      'WHERE b.type = ? AND c.content = ?',
      [type, title],
    );
    return rows.single['id'] as String;
  }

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

  /// Folders and notes by title, with each note's blocks (media by file
  /// name: a new import gives them a new id).
  Future<Object> shape([String? parent]) async {
    final rows = await (await db()).rawQuery(
      'SELECT b.id, b.type, c.content FROM block b '
      'JOIN block_content c ON c.block_id = b.id '
      'WHERE b.parent_id ${parent == null ? 'IS NULL' : '= ?'} '
      'ORDER BY c.content, b."order"',
      parent == null ? [] : [parent],
    );
    return [
      for (final r in rows)
        switch (r['type']) {
          'folder' => {
            'folder': r['content'],
            'items': await shape(r['id'] as String),
          },
          'note' => {
            'note': r['content'],
            'blocks': await shape(r['id'] as String),
          },
          'image' || 'document' => {
            r['type'] as String: p.basename(r['content'] as String),
          },
          _ => {r['type'] as String: r['content']},
        },
    ];
  }

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_export_app');
    src = await Directory.systemTemp.createTemp('cephal_export_src');
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
    AttachmentStore.instance = AttachmentStore(dir.path);
    importer = MarkdownImporter(indexMedia: false);
    await db();
    await wipe();

    await write(
      'Recipes/Pasta.md',
      '# Pasta\n\nBoil water #food/italian\n\n![pasta](img/pasta.jpg)\n',
    );
    await write('Recipes/img/pasta.jpg', 'JPG');
    await write(
      'Recipes/Sauces/Pesto.md',
      '# Pesto\n\n- Basil\n- Pine nuts\n\nGoes with [[Pasta]]\n',
    );
    await write('Ideas.md', '# Ideas\n\n> Write it down\n');
    await importer.importPaths([
      p.join(src.path, 'Recipes'),
      p.join(src.path, 'Ideas.md'),
    ]);
  });

  tearDown(() async {
    await BlockDatabase.instance.close();
    await dir.delete(recursive: true);
    await src.delete(recursive: true);
  });

  test('a note without media is one Markdown file', () async {
    final file = await ItemExport.block(
      await db(),
      await idOf('Ideas', 'note'),
    );
    expect(file!.name, 'Ideas.md');
    expect(file.isZip, isFalse);
    expect(file.notes, 1);
    final text = utf8.decode(file.bytes);
    expect(text, startsWith('---\n'));
    expect(text, contains('title: "Ideas"'));
    expect(text, contains('# Ideas\n'));
    expect(text, contains('> Write it down'));
  });

  test('a note with an image is a zip with the image next to it', () async {
    final file = await ItemExport.block(
      await db(),
      await idOf('Pasta', 'note'),
    );
    expect(file!.name, 'Pasta.zip');
    final archive = ZipDecoder().decodeBytes(file.bytes);
    final names = [
      for (final f in archive)
        if (f.isFile) f.name,
    ]..sort();
    expect(names, hasLength(3));
    expect(names, containsAll(['Pasta.md', 'README.txt']));
    final image = names.singleWhere((n) => n.startsWith('attachments/'));
    expect(image, endsWith('/pasta.jpg'));
    final md = utf8.decode(archive.findFile('Pasta.md')!.content as List<int>);
    // The link reaches the image from where the note is.
    expect(md, contains('](${Uri.encodeFull(image)})'));
  });

  test('a folder comes back the same once imported again', () async {
    final before = await shape(await idOf('Recipes', 'folder'));
    final file = await ItemExport.block(
      await db(),
      await idOf('Recipes', 'folder'),
    );
    expect(file!.name, 'Recipes.zip');
    expect(file.notes, 2);

    final out = Directory(p.join(src.path, 'unzipped'))..createSync();
    final archive = ZipDecoder().decodeBytes(file.bytes);
    final names = [
      for (final f in archive)
        if (f.isFile) f.name,
    ];
    expect(names, containsAll(['Recipes/Pasta.md', 'Recipes/Sauces/Pesto.md']));
    for (final f in archive) {
      if (!f.isFile) continue;
      File(p.join(out.path, f.name))
        ..createSync(recursive: true)
        ..writeAsBytesSync(f.content as List<int>);
    }

    await wipe();
    await Directory(p.join(dir.path, 'attachments')).delete(recursive: true);
    final result = await importer.importPaths([p.join(out.path, 'Recipes')]);
    expect(result.notes, 2);
    expect(await shape(await idOf('Recipes', 'folder')), before);

    // The image was found through the relative link and copied in again.
    final media = await (await db()).rawQuery(
      "SELECT c.content FROM block b JOIN block_content c "
      "ON c.block_id = b.id WHERE b.type = 'image'",
    );
    expect(
      File(
        AttachmentStore.instance.resolve(media.single['content'] as String),
      ).readAsStringSync(),
      'JPG',
    );
  });

  test('everything is one zip with every top-level item', () async {
    final file = await ItemExport.workspace(await db());
    expect(file.name, 'Cephal.zip');
    expect(file.notes, 3);
    final names = [
      for (final f in ZipDecoder().decodeBytes(file.bytes))
        if (f.isFile) f.name,
    ];
    expect(
      names,
      containsAll([
        'README.txt',
        'Ideas.md',
        'Recipes/Pasta.md',
        'Recipes/Sauces/Pesto.md',
      ]),
    );
  });

  test('a missing block exports nothing', () async {
    expect(await ItemExport.block(await db(), 'nope'), isNull);
  });
}
