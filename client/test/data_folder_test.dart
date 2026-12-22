import 'dart:io';

import 'package:Cephal/components/data_folder_screens.dart';
import 'package:Cephal/services/data_folder.dart';
import 'package:Cephal/services/database/block_database.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory root;
  late String support;
  late List<List<DataCandidate>> asked;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cephal-data-');
    root = Directory(await root.resolveSymbolicLinks());
    support = p.join(root.path, 'support');
    asked = [];
  });

  tearDown(() => root.delete(recursive: true));

  String legacy(String name) => p.join(root.path, name, 'databases');
  String dbIn(String folder) => p.join(folder, BlockDatabase.fileName);

  Future<Database> open(String folder) =>
      databaseFactoryFfiNoIsolate.openDatabase(
        dbIn(folder),
        options: OpenDatabaseOptions(singleInstance: false),
      );

  Future<void> addNote(DatabaseExecutor db, String id) => db.insert('block', {
    'id': id,
    'type': 'note',
    'order': 0.0,
    'created_at': 1000,
    'updated_at': 2000,
  });

  Future<void> makeDatabase(String folder, List<String> notes) async {
    await Directory(folder).create(recursive: true);
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      dbIn(folder),
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        singleInstance: false,
      ),
    );
    for (final id in notes) {
      await addNote(db, id);
    }
    await db.close();
  }

  Future<List<String>> notesIn(String folder) async {
    final db = await open(folder);
    final rows = await db.query('block', orderBy: 'id');
    await db.close();
    return [for (final r in rows) r['id'] as String];
  }

  Future<void> writeFile(String folder, String name, String text) async {
    final file = File(p.join(folder, name));
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
  }

  Future<DataLocation> resolve(
    List<String> folders, {
    bool Function(DataCandidate)? pick,
  }) => DataFolder(
    supportDir: support,
    legacyFolders: folders,
    clock: () => DateTime(2026, 12, 3, 10, 30),
  ).resolve((candidates) async {
    asked.add(candidates);
    if (pick == null) fail('no question was expected: $candidates');
    return candidates.firstWhere(pick);
  });

  String data() => p.join(support, DataFolder.folderName);

  test('a first launch gets an empty fixed folder', () async {
    final location = await resolve([legacy('none')]);

    expect(location.path, data());
    expect(location.failure, isNull);
    expect(Directory(data()).existsSync(), isTrue);
    expect(File(dbIn(data())).existsSync(), isFalse);
  });

  test(
    'a single old database is copied with everything next to it, once',
    () async {
      final old = legacy('client');
      await makeDatabase(old, ['a']);
      await writeFile(old, 'attachments/x/photo.png', 'png');
      await writeFile(old, 'backups/cephal-backup-2026-12-01.zip', 'zip');
      await writeFile(old, 'models/bge-micro-v2/vocab.txt', 'vocab');
      await writeFile(old, '.sync_partial/y', 'part');
      await writeFile(old, '.cephal_sync_private_key', 'key');
      final before = await File(dbIn(old)).readAsBytes();

      final location = await resolve([old]);

      expect(location.path, data());
      expect(await notesIn(data()), ['a']);
      for (final name in [
        'attachments/x/photo.png',
        'backups/cephal-backup-2026-12-01.zip',
        'models/bge-micro-v2/vocab.txt',
        '.sync_partial/y',
        '.cephal_sync_private_key',
      ]) {
        expect(
          File(p.join(data(), name)).readAsStringSync(),
          File(p.join(old, name)).readAsStringSync(),
        );
      }
      if (!Platform.isWindows) {
        final key = File(p.join(data(), '.cephal_sync_private_key'));
        expect(key.statSync().mode & 0x3f, 0);
      }
      // The original is left as it was.
      expect(await File(dbIn(old)).readAsBytes(), before);
      // No question and no second copy at the next start.
      expect((await resolve([old])).path, data());
      expect(
        Directory(support).listSync().whereType<Directory>(),
        hasLength(1),
      );
    },
  );

  test('what is only in the write-ahead log is not lost', () async {
    final old = legacy('client');
    await makeDatabase(old, ['a']);
    final writer = await open(old);
    await writer.rawQuery('PRAGMA journal_mode = WAL');
    await writer.rawQuery('PRAGMA wal_autocheckpoint = 0');
    await addNote(writer, 'b');
    expect(File('${dbIn(old)}-wal').lengthSync(), greaterThan(0));

    await resolve([old]);
    await writer.close();

    expect(await notesIn(data()), ['a', 'b']);
  });

  test('several old databases: the user chooses', () async {
    final home = legacy('home');
    final client = legacy('client');
    await makeDatabase(home, ['h']);
    await makeDatabase(client, ['c1', 'c2']);
    await writeFile(client, 'attachments/x/photo.png', 'png');

    await resolve([home, client], pick: (c) => c.path == client);

    final shown = asked.single;
    expect(shown.map((c) => c.path), [home, client]);
    expect(shown.map((c) => c.notes), [1, 2]);
    expect(shown.map((c) => c.attachments), [0, 1]);
    expect(shown.last.lastChange, DateTime.fromMillisecondsSinceEpoch(2000));
    expect(await notesIn(data()), ['c1', 'c2']);
    expect(await notesIn(home), ['h']);
    // Both are settled.
    await resolve([home, client]);
    expect(asked, hasLength(1));
  });

  test('keeping the current database leaves both and asks once', () async {
    await makeDatabase(data(), ['now']);
    final old = legacy('client');
    await makeDatabase(old, ['old']);

    final location = await resolve([old], pick: (c) => c.isCurrent);

    expect(location.path, data());
    expect(location.setAside, isNull);
    expect(await notesIn(data()), ['now']);
    expect(await notesIn(old), ['old']);
    await resolve([old]);
    expect(asked, hasLength(1));
  });

  test('choosing another database never overwrites the current one', () async {
    await makeDatabase(data(), ['now']);
    await writeFile(data(), 'attachments/n/file', 'mine');
    final old = legacy('client');
    await makeDatabase(old, ['old']);

    final location = await resolve([old], pick: (c) => !c.isCurrent);

    expect(await notesIn(data()), ['old']);
    final aside = location.setAside!;
    expect(p.basename(aside), 'data-before-20261203-103000');
    expect(await notesIn(aside), ['now']);
    expect(File(p.join(aside, 'attachments/n/file')).existsSync(), isTrue);
    expect(File(p.join(data(), 'attachments/n/file')).existsSync(), isFalse);
    await resolve([old]);
  });

  test('an old database written to again brings the question back', () async {
    final old = legacy('client');
    await makeDatabase(old, ['a']);
    await resolve([old]);

    // An older version of the app, with a larger file than before.
    // One transaction: 200 of them took the Windows runner past the 30 s
    // timeout, one flush to the disk each (#200).
    final db = await open(old);
    await db.transaction((txn) async {
      for (var i = 0; i < 200; i++) {
        await addNote(txn, 'later-$i');
      }
    });
    await db.close();

    await resolve([old], pick: (c) => c.isCurrent);
    expect(asked, hasLength(1));
    expect(await notesIn(data()), ['a']);
  });

  test('a damaged database is used where it is and retried', () async {
    final old = legacy('client');
    await writeFile(old, BlockDatabase.fileName, 'not a database' * 100);

    final location = await resolve([old]);

    expect(location.path, old);
    expect(location.failure, isNotNull);
    expect(Directory(support).listSync(), isEmpty);
    expect((await resolve([old])).failure, isNotNull);
  });

  test('a damaged choice leaves the current database in place', () async {
    await makeDatabase(data(), ['now']);
    final old = legacy('client');
    await writeFile(old, BlockDatabase.fileName, 'not a database' * 100);

    final location = await resolve([old], pick: (c) => !c.isCurrent);

    expect(asked.single.last.notes, isNull);
    expect(location.failure, isNotNull);
    expect(await notesIn(data()), ['now']);
    expect(Directory(support).listSync(), hasLength(1));
  });

  test('a replacement cut before its end does not lose the data', () async {
    final aside = p.join(support, 'data-before-20261201-000000');
    await makeDatabase(aside, ['kept']);

    await resolve([legacy('none')]);

    expect(await notesIn(data()), ['kept']);
    expect(await notesIn(aside), ['kept']);
  });

  test(
    'one database reached by two paths is one database',
    () async {
      final old = legacy('client');
      await makeDatabase(old, ['a']);
      final link = p.join(root.path, 'link');
      await Link(link).create(old);

      await resolve([old, link]);

      expect(await notesIn(data()), ['a']);
    },
    skip:
        Platform.isWindows
            ? 'creating a symbolic link needs a privilege Windows users lack'
            : false,
  );

  test(
    'the old places cover the home folder and a build of the project',
    () {
      final places = DataFolder.legacyLocations(
        currentDirectory: '/home/u',
        executable: '/home/u/cephal/client/build/linux/x64/debug/bundle/cephal',
        home: '/home/u',
      );

      const tail = '.dart_tool/sqflite_common_ffi/databases';
      expect(places, contains('/home/u/$tail'));
      expect(places, contains('/home/u/cephal/client/$tail'));
      expect(places.toSet(), hasLength(places.length));
    },
    skip:
        Platform.isWindows
            ? 'POSIX paths: the places are joined with the separator of Windows'
            : false,
  );

  test('on Linux the notes live in a folder named after the app', () {
    expect(
      DataFolder.linuxSupportDir(home: '/home/u'),
      '/home/u/.local/share/cephal',
    );
    expect(
      DataFolder.linuxSupportDir(xdgDataHome: '/x', home: '/home/u'),
      '/x/cephal',
    );
    expect(
      DataFolder.linuxLegacyDataDir(home: '/home/u'),
      '/home/u/.local/share/io.tilmant.cephal/data',
    );
  }, skip: Platform.isWindows);

  testWidgets('the question shows each database and returns the choice', (
    tester,
  ) async {
    DataCandidate? chosen;
    await tester.pumpWidget(
      DataFolderApp(
        locale: const Locale('en'),
        home: DataChoicePage(
          folder: '/support/data',
          candidates: [
            const DataCandidate(path: '/support/data', isCurrent: true),
            DataCandidate(
              path: '/old',
              isCurrent: false,
              notes: 3,
              attachments: 1,
              lastChange: DateTime(2026, 12, 1, 9),
            ),
          ],
          onChosen: (c) => chosen = c,
        ),
      ),
    );

    expect(find.text('This database could not be read'), findsOneWidget);
    expect(find.text('3 notes, 1 attachment'), findsOneWidget);
    await tester.tap(find.text('Use these notes').last);
    expect(chosen!.path, '/old');
  });
}
