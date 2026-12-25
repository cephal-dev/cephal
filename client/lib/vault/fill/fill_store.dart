import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// The vault as the filling screen writes it (vault design §8.2). That screen
/// runs beside the app, in the same process, with a connection of its own to
/// the database. Two that write at once would refuse each other, and the one
/// refused may be a note being saved: so when the app is there, it writes,
/// and shows the change at once. Only ciphertext goes from one to the other.
class FillStore extends VaultStore {
  const FillStore(super.db, {this.patience = const Duration(seconds: 5)});

  /// How long the app may take, or the database be busy.
  final Duration patience;

  static const _portName = 'cephal.vault.write';

  /// In the app: writes what the filling screen saves.
  static void serve(Future<Database> Function() database) {
    IsolateNameServer.removePortNameMapping(_portName);
    final port = ReceivePort();
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
    port.listen((message) async {
      if (message is! List || message.length != 4) return;
      final reply = message[0] as SendPort;
      try {
        await _write(VaultStore(await database()), message);
        reply.send(true);
        SyncEvents.vaultChanged();
      } catch (e) {
        debugPrint('Vault: writing for the filling failed: ${e.runtimeType}');
        reply.send(false);
      }
    });
  }

  /// `[reply, 'add', vault, (item, id, envelope)]` or
  /// `[reply, 'erase', null, ids]`.
  static Future<void> _write(VaultStore store, List<Object?> message) async {
    switch (message) {
      case [_, 'add', final String vault, final StoredRevision revision]:
        final known = await store.db.query(
          'block',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [revision.id],
        );
        // Asked again after an answer that did not come in time.
        if (known.isEmpty) await store.addRevision(vault, revision);
      case [_, 'erase', _, final List<String> ids]:
        await store.erase(ids);
    }
  }

  Future<void> _ask(String what, String? vault, Object argument) async {
    final app = IsolateNameServer.lookupPortByName(_portName);
    if (app != null) {
      final reply = ReceivePort();
      app.send([reply.sendPort, what, vault, argument]);
      try {
        if (await reply.first.timeout(patience) == true) return;
      } on TimeoutException {
        // The app was closed, its name left behind.
      } finally {
        reply.close();
      }
    }
    final end = DateTime.now().add(patience);
    while (true) {
      try {
        return await _write(VaultStore(db), [null, what, vault, argument]);
      } on DatabaseException catch (e) {
        // A sync in the background may be writing.
        final busy =
            e.getResultCode() == 5 || '$e'.contains('database is locked');
        if (!busy || DateTime.now().isAfter(end)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  @override
  Future<void> addRevision(String vault, StoredRevision revision) =>
      _ask('add', vault, revision);

  @override
  Future<void> erase(Iterable<String> ids) => _ask('erase', null, [...ids]);

  /// A connection to the database for one use of the filling screen; null
  /// when there is none, or when the app was updated and not opened since:
  /// changing the database is the app's work.
  static Future<Database?> connect({String? path}) async {
    final file =
        path ?? p.join(await getDatabasesPath(), BlockDatabase.fileName);
    if (!await File(file).exists()) return null;
    // Not the app's own connection, which sqflite would give otherwise.
    final db = await openDatabase(file, singleInstance: false);
    if (await db.getVersion() != BlockDatabase.schemaVersion) {
      await db.close();
      return null;
    }
    await db.execute('PRAGMA foreign_keys = ON');
    // Waiting here would stop the app's writes too: they share a thread.
    await db.rawQuery('PRAGMA busy_timeout = 0');
    return db;
  }
}
