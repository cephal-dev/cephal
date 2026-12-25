import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/vault/fill/fill_store.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Writing in the vault from the filling screen, beside the app (vault design
/// §8.2).
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  late String path;
  late Database app;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cephal_fill');
    path = p.join(dir.path, 'test.db');
    app = await openDatabase(
      path,
      version: BlockDatabase.schemaVersion,
      onConfigure: (db) => db.rawQuery('PRAGMA journal_mode = WAL'),
      onCreate: BlockDatabase.onCreate,
    );
  });

  tearDown(() async {
    await app.close();
    await dir.delete(recursive: true);
  });

  StoredRevision revision(String id) => (
    item: 'item',
    id: id,
    envelope: Uint8List.fromList([1, 2, 3]),
  );

  Future<List<String>> blocks() async => [
    for (final r in await app.query('block', orderBy: 'id'))
      if ('${r['type']}'.startsWith('vault')) r['id'] as String,
  ];

  test('the app writes when it is there, and shows the change', () async {
    var asked = 0;
    FillStore.serve(() async {
      asked++;
      return app;
    });
    final fill = (await FillStore.connect(path: path))!;
    final store = FillStore(fill);
    final told = SyncEvents.vault.first;
    await store.addRevision('vault', revision('r1'));
    await told.timeout(const Duration(seconds: 5));
    expect(asked, 1);
    expect(await blocks(), ['item', 'r1']);
    // Asked again after an answer lost: once.
    await store.addRevision('vault', revision('r1'));
    expect(await blocks(), ['item', 'r1']);
    // What the app wrote is read here at once.
    expect(
      await VaultStore(fill).db.query('block', where: "id = 'r1'"),
      hasLength(1),
    );
    await store.erase(['item']);
    expect(await blocks(), isEmpty);
    await fill.close();
  });

  test('without the app, it writes itself', () async {
    // A name left behind by an app that was closed.
    FillStore.serve(() => Completer<Database>().future);
    final fill = (await FillStore.connect(path: path))!;
    final store = FillStore(fill, patience: const Duration(milliseconds: 200));
    await store.addRevision('vault', revision('r1'));
    expect(await blocks(), ['item', 'r1']);
    await fill.close();
  });

  test('it waits for a sync that is writing, and does not stop it', () async {
    FillStore.serve(() => Completer<Database>().future);
    final fill = (await FillStore.connect(path: path))!;
    final store = FillStore(fill, patience: const Duration(milliseconds: 600));
    late Future<void> written;
    await app.transaction((txn) async {
      await txn.insert('block', {
        'id': 'note',
        'type': 'note',
        'order': 1.0,
        'created_at': 1,
        'updated_at': 1,
      });
      written = store.addRevision('vault', revision('r1'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await written;
    expect(await blocks(), ['item', 'r1']);
    expect(await app.query('block', where: "id = 'note'"), hasLength(1));
    await fill.close();
  });

  test('no database, or one the app has still to change: none', () async {
    expect(await FillStore.connect(path: p.join(dir.path, 'no.db')), isNull);
    await app.setVersion(BlockDatabase.schemaVersion - 1);
    expect(await FillStore.connect(path: path), isNull);
    await app.setVersion(BlockDatabase.schemaVersion);
  });
}
