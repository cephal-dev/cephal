import 'package:Cephal/models/property_filter.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/template_service.dart';

import 'package:sqflite/sqflite.dart';

/// Searching notes by the properties the user gave them (FR-2.9): the
/// `key:value` filters of the home search bar and their suggestions. The
/// keys the app sets itself are never searched, nor the notes of the
/// Templates folder (a template's `type: book` is not a book).
class PropertySearch {
  PropertySearch._();

  static Future<Database> get _db => BlockDatabase.instance.database;

  static final _internal = BlockPropertyDatabase.internalKeys.toList();
  static String get _notInternal =>
      'p.key NOT IN (${List.filled(_internal.length, '?').join(',')}) '
      // Not LIKE: `_` is its wildcard.
      "AND substr(p.key, 1, 1) != '${BlockPropertyDatabase.internalPrefix}'";

  /// The user properties of notes, outside the Templates folder, whose key
  /// is [key] (any case), or every one when [key] is null.
  static Future<List<({String noteId, String key, String value})>> _rows(
    DatabaseExecutor db, {
    String? key,
  }) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${TemplateService.templateTreeSql}
      SELECT p.block_id AS note_id, p.key AS key, p.value AS value
      FROM block_property p JOIN block b ON b.id = p.block_id
      WHERE b.type = 'note' AND $_notInternal
        ${key == null ? '' : 'AND p.key = ? COLLATE NOCASE'}
        AND b.id NOT IN (SELECT id FROM template_tree)
      ''',
      [..._internal, if (key != null) key],
    );
    return [
      for (final r in rows)
        (
          noteId: r['note_id'] as String,
          key: r['key'] as String,
          value: r['value'] as String,
        ),
    ];
  }

  /// Ids of the notes that pass **every** filter (AND). Empty [filters]
  /// gives an empty set.
  static Future<Set<String>> noteIds(Iterable<PropertyFilter> filters) async {
    final db = await _db;
    Set<String>? result;
    for (final filter in filters) {
      final ids = {
        for (final r in await _rows(db, key: filter.key))
          if (filter.matches(r.value)) r.noteId,
      };
      result = result == null ? ids : result.intersection(ids);
      if (result.isEmpty) break;
    }
    return result ?? {};
  }

  /// The property keys in use, as first written, by how many notes use them
  /// (most used first, then alphabetical).
  static Future<List<String>> keys() async {
    final counts = <String, int>{};
    final spelling = <String, String>{};
    for (final r in await _rows(await _db)) {
      final k = r.key.toLowerCase();
      spelling.putIfAbsent(k, () => r.key);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    final sorted =
        counts.keys.toList()..sort((a, b) {
          final byCount = counts[b]!.compareTo(counts[a]!);
          return byCount != 0 ? byCount : a.compareTo(b);
        });
    return [for (final k in sorted) spelling[k]!];
  }

  /// The key in use that is [key] without case, as first written, or null.
  static Future<String?> existingKey(String key) async {
    final rows = await _rows(await _db, key: key);
    return rows.isEmpty ? null : rows.first.key;
  }

  /// The values of [key] that contain [typed] (any case), most used first,
  /// at most [limit]. Each value is given once, as first written.
  static Future<List<String>> values(
    String key, {
    String typed = '',
    int limit = 8,
  }) async {
    final wanted = typed.toLowerCase();
    final counts = <String, int>{};
    final spelling = <String, String>{};
    for (final r in await _rows(await _db, key: key)) {
      final value = r.value.trim();
      final v = value.toLowerCase();
      if (value.isEmpty || !v.contains(wanted)) continue;
      spelling.putIfAbsent(v, () => value);
      counts[v] = (counts[v] ?? 0) + 1;
    }
    final sorted =
        counts.keys.toList()..sort((a, b) {
          // What starts with the typed text comes before what only holds it.
          final aStarts = a.startsWith(wanted), bStarts = b.startsWith(wanted);
          if (aStarts != bStarts) return aStarts ? -1 : 1;
          final byCount = counts[b]!.compareTo(counts[a]!);
          return byCount != 0 ? byCount : a.compareTo(b);
        });
    return [for (final v in sorted.take(limit)) spelling[v]!];
  }
}
