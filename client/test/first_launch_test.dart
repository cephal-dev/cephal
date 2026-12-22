import 'dart:io';

import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<int> _count(Database db, String type) async =>
    Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM block WHERE type = ?', [type]),
    )!;

void main() {
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('cephal_first_launch');
    await databaseFactoryFfiNoIsolate.setDatabasesPath(dir.path);
    BlockDatabase.useDatabaseForTesting(null);
  });

  tearDown(() async {
    await BlockDatabase.instance.database.then((db) => db.close());
    BlockDatabase.useDatabaseForTesting(null);
    await dir.delete(recursive: true);
  });

  test(
    'the first launch creates the example folder, later ones do not',
    () async {
      var db = await BlockDatabase.instance.database;
      expect(await _count(db, 'folder'), 1);
      expect(await _count(db, 'note'), 2);

      // The user deletes the examples and restarts the app.
      await db.delete('block');
      await db.close();
      BlockDatabase.useDatabaseForTesting(null);

      db = await BlockDatabase.instance.database;
      expect(await _count(db, 'folder'), 0);
      expect(await _count(db, 'note'), 0);
    },
  );
}
