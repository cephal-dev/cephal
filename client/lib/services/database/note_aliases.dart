import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/note_rename_events.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:sqflite/sqflite.dart';

/// Why an alias cannot be given to a note (FR-6.8).
enum AliasProblem {
  /// Empty once trimmed.
  empty,

  /// Holds `[`, `]` or a line break: `[[it]]` could not be written.
  invalid,

  /// The note's own title, or already one of its aliases.
  alreadyThisNote,

  /// The title or an alias of another note.
  taken,
}

/// The other names of a note (FR-6.8), kept in its `aliases` property as a
/// JSON list. `[[Alias]]` is a link to the note: titles and aliases share one
/// name space, compared like titles (trimmed, case-insensitive, FR-2.6).
class NoteAliases {
  NoteAliases._();

  static List<String> decode(String? value) {
    if (value == null || value.isEmpty) return const [];
    try {
      final list = jsonDecode(value);
      if (list is! List) return const [];
      return [
        for (final a in list)
          if (a is String && a.trim().isNotEmpty) a.trim(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The aliases of [noteId], in the order they were given.
  static Future<List<String>> of(DatabaseExecutor db, String noteId) async =>
      decode(
        await BlockPropertyDatabase.getValue(
          db,
          noteId,
          BlockPropertyDatabase.keyAliases,
        ),
      );

  /// Every alias of every note: (note id, alias as written).
  static Future<List<(String, String)>> all(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      '''
      SELECT p.block_id AS id, p.value AS value FROM block_property p
      JOIN block b ON b.id = p.block_id AND b.type = 'note'
      WHERE p.key = ?
    ''',
      [BlockPropertyDatabase.keyAliases],
    );
    return [
      for (final r in rows)
        for (final alias in decode(r['value'] as String?))
          (r['id'] as String, alias),
    ];
  }

  /// The note (other than [excludeId]) that has [name] as an alias, or null.
  static Future<String?> findNoteByAlias(
    DatabaseExecutor db,
    String name, {
    String? excludeId,
  }) async {
    final wanted = NoteTitles.normalize(name);
    if (wanted.isEmpty) return null;
    for (final (id, alias) in await all(db)) {
      if (id != excludeId && NoteTitles.normalize(alias) == wanted) return id;
    }
    return null;
  }

  /// What stops [alias] from being an alias of [noteId], or null when it can
  /// be. [replacing] is an alias of the note being renamed into [alias].
  static Future<AliasProblem?> check(
    DatabaseExecutor db,
    String noteId,
    String alias, {
    String? replacing,
  }) async {
    final name = alias.trim();
    if (name.isEmpty) return AliasProblem.empty;
    if (name.contains(RegExp(r'[\[\]\n\r]'))) return AliasProblem.invalid;
    final wanted = NoteTitles.normalize(name);

    final title = await db.query(
      'block_content',
      columns: ['content'],
      where: 'block_id = ?',
      whereArgs: [noteId],
    );
    if (title.isNotEmpty &&
        NoteTitles.normalize((title.first['content'] as String?) ?? '') ==
            wanted) {
      return AliasProblem.alreadyThisNote;
    }
    for (final own in await of(db, noteId)) {
      if (replacing != null &&
          NoteTitles.normalize(own) == NoteTitles.normalize(replacing)) {
        continue;
      }
      if (NoteTitles.normalize(own) == wanted) {
        return AliasProblem.alreadyThisNote;
      }
    }
    if (await NoteTitles.findNoteByTitle(db, name, excludeId: noteId) != null) {
      return AliasProblem.taken;
    }
    return null;
  }

  static Future<void> _write(
    DatabaseExecutor db,
    String noteId,
    List<String> aliases,
  ) async {
    if (aliases.isEmpty) {
      await db.delete(
        'block_property',
        where: 'block_id = ? AND key = ?',
        whereArgs: [noteId, BlockPropertyDatabase.keyAliases],
      );
      return;
    }
    await BlockPropertyDatabase.setValue(
      db,
      noteId,
      BlockPropertyDatabase.keyAliases,
      jsonEncode(aliases),
    );
  }

  /// Gives [noteId] the alias [alias]; returns the problem instead when it
  /// cannot have it. The links already written with it now resolve.
  static Future<AliasProblem?> add(String noteId, String alias) async {
    final db = await BlockDatabase.instance.database;
    final name = alias.trim();
    return db.transaction((txn) async {
      final problem = await check(txn, noteId, name);
      if (problem != null) return problem;
      await _write(txn, noteId, [...await of(txn, noteId), name]);
      await _resyncLinksNamed(txn, name);
      return null;
    });
  }

  /// Takes [alias] away from [noteId]. The links written with it stay as they
  /// are and become unresolved (FR-5.7).
  static Future<void> remove(String noteId, String alias) async {
    final db = await BlockDatabase.instance.database;
    await db.transaction((txn) async {
      final wanted = NoteTitles.normalize(alias);
      await _write(txn, noteId, [
        for (final a in await of(txn, noteId))
          if (NoteTitles.normalize(a) != wanted) a,
      ]);
      await _resyncLinksNamed(txn, alias);
    });
  }

  /// Renames the alias [from] of [noteId] to [to], rewriting every
  /// `[[from]]` to `[[to]]` as a rename of a title does (FR-5.5).
  static Future<AliasProblem?> rename(
    String noteId,
    String from,
    String to,
  ) async {
    final db = await BlockDatabase.instance.database;
    final name = to.trim();
    if (name == from.trim()) return null;
    final problem = await db.transaction((txn) async {
      final problem = await check(txn, noteId, name, replacing: from);
      if (problem != null) return problem;
      final wanted = NoteTitles.normalize(from);
      await _write(txn, noteId, [
        for (final a in await of(txn, noteId))
          NoteTitles.normalize(a) == wanted ? name : a,
      ]);
      await LinkDatabase.rewriteLinkText(txn, from.trim(), name);
      return null;
    });
    // Open editors rewrite the links they hold in memory.
    if (problem == null) NoteRenameEvents.emit(NoteRenamed(from.trim(), name));
    return problem;
  }

  /// Rebuilds the `links` rows of the blocks that hold `[[name]]`, so that
  /// they point to the note that has this name now, or to none.
  static Future<void> _resyncLinksNamed(
    DatabaseExecutor db,
    String name,
  ) async {
    final wanted = NoteTitles.normalize(name);
    final rows = await db.rawQuery('''
      SELECT bc.block_id AS block_id, bc.content AS content
      FROM block_content bc JOIN block b ON b.id = bc.block_id
      WHERE bc.content LIKE '%[[%' AND b.type NOT IN $verbatimTypesSql
    ''');
    for (final r in rows) {
      final text = (r['content'] as String?) ?? '';
      if (BlockParser.extractLinkTitles(
        text,
      ).any((t) => NoteTitles.normalize(t) == wanted)) {
        await LinkDatabase.resyncLinks(db, r['block_id'] as String, text);
      }
    }
  }
}
