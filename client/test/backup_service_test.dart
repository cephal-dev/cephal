import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/auto_backup_service.dart';
import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late BackupService service;

  Future<Database> db() => BlockDatabase.instance.database;

  Future<void> addNote(String id, String title) async {
    final d = await db();
    await d.insert('block', {
      'id': id,
      'type': 'note',
      'order': 1.0,
      'created_at': 1,
      'updated_at': 1,
    });
    await d.insert('block_content', {
      'id': 'c-$id',
      'block_id': id,
      'content': title,
      'created_at': 1,
      'updated_at': 1,
    });
  }

  Future<List<String>> titles() async => [
    for (final r in await (await db()).query(
      'block_content',
      orderBy: 'content',
    ))
      r['content'] as String,
  ];

  Future<void> writeAttachment(String ref, String body) async {
    final f = File(p.join(dir.path, ref));
    await f.parent.create(recursive: true);
    await f.writeAsString(body);
  }

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_backup');
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
    service = BackupService(baseDir: dir.path);
    // Create the (sample-seeded) database, then start from known content.
    final d = await db();
    await d.delete('block_content');
    await d.delete('block');
  });

  tearDown(() async {
    await BlockDatabase.instance.close();
    await dir.delete(recursive: true);
  });

  test('the daily backup writes a real archive that restores', () async {
    SharedPreferences.setMockInitialValues({});
    await addNote('n1', 'Alpha');
    await writeAttachment('attachments/a1/scan.pdf', 'PDFDATA');
    final folder = p.join(dir.path, 'backups');
    final auto = AutoBackupService(
      create: service.create,
      defaultFolder: folder,
      clock: () => DateTime(2026, 11, 23, 9),
    );
    await auto.load();

    expect(await auto.runIfDue(), isTrue);
    expect(auto.lastError, isNull);

    // Just the backup: no partial file, and the backups folder is not
    // swallowed into the next archive.
    final names = [
      for (final f in Directory(folder).listSync()) p.basename(f.path),
    ];
    expect(names, ['cephal-backup-2026-11-23.zip']);
    final zip = p.join(folder, names.single);
    final archive = ZipDecoder().decodeBytes(File(zip).readAsBytesSync());
    expect(
      archive.files.map((f) => f.name),
      containsAll([
        'manifest.json',
        BlockDatabase.fileName,
        'cephal.json',
        'attachments/a1/scan.pdf',
      ]),
    );
    expect(archive.files.where((f) => f.name.startsWith('backups/')), isEmpty);

    await addNote('n2', 'Beta');
    await service.restore(zip);
    expect(await titles(), ['Alpha']);
  });

  test('backup then restore brings back notes and attachments', () async {
    await addNote('n1', 'Alpha');
    await writeAttachment('attachments/a1/scan.pdf', 'PDFDATA');
    final zip = p.join(dir.path, 'out', 'b.zip');

    final summary = await service.create(zip);
    expect(summary.attachments, 1);

    // Change everything after the backup.
    await addNote('n2', 'Beta');
    await File(p.join(dir.path, 'attachments/a1/scan.pdf')).delete();
    await writeAttachment('attachments/a2/other.png', 'X');
    expect(await titles(), ['Alpha', 'Beta']);

    await service.restore(zip);

    expect(await titles(), ['Alpha']);
    expect(
      await File(p.join(dir.path, 'attachments/a1/scan.pdf')).readAsString(),
      'PDFDATA',
    );
    expect(
      File(p.join(dir.path, 'attachments/a2/other.png')).existsSync(),
      false,
    );
    // Nothing left behind.
    expect(
      Directory(p.join(dir.path, '.restore-rollback')).existsSync(),
      false,
    );
    expect(Directory(p.join(dir.path, '.restore-staging')).existsSync(), false);
  });

  test('the archive holds manifest, database and attachments', () async {
    await writeAttachment('attachments/a1/pic.png', 'IMG');
    final zip = p.join(dir.path, 'b.zip');
    await service.create(zip);

    final archive = ZipDecoder().decodeBytes(File(zip).readAsBytesSync());
    final names = archive.map((f) => f.name).toSet();
    expect(
      names,
      containsAll([
        'manifest.json',
        BlockDatabase.fileName,
        'attachments/a1/pic.png',
      ]),
    );
    final manifest =
        jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content))
            as Map<String, dynamic>;
    expect(manifest['format'], 'cephal-backup');
    expect(manifest['dbVersion'], BlockDatabase.schemaVersion);
  });

  test('a file that is not a backup is refused and nothing changes', () async {
    await addNote('n1', 'Alpha');
    final bad = File(p.join(dir.path, 'bad.zip'))..writeAsStringSync('nope');
    await expectLater(
      service.restore(bad.path),
      throwsA(
        isA<BackupException>().having(
          (e) => e.kind,
          'kind',
          BackupErrorKind.notABackup,
        ),
      ),
    );

    // A valid zip without the manifest is not a backup either.
    final noManifest = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile.string('hello.txt', 'hi')),
    );
    final f = File(p.join(dir.path, 'other.zip'))..writeAsBytesSync(noManifest);
    await expectLater(service.restore(f.path), throwsA(isA<BackupException>()));

    expect(await titles(), ['Alpha']);
  });

  test('a backup from a newer schema is refused', () async {
    final archive =
        Archive()
          ..addFile(
            ArchiveFile.string(
              'manifest.json',
              jsonEncode({
                'format': 'cephal-backup',
                'formatVersion': 1,
                'dbVersion': BlockDatabase.schemaVersion + 1,
              }),
            ),
          )
          ..addFile(ArchiveFile.string(BlockDatabase.fileName, 'x'));
    final f = File(p.join(dir.path, 'new.zip'))
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    await expectLater(
      service.restore(f.path),
      throwsA(
        isA<BackupException>().having(
          (e) => e.kind,
          'kind',
          BackupErrorKind.tooNew,
        ),
      ),
    );
  });

  test('a damaged database is refused before anything is replaced', () async {
    await addNote('n1', 'Alpha');
    final archive =
        Archive()
          ..addFile(
            ArchiveFile.string(
              'manifest.json',
              jsonEncode({
                'format': 'cephal-backup',
                'formatVersion': 1,
                'dbVersion': BlockDatabase.schemaVersion,
              }),
            ),
          )
          ..addFile(ArchiveFile.string(BlockDatabase.fileName, 'not sqlite'));
    final f = File(p.join(dir.path, 'corrupt.zip'))
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    await expectLater(service.restore(f.path), throwsA(isA<BackupException>()));
    expect(await titles(), ['Alpha']);
  });

  test('entries that escape the folder are ignored (zip-slip)', () async {
    await addNote('n1', 'Alpha');
    final zip = p.join(dir.path, 'b.zip');
    await service.create(zip);
    final archive = ZipDecoder().decodeBytes(File(zip).readAsBytesSync())
      ..addFile(ArchiveFile.string('attachments/../../evil.txt', 'x'));
    final evil = File(p.join(dir.path, 'evil.zip'))
      ..writeAsBytesSync(ZipEncoder().encode(archive));

    await service.restore(evil.path);

    expect(File(p.join(dir.parent.path, 'evil.txt')).existsSync(), false);
    expect(AttachmentStore.isManaged('attachments/a/b'), true);
  });
}
