import 'package:Cephal/services/database/note_aliases.dart';
import 'package:sqflite/sqflite.dart';

/// Note title uniqueness (FR-2.6). A note's title is the content of its
/// `note` block; titles are compared trimmed and case-insensitively.
///
/// Comparison is done in Dart because SQLite's `LOWER` only handles ASCII.
class NoteTitles {
  NoteTitles._();

  static String normalize(String title) => title.trim().toLowerCase();

  /// The id of a note (other than [excludeId]) whose title, or one of whose
  /// aliases (FR-6.8, unless [aliases] is false), equals [title], or null.
  /// Titles and aliases share one name space. Empty titles never conflict.
  static Future<String?> findNoteByTitle(
    DatabaseExecutor db,
    String title, {
    String? excludeId,
    bool aliases = true,
  }) async {
    final wanted = normalize(title);
    if (wanted.isEmpty) return null;

    final rows = await db.rawQuery('''
      SELECT b.id AS id, bc.content AS title FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'note' AND bc.content IS NOT NULL AND bc.content != ''
    ''');
    for (final row in rows) {
      if (row['id'] == excludeId) continue;
      if (normalize(row['title'] as String) == wanted) {
        return row['id'] as String;
      }
    }
    if (!aliases) return null;
    return NoteAliases.findNoteByAlias(db, title, excludeId: excludeId);
  }

  /// [title] if free, otherwise `title (2)`, `title (3)`... the first free one.
  static Future<String> uniqueTitle(
    DatabaseExecutor db,
    String title, {
    String? excludeId,
  }) async {
    final base = title.trim();
    var candidate = base;
    var n = 2;
    while (await findNoteByTitle(db, candidate, excludeId: excludeId) != null) {
      candidate = '$base ($n)';
      n++;
    }
    return candidate;
  }

  /// Migration: renames notes that share a title. The oldest note keeps the
  /// title; the others become `title (2)`, `title (3)`... in both the note
  /// content and its first heading (which is where the title is edited).
  static Future<void> dedupeExisting(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      SELECT b.id AS id, bc.content AS title FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'note' AND bc.content IS NOT NULL AND bc.content != ''
      ORDER BY b.created_at ASC, b.id ASC
    ''');

    final taken = <String>{
      for (final row in rows) normalize(row['title'] as String),
    };
    final seen = <String>{};

    for (final row in rows) {
      final id = row['id'] as String;
      final title = (row['title'] as String).trim();
      if (seen.add(normalize(title))) continue;

      var n = 2;
      var candidate = '$title ($n)';
      while (taken.contains(normalize(candidate))) {
        n++;
        candidate = '$title ($n)';
      }
      taken.add(normalize(candidate));
      seen.add(normalize(candidate));
      await _setTitle(db, id, row['title'] as String, candidate);
    }
  }

  static Future<void> _setTitle(
    DatabaseExecutor db,
    String noteId,
    String oldTitle,
    String newTitle,
  ) async {
    await _setContent(db, noteId, newTitle);

    final heading = await db.rawQuery(
      '''
      SELECT b.id AS id, bc.content AS content FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.parent_id = ?
      ORDER BY b."order" ASC LIMIT 1
    ''',
      [noteId],
    );
    if (heading.isNotEmpty && heading.first['content'] == oldTitle) {
      await _setContent(db, heading.first['id'] as String, newTitle);
    }
  }

  static Future<void> _setContent(
    DatabaseExecutor db,
    String blockId,
    String content,
  ) async {
    await db.update(
      'block_content',
      {'content': content, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
      blockId,
    ]);
    await db.rawInsert(
      'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
      [content, blockId],
    );
  }
}
