import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Why a backup could not be restored. Nothing was changed when it is thrown.
enum BackupErrorKind {
  /// Not a zip, or the zip has no manifest / database.
  notABackup,

  /// Made by a newer Cephal (schema version above ours).
  tooNew,

  /// The database inside the archive is damaged.
  corrupt,
}

class BackupException implements Exception {
  BackupException(this.kind, [this.detail]);
  final BackupErrorKind kind;
  final String? detail;

  @override
  String toString() => 'BackupException($kind${detail == null ? '' : ': $detail'})';
}

/// What was written by [BackupService.create].
class BackupSummary {
  const BackupSummary({required this.attachments, required this.bytes});
  final int attachments;
  final int bytes;
}

/// Full backup and restore (FR-11.4): the database and the attachments as one
/// zip archive.
///
/// Layout of the archive (documented for FR-11.7):
///
/// ```
/// manifest.json         {"format": "cephal-backup", "formatVersion": 1,
///                        "dbVersion": 8, "createdAt": "<ISO 8601 UTC>"}
/// pkm_database.db       the SQLite file (checkpointed, no -wal / -shm)
/// attachments/<id>/<name>   every image and PDF, same layout as the app
/// ```
///
/// Both are standard formats (zip, SQLite) so a backup stays readable without
/// Cephal.
class BackupService {
  BackupService({required this.baseDir, BlockDatabase? database})
    : _database = database ?? BlockDatabase.instance;

  /// Folder that holds the database file and `attachments/`.
  final String baseDir;
  final BlockDatabase _database;

  static const manifestName = 'manifest.json';
  static const formatName = 'cephal-backup';
  static const formatVersion = 1;

  /// Service on the real app folder (next to the database).
  static BackupService forApp() =>
      BackupService(baseDir: AttachmentStore.instance.baseDir);

  String get _dbPath => p.join(baseDir, BlockDatabase.fileName);
  String get _attachmentsDir => p.join(baseDir, AttachmentStore.folderName);
  String get _stagingDir => p.join(baseDir, '.restore-staging');
  String get _rollbackDir => p.join(baseDir, '.restore-rollback');

  /// Suggested file name, e.g. `cephal-backup-2026-11-05.zip`.
  static String suggestedFileName([DateTime? now]) {
    final d = (now ?? DateTime.now());
    String two(int n) => n.toString().padLeft(2, '0');
    return 'cephal-backup-${d.year}-${two(d.month)}-${two(d.day)}.zip';
  }

  // ---------------------------------------------------------------- backup

  /// Writes the archive to [destPath] (replacing any file there).
  Future<BackupSummary> create(String destPath) async {
    final db = await _database.database;
    // Fold the write-ahead log into the main file so that copying it alone is
    // a complete, consistent snapshot.
    await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');

    final work = await Directory(
      p.join(baseDir, '.backup-work'),
    ).create(recursive: true);
    try {
      final snapshot = File(p.join(work.path, BlockDatabase.fileName));
      await File(_dbPath).copy(snapshot.path);
      final zipFile = p.join(work.path, 'backup.zip');

      final encoder = ZipFileEncoder();
      encoder.create(zipFile);
      var attachments = 0;
      try {
        encoder.addArchiveFile(
          ArchiveFile.string(
            manifestName,
            const JsonEncoder.withIndent('  ').convert({
              'format': formatName,
              'formatVersion': formatVersion,
              'dbVersion': BlockDatabase.schemaVersion,
              'createdAt': DateTime.now().toUtc().toIso8601String(),
            }),
          ),
        );
        await encoder.addFile(snapshot, BlockDatabase.fileName);

        final dir = Directory(_attachmentsDir);
        if (await dir.exists()) {
          await for (final entity in dir.list(recursive: true)) {
            if (entity is! File) continue;
            final relative = p
                .relative(entity.path, from: baseDir)
                .split(p.separator)
                .join('/');
            await encoder.addFile(entity, relative);
            attachments++;
          }
        }
      } finally {
        await encoder.close();
      }

      final out = File(destPath);
      await out.parent.create(recursive: true);
      await File(zipFile).copy(out.path);
      return BackupSummary(attachments: attachments, bytes: await out.length());
    } finally {
      await work.delete(recursive: true);
    }
  }

  // --------------------------------------------------------------- restore

  /// Replaces the database and the attachments by the content of [zipPath].
  ///
  /// The archive is checked and unpacked aside first: a bad file throws a
  /// [BackupException] and leaves the app untouched. The current data is kept
  /// until the restored database has opened, and put back if it does not.
  Future<void> restore(String zipPath) async {
    await _clean(_stagingDir);
    await _clean(_rollbackDir);
    try {
      await _unpack(zipPath, _stagingDir);
      await _checkDatabase(p.join(_stagingDir, BlockDatabase.fileName));
      await _swapIn();
    } finally {
      await _clean(_stagingDir);
    }
  }

  Future<void> _unpack(String zipPath, String into) async {
    final input = InputFileStream(zipPath);
    try {
      late final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(input);
      } catch (e) {
        throw BackupException(BackupErrorKind.notABackup, '$e');
      }

      final manifestEntry = archive.findFile(manifestName);
      if (manifestEntry == null ||
          archive.findFile(BlockDatabase.fileName) == null) {
        throw BackupException(BackupErrorKind.notABackup, 'missing entries');
      }
      final Map<String, dynamic> manifest;
      try {
        manifest =
            jsonDecode(utf8.decode(manifestEntry.content)) as Map<String, dynamic>;
      } catch (e) {
        throw BackupException(BackupErrorKind.notABackup, 'manifest: $e');
      }
      if (manifest['format'] != formatName) {
        throw BackupException(BackupErrorKind.notABackup, 'format');
      }
      final dbVersion = manifest['dbVersion'];
      if (dbVersion is! int) {
        throw BackupException(BackupErrorKind.notABackup, 'dbVersion');
      }
      if (dbVersion > BlockDatabase.schemaVersion) {
        throw BackupException(BackupErrorKind.tooNew, '$dbVersion');
      }

      await Directory(into).create(recursive: true);
      for (final entry in archive) {
        if (entry.isDirectory || entry.isSymbolicLink) continue;
        final name = entry.name;
        final wanted =
            name == BlockDatabase.fileName ||
            name.startsWith('${AttachmentStore.folderName}/');
        if (!wanted) continue;

        // Never write outside the staging folder (zip-slip).
        final target = p.normalize(p.join(into, name));
        if (!p.isWithin(into, target)) continue;

        await Directory(p.dirname(target)).create(recursive: true);
        final output = OutputFileStream(target);
        try {
          entry.writeContent(output);
        } finally {
          await output.close();
        }
      }
    } finally {
      await input.close();
    }
  }

  /// Opens the unpacked database on its own and checks it is a Cephal one.
  Future<void> _checkDatabase(String path) async {
    Database? db;
    try {
      db = await openDatabase(path, readOnly: true, singleInstance: false);
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.first.values.first != 'ok') {
        throw BackupException(BackupErrorKind.corrupt, '${check.first}');
      }
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN "
        "('block', 'block_content')",
      );
      if (tables.length != 2) {
        throw BackupException(BackupErrorKind.notABackup, 'no block tables');
      }
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException(BackupErrorKind.corrupt, '$e');
    } finally {
      await db?.close();
    }
  }

  Future<void> _swapIn() async {
    await _database.close();
    await Directory(_rollbackDir).create(recursive: true);

    final dbFiles = [
      BlockDatabase.fileName,
      '${BlockDatabase.fileName}-wal',
      '${BlockDatabase.fileName}-shm',
    ];
    try {
      // Put the current data aside.
      for (final name in dbFiles) {
        final f = File(p.join(baseDir, name));
        if (await f.exists()) await f.rename(p.join(_rollbackDir, name));
      }
      final attachments = Directory(_attachmentsDir);
      if (await attachments.exists()) {
        await attachments.rename(p.join(_rollbackDir, AttachmentStore.folderName));
      }

      // Move the restored data in.
      await File(
        p.join(_stagingDir, BlockDatabase.fileName),
      ).rename(_dbPath);
      final staged = Directory(p.join(_stagingDir, AttachmentStore.folderName));
      if (await staged.exists()) {
        await staged.rename(_attachmentsDir);
      } else {
        await Directory(_attachmentsDir).create(recursive: true);
      }

      // Reopening runs the migrations when the backup is from an older version.
      await _database.database;
    } catch (e) {
      debugPrint('Restore failed, putting the previous data back: $e');
      await _rollback(dbFiles);
      rethrow;
    }
    await _clean(_rollbackDir);
  }

  Future<void> _rollback(List<String> dbFiles) async {
    await _database.close();
    for (final name in dbFiles) {
      final live = File(p.join(baseDir, name));
      if (await live.exists()) await live.delete();
      final saved = File(p.join(_rollbackDir, name));
      if (await saved.exists()) await saved.rename(live.path);
    }
    final live = Directory(_attachmentsDir);
    if (await live.exists()) await live.delete(recursive: true);
    final saved = Directory(p.join(_rollbackDir, AttachmentStore.folderName));
    if (await saved.exists()) await saved.rename(live.path);
    await _clean(_rollbackDir);
    await _database.database;
  }

  Future<void> _clean(String path) async {
    final dir = Directory(path);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
