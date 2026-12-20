import 'dart:async';

import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:flutter/foundation.dart';

/// The names shown for images, PDFs, files and recordings (#251).
///
/// A media block's file is stored under the name it came with
/// (`attachments/<id>/IMG_2043.jpg`); the user can give it another, kept as
/// the internal property [BlockPropertyDatabase.keyFileName]. The file on
/// disk is not renamed: sync, the trash and the backup find it by its
/// reference.
///
/// [of] answers at once: the name already read, else the stored file's name
/// while the chosen one is read in the background, the listeners told when
/// it comes. Changes from another device have the names read again.
class FileNames extends ChangeNotifier {
  FileNames() {
    _remote = SyncEvents.stream.listen((_) => refresh());
  }

  static FileNames instance = FileNames();

  late final StreamSubscription<void> _remote;

  /// Block id → the chosen name, or null when it has none.
  final _names = <String, String?>{};
  final _wanted = <String>{};
  bool _scheduled = false;

  /// The name of the stored file of [reference].
  static String storedName(String reference) =>
      reference.replaceAll('\\', '/').split('/').last;

  /// The extension of [name] with its dot (`.pdf`), or '' when it has none.
  /// A name that starts with its only dot (`.env`) has none.
  static String extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot);
  }

  /// [name] without its [extensionOf].
  static String baseOf(String name) =>
      name.substring(0, name.length - extensionOf(name).length);

  /// The full name made of what the user typed and [extension]; the
  /// extension typed again at the end is not doubled.
  static String withExtension(String typed, String extension) {
    final base = typed.trim();
    if (extension.isEmpty) return base;
    if (base.toLowerCase().endsWith(extension.toLowerCase())) {
      return base.substring(0, base.length - extension.length).trim() +
          extension;
    }
    return '$base$extension';
  }

  /// The name shown for the media block [blockId] whose file is
  /// [reference].
  String of(String blockId, String reference) {
    if (_names.containsKey(blockId)) {
      return _names[blockId] ?? storedName(reference);
    }
    _want(blockId);
    return storedName(reference);
  }

  void _want(String blockId) {
    _wanted.add(blockId);
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_load);
  }

  Future<void> _load() async {
    _scheduled = false;
    final ids = _wanted.toList();
    _wanted.clear();
    if (ids.isEmpty) return;
    final found = <String, String>{};
    try {
      final db = await BlockDatabase.instance.database;
      for (var i = 0; i < ids.length; i += BlockContentDatabase.maxParameters) {
        final part = ids.sublist(
          i,
          (i + BlockContentDatabase.maxParameters).clamp(0, ids.length),
        );
        final rows = await db.query(
          'block_property',
          columns: ['block_id', 'value'],
          where:
              'key = ? AND block_id IN (${List.filled(part.length, '?').join(',')})',
          whereArgs: [BlockPropertyDatabase.keyFileName, ...part],
        );
        for (final row in rows) {
          found[row['block_id'] as String] = row['value'] as String;
        }
      }
    } catch (e) {
      // No database (a widget test): the stored names stay.
      debugPrint('Could not read the names of files: $e');
    }
    var changed = false;
    for (final id in ids) {
      final name = found[id];
      final known = _names.containsKey(id);
      if (known ? _names[id] != name : name != null) changed = true;
      _names[id] = name;
    }
    if (changed) notifyListeners();
  }

  /// Gives the media block [blockId] the name [name] (with its extension).
  /// The stored file's own name, or an empty one, takes the chosen name off.
  Future<void> rename(String blockId, String reference, String name) async {
    final chosen = name.trim();
    final db = await BlockDatabase.instance.database;
    await db.transaction((txn) async {
      if (chosen.isEmpty || chosen == storedName(reference)) {
        await BlockPropertyDatabase.deleteValue(
          txn,
          blockId,
          BlockPropertyDatabase.keyFileName,
        );
      } else {
        await BlockPropertyDatabase.setValue(
          txn,
          blockId,
          BlockPropertyDatabase.keyFileName,
          chosen,
        );
      }
      await BlockContentDatabase.instance.reindexAttachment(txn, blockId);
    });
    _names[blockId] =
        chosen.isEmpty || chosen == storedName(reference) ? null : chosen;
    notifyListeners();
  }

  /// Reads the names already read again (another device may have changed
  /// them); the ones shown stay until then.
  void refresh() {
    for (final id in _names.keys) {
      _want(id);
    }
  }

  @override
  void dispose() {
    _remote.cancel();
    super.dispose();
  }
}
