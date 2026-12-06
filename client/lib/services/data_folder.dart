import 'dart:convert';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// A database found on this computer, as the user is shown it when several
/// exist. Counts and dates only: no note is read, since this comes before the
/// app lock (FR-11.11).
class DataCandidate {
  const DataCandidate({
    required this.path,
    required this.isCurrent,
    this.notes,
    this.lastChange,
    this.attachments = 0,
  });

  /// The folder that holds the database and what lives next to it.
  final String path;

  /// Whether it is the one in the fixed data folder.
  final bool isCurrent;

  /// Null when the database could not be read.
  final int? notes;

  /// When a block was last changed.
  final DateTime? lastChange;

  /// Number of attachment files.
  final int attachments;
}

/// What [DataFolder.resolve] decided.
class DataLocation {
  const DataLocation(this.path, {this.failure, this.setAside});

  /// The databases folder to use for this run.
  final String path;

  /// Why the data could not be copied to the fixed folder, or null. [path] is
  /// then where the data already is, and the copy is tried again next time.
  final String? failure;

  /// Where the data that was in the fixed folder went, when another database
  /// took its place.
  final String? setAside;
}

/// The fixed data folder of the desktop app (FR-11.12).
///
/// Left to itself, `sqflite_common_ffi` puts the database in
/// `.dart_tool/sqflite_common_ffi/databases` under the **current directory**,
/// so the app opened other notes depending on where it was started from. The
/// data now lives in `data/` of the application support folder, and a database
/// found in an old place is **copied** there: the original is never written to,
/// and nothing already in the fixed folder is ever overwritten (it is renamed
/// aside). Whenever there is a choice to make, the user makes it.
class DataFolder {
  DataFolder({
    required this.supportDir,
    required this.legacyFolders,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The application support folder.
  final String supportDir;

  /// The old places to look in, see [legacyLocations].
  final List<String> legacyFolders;

  final DateTime Function() _clock;

  static const folderName = 'data';
  static const stateFileName = 'storage.json';
  static const _asidePrefix = '$folderName-before-';
  static const _stagingPrefix = '.$folderName-migrating-';

  /// Where the database and everything next to it live from now on.
  String get path => p.join(supportDir, folderName);

  /// The application support folder on Linux: `cephal` in the XDG data folder
  /// (`~/.local/share/cephal`), named after the app rather than its application
  /// id, so that a change of id never moves the notes.
  static String linuxSupportDir({String? xdgDataHome, required String home}) =>
      p.join(
        xdgDataHome != null && xdgDataHome.isNotEmpty
            ? xdgDataHome
            : p.join(home, '.local', 'share'),
        'cephal',
      );

  /// The data folder of versions up to 0.4, under the old application id.
  static String linuxLegacyDataDir({
    String? xdgDataHome,
    required String home,
  }) => p.join(
    p.dirname(linuxSupportDir(xdgDataHome: xdgDataHome, home: home)),
    'io.tilmant.cephal',
    folderName,
  );

  /// The folders an earlier version may have used: under the current directory,
  /// under the home folder (a start from a desktop shortcut), and above the
  /// executable (a build run from the project, wherever it is started from).
  static List<String> legacyLocations({
    required String currentDirectory,
    required String executable,
    String? home,
  }) {
    final roots = <String>[currentDirectory, if (home != null) home];
    var dir = p.dirname(executable);
    while (dir != p.dirname(dir)) {
      roots.add(dir);
      dir = p.dirname(dir);
    }
    return {
      for (final root in roots)
        p.normalize(
          p.join(root, '.dart_tool', 'sqflite_common_ffi', 'databases'),
        ),
    }.toList();
  }

  /// Settles which folder holds the data, copying it into [path] when it is
  /// elsewhere. [choose] is only called when there are several databases.
  Future<DataLocation> resolve(
    Future<DataCandidate> Function(List<DataCandidate> candidates) choose,
  ) async {
    await Directory(supportDir).create(recursive: true);
    final seen = await _readSeen();
    final hasCurrent = await _hasDatabase(path);

    final legacy = <String, String>{}; // real path → path as found
    for (final folder in legacyFolders) {
      if (!await _hasDatabase(folder)) continue;
      final real = await Directory(folder).resolveSymbolicLinks();
      if (hasCurrent && p.equals(real, await _real(path))) continue;
      legacy.putIfAbsent(real, () => folder);
    }

    final others = <String>[];
    if (hasCurrent) {
      // Only what the user has not already decided about, or what has changed
      // since (an older version of the app still writing there).
      for (final real in legacy.keys) {
        if (seen[real] != await _fingerprint(real)) others.add(real);
      }
      if (others.isEmpty) return DataLocation(path);
    } else {
      others.addAll(legacy.keys);
      // Set aside by a replacement that was interrupted before its end.
      await for (final entity in Directory(supportDir).list()) {
        if (entity is Directory &&
            p.basename(entity.path).startsWith(_asidePrefix) &&
            await _hasDatabase(entity.path)) {
          others.add(entity.path);
        }
      }
      if (others.isEmpty) {
        await Directory(path).create(recursive: true);
        return DataLocation(path);
      }
    }

    final String source;
    if (!hasCurrent && others.length == 1) {
      source = others.single;
    } else {
      final candidates = [
        if (hasCurrent) await _describe(path, isCurrent: true),
        for (final folder in others) await _describe(folder, isCurrent: false),
      ];
      source = (await choose(candidates)).path;
    }

    String? setAside;
    if (!(hasCurrent && source == path)) {
      try {
        setAside = await _copyIn(source);
      } catch (e) {
        debugPrint('Could not copy the data from $source: $e');
        return DataLocation(source, failure: '$e');
      }
    }
    for (final real in legacy.keys) {
      seen[real] = await _fingerprint(real);
    }
    await _writeSeen(seen);
    return DataLocation(path, setAside: setAside);
  }

  Future<bool> _hasDatabase(String folder) =>
      File(p.join(folder, BlockDatabase.fileName)).exists();

  Future<String> _real(String folder) =>
      Directory(folder).resolveSymbolicLinks();

  /// Copies [source] to a folder aside, checks the database there, and only
  /// then gives it the name of the data folder. Returns where what was in the
  /// data folder went, if there was anything.
  Future<String?> _copyIn(String source) async {
    final staging = Directory(p.join(supportDir, '$_stagingPrefix$pid'));
    if (await staging.exists()) await staging.delete(recursive: true);
    try {
      await _copyTree(Directory(source), staging);
      await _check(p.join(staging.path, BlockDatabase.fileName));

      String? setAside;
      final target = Directory(path);
      if (await target.exists()) {
        if (await target.list().isEmpty) {
          await target.delete();
        } else {
          setAside = await _freeAsidePath();
          await target.rename(setAside);
        }
      }
      try {
        await staging.rename(path);
      } catch (_) {
        if (setAside != null) await Directory(setAside).rename(path);
        rethrow;
      }
      return setAside;
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  Future<String> _freeAsidePath() async {
    final d = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${d.year}${two(d.month)}${two(d.day)}-'
        '${two(d.hour)}${two(d.minute)}${two(d.second)}';
    var candidate = p.join(supportDir, '$_asidePrefix$stamp');
    for (var i = 2; await Directory(candidate).exists(); i++) {
      candidate = p.join(supportDir, '$_asidePrefix$stamp-$i');
    }
    return candidate;
  }

  /// Everything next to the database comes along: attachments, backups, the
  /// model, the device key, partial files.
  Future<void> _copyTree(Directory from, Directory to) async {
    await to.create(recursive: true);
    // Links are followed: the copy must never write back into the original.
    await for (final entity in from.list()) {
      final target = p.join(to.path, p.basename(entity.path));
      if (entity is Directory) {
        await _copyTree(entity, Directory(target));
      } else if (entity is File) {
        // The shared memory file is rebuilt from the write-ahead log.
        if (target.endsWith('-shm')) continue;
        await entity.copy(target);
        if (!Platform.isWindows && p.basename(target).startsWith('.cephal_')) {
          await Process.run('chmod', ['600', target]);
        }
      }
    }
  }

  /// Opens a copied database, which replays its write-ahead log, and checks it.
  Future<void> _check(String database) async {
    final db = await openDatabase(database, singleInstance: false);
    try {
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.first.values.first != 'ok') {
        throw StateError('damaged database: ${check.first.values.first}');
      }
    } finally {
      await db.close();
    }
  }

  /// Reads a copy of the database, so that looking never writes to it.
  Future<DataCandidate> _describe(
    String folder, {
    required bool isCurrent,
  }) async {
    var attachments = 0;
    int? notes;
    DateTime? lastChange;
    final files = Directory(p.join(folder, AttachmentStore.folderName));
    final work = await Directory(supportDir).createTemp('.data-look-');
    try {
      if (await files.exists()) {
        await for (final entity in files.list(recursive: true)) {
          if (entity is File) attachments++;
        }
      }
      for (final suffix in ['', '-wal', '-journal']) {
        final file = File(p.join(folder, '${BlockDatabase.fileName}$suffix'));
        if (await file.exists()) {
          await file.copy(p.join(work.path, p.basename(file.path)));
        }
      }
      final db = await openDatabase(
        p.join(work.path, BlockDatabase.fileName),
        singleInstance: false,
      );
      try {
        final row =
            (await db.rawQuery(
              "SELECT SUM(type = 'note') AS notes, MAX(updated_at) AS last "
              'FROM block',
            )).first;
        notes = (row['notes'] as int?) ?? 0;
        final last = row['last'] as int?;
        if (last != null) {
          lastChange = DateTime.fromMillisecondsSinceEpoch(last);
        }
      } finally {
        await db.close();
      }
    } catch (e) {
      debugPrint('Could not read the database in $folder: $e');
    } finally {
      await work.delete(recursive: true);
    }
    return DataCandidate(
      path: folder,
      isCurrent: isCurrent,
      notes: notes,
      lastChange: lastChange,
      attachments: attachments,
    );
  }

  Future<String> _fingerprint(String folder) async {
    final parts = <String>[];
    for (final suffix in ['', '-wal']) {
      final stat =
          await File(p.join(folder, '${BlockDatabase.fileName}$suffix')).stat();
      // An empty log says the same as no log.
      parts.add(
        stat.type == FileSystemEntityType.notFound || stat.size == 0
            ? '-'
            : '${stat.size}@${stat.modified.millisecondsSinceEpoch}',
      );
    }
    return parts.join(' ');
  }

  File get _stateFile => File(p.join(supportDir, stateFileName));

  /// The old databases already dealt with, each with its fingerprint then. An
  /// unreadable file only means the user is asked again.
  Future<Map<String, String>> _readSeen() async {
    try {
      final json = jsonDecode(await _stateFile.readAsString()) as Map;
      return Map<String, String>.from(json['seen'] as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeSeen(Map<String, String> seen) async {
    final partial = File('${_stateFile.path}.partial');
    await partial.writeAsString(jsonEncode({'seen': seen}), flush: true);
    await partial.rename(_stateFile.path);
  }
}
