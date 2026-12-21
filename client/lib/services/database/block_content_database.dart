import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/note_link_suggestion.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';

import 'package:Cephal/services/database/note_aliases.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:sqflite/sqflite.dart';

class BlockContentDatabase {
  // Singleton
  BlockContentDatabase._privateConstructor();
  static final BlockContentDatabase instance =
      BlockContentDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase onCreate
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE block_content (
        id TEXT PRIMARY KEY,
        block_id TEXT NOT NULL,
        content TEXT DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(block_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');

    await createFtsTable(db);
  }

  /// Creates the FTS5 virtual table used for full-text search.
  /// Kept separate so migrations can call it independently.
  static Future<void> createFtsTable(Database db) async {
    try {
      await db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS block_content_fts
      USING fts5(content, block_id UNINDEXED)
    ''');
    } catch (e) {
      await db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS block_content_fts
      USING fts4(content, block_id)
    ''');
    }
  }

  // ---------------------------------------------------------------------------
  // FTS helpers
  // ---------------------------------------------------------------------------

  /// Replaces the FTS entry for [blockId] with [content].
  /// Safe to call for both inserts and updates.
  Future<void> _upsertFts(
    DatabaseExecutor db,
    String blockId,
    String content,
  ) async {
    await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
      blockId,
    ]);
    await db.rawInsert(
      'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
      [content, blockId],
    );
  }

  /// What is searchable for a block. A media block's content is a file
  /// reference, which is useless to search: index the text extracted from the
  /// file (OCR, PDF text, a file's name and plain text) instead.
  Future<String> _ftsContent(
    DatabaseExecutor db,
    Block block,
    String? content,
  ) async {
    // A table, its columns (their settings) and rows hold no text; cells
    // do (FR-3.24).
    // A block of a newer version neither: its text may not mean what it
    // seems (sync design §7.7).
    if (block.type == BlockType.table ||
        block.type == BlockType.tableColumn ||
        block.type == BlockType.tableRow ||
        block.type == BlockType.unknown) {
      return '';
    }
    if (!block.type.isAttachment) {
      return content ?? '';
    }
    return _attachmentText(db, block.id);
  }

  /// What a media block is found by: the name the user gave it, then the
  /// text read in its file.
  Future<String> _attachmentText(
    DatabaseExecutor db,
    String blockId, {
    String? extracted,
  }) async {
    final name = await BlockPropertyDatabase.getValue(
      db,
      blockId,
      BlockPropertyDatabase.keyFileName,
    );
    extracted ??= await BlockPropertyDatabase.getValue(
      db,
      blockId,
      BlockPropertyDatabase.keyExtractedText,
    );
    return [
      if (name != null && name.isNotEmpty) name,
      if (extracted != null && extracted.isNotEmpty) extracted,
    ].join(' ');
  }

  /// Stores the text extracted from a media file and makes it searchable.
  Future<void> indexExtractedText(String blockId, String text) async {
    final db = await database;
    await db.transaction((txn) async {
      await BlockPropertyDatabase.setValue(
        txn,
        blockId,
        BlockPropertyDatabase.keyExtractedText,
        text,
      );
      await _upsertFts(
        txn,
        blockId,
        await _attachmentText(txn, blockId, extracted: text),
      );
    });
  }

  /// Indexes a media block again, after the user renamed it (#251).
  Future<void> reindexAttachment(DatabaseExecutor db, String blockId) async =>
      _upsertFts(db, blockId, await _attachmentText(db, blockId));

  Future<void> _deleteFts(DatabaseExecutor db, String blockId) async {
    await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
      blockId,
    ]);
  }

  // ---------------------------------------------------------------------------
  // CRUD
  // ---------------------------------------------------------------------------

  Future<void> insertBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.insert('block_content', {
      'id': blockContent.id,
      'block_id': block.id,
      'content': blockContent.content,
      'created_at': blockContent.createdAt.millisecondsSinceEpoch,
      'updated_at': blockContent.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _upsertFts(
      db,
      block.id,
      await _ftsContent(db, block, blockContent.content),
    );
  }

  Future<void> updateBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    await db.update(
      'block_content',
      {
        'content': blockContent.content,
        'block_id': block.id,
        'updated_at': blockContent.updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [blockContent.id],
    );
    await _upsertFts(
      db,
      block.id,
      await _ftsContent(db, block, blockContent.content),
    );
  }

  Future<void> upsertBlockContent(
    BlockContent blockContent,
    Block block, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'block_content',
      where: 'id = ?',
      whereArgs: [blockContent.id],
    );
    if (exists.isEmpty) {
      await insertBlockContent(blockContent, block, txn: txn);
    } else {
      await updateBlockContent(blockContent, block, txn: txn);
    }
  }

  Future<BlockContent> selectBlockContent(
    String blockId, {
    Transaction? txn,
  }) async {
    final db = txn ?? await database;
    final result = await db.query(
      'block_content',
      where: 'block_id = ?',
      whereArgs: [blockId],
    );

    return BlockContent(
      id: result[0]['id'] as String,
      blockId: result[0]['block_id'] as String,
      content: result[0]['content'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        result[0]['created_at'] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        result[0]['updated_at'] as int,
      ),
    );
  }

  Future<List<BlockContent>> selectListBlockContent(
    List<Block> blocks, {
    Transaction? txn,
  }) async {
    if (blocks.isEmpty) return [];

    final db = txn ?? await database;
    final blockIds = blocks.map((b) => b.id).toList();
    // SQLite takes at most 32 766 parameters in a statement (999 on older
    // builds): the home screen of 50 000 notes asks for more (FR-15.3).
    final result = <Map<String, Object?>>[];
    for (var i = 0; i < blockIds.length; i += maxParameters) {
      final part = blockIds.sublist(
        i,
        (i + maxParameters).clamp(0, blockIds.length),
      );
      result.addAll(
        await db.query(
          'block_content',
          where: 'block_id IN (${List.filled(part.length, '?').join(',')})',
          whereArgs: part,
        ),
      );
    }

    return result.map((row) {
      return BlockContent(
        id: row['id'] as String,
        blockId: row['block_id'] as String,
        content: row['content'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  Future<void> deleteBlockContent(String blockId, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.delete(
      'block_content',
      where: 'block_id = ?',
      whereArgs: [blockId],
    );
    await _deleteFts(db, blockId);
  }

  // ---------------------------------------------------------------------------
  // Full-text search with block-type weighting
  // ---------------------------------------------------------------------------

  /// Searches all block content using FTS5 and ranks results by relevance,
  /// with a multiplier per block type so that matches in headings outrank
  /// matches in plain paragraphs.
  ///
  /// Weighting (applied to bm25, which is negative — more negative = better):
  ///   note title  × 5.0
  ///   heading1    × 4.0
  ///   heading2    × 3.0
  ///   heading3    × 2.5
  ///   listItem, numberedItem × 1.5
  ///   paragraph   × 1.0  (baseline)
  ///   others      × 1.0
  ///
  /// With [noteIds], only blocks of those notes are returned (tag filter).
  /// With [any], a block holding any of the words matches (the words of a
  /// search bar query, FR-8.6, whose notes [noteIds] already chose).
  Future<List<SearchResult>> searchBlocks(
    String query, {
    Set<String>? noteIds,
    bool any = false,
  }) async =>
      _withMediaTitles(await _searchBlocksRaw(query, noteIds, any: any));

  /// For an image or a PDF the indexed text is its OCR / extracted content,
  /// which is no use as a result line, and its note title is the file
  /// reference. Show the file name instead: the text only makes it findable.
  Future<List<SearchResult>> _withMediaTitles(
    List<SearchResult> results,
  ) async {
    bool isMedia(SearchResult r) =>
        attachmentTypes.any((t) => t.name == r.blockType);

    final media = results.where(isMedia).toList();
    if (media.isEmpty) return results;

    final db = await database;
    final ids = media.map((r) => r.blockId).toList();
    final rows = await db.rawQuery(
      'SELECT c.block_id AS block_id, c.content AS content, p.value AS name '
      'FROM block_content c '
      'LEFT JOIN block_property p '
      "ON p.block_id = c.block_id AND p.key = '${BlockPropertyDatabase.keyFileName}' "
      'WHERE c.block_id IN (${List.filled(ids.length, '?').join(',')})',
      ids,
    );
    // The name the user gave it (#251), else its stored file's.
    final nameById = {
      for (final row in rows)
        row['block_id'] as String:
            (row['name'] as String?) ??
            ((row['content'] as String?) ?? '').split('/').last,
    };

    return [
      for (final r in results)
        if (!isMedia(r))
          r
        else
          SearchResult(
            blockId: r.blockId,
            blockType: r.blockType,
            content: nameById[r.blockId] ?? '',
            noteId: r.noteId,
            // At the root the "note" is the media block itself, whose title
            // would be its file reference.
            noteTitle: r.noteId == r.blockId ? '' : r.noteTitle,
          ),
    ];
  }

  /// How many ids go in one `IN (...)`: under the 999 parameters of the
  /// oldest SQLite builds.
  static const maxParameters = 900;

  /// The note a hit belongs to: a note or a folder is its own (in a folder,
  /// its parent is the folder), a block is its note's at any depth (found by
  /// walking up, `block_note`, FR-3.28), a top-level image, PDF or bookmark
  /// is its own, and one in a folder is the folder's.
  static const _noteOf =
      "COALESCE(bn.note_id, CASE WHEN b.type IN ('note', 'folder') "
      "OR b.parent_id IS NULL THEN b.id ELSE b.parent_id END)";

  Future<List<SearchResult>> _searchBlocksRaw(
    String query,
    Set<String>? noteIds, {
    bool any = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];
    if (noteIds != null && noteIds.isEmpty) return [];
    // A filter too large for one statement goes through a temporary table.
    final large = noteIds != null && noteIds.length > maxParameters;
    final noteFilter =
        noteIds == null
            ? ''
            : large
            ? 'AND $_noteOf IN (SELECT id FROM temp.search_filter)'
            : 'AND $_noteOf IN '
                '(${List.filled(noteIds.length, '?').join(',')})';
    final filterArgs = large ? const <String>[] : [...?noteIds];

    // Build a safe prefix-match FTS5 query: each word becomes word*
    final words =
        trimmed
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .map((w) => '${w.replaceAll(RegExp(r'[^\w\u00C0-\u024F]'), '')}*')
            .where((w) => w.length > 1)
            .toList();

    if (words.isEmpty) return [];
    final ftsQuery = words.join(any ? ' OR ' : ' ');

    final db = await database;
    if (large) {
      // One transaction: another search cannot change the table meanwhile.
      return db.transaction((txn) async {
        await txn.execute(
          'CREATE TEMP TABLE IF NOT EXISTS search_filter (id TEXT PRIMARY KEY)',
        );
        await txn.delete('search_filter');
        final batch = txn.batch();
        for (final id in noteIds) {
          batch.insert('search_filter', {'id': id});
        }
        await batch.commit(noResult: true);
        return _runSearch(txn, ftsQuery, noteFilter, filterArgs);
      });
    }
    // One transaction too: `search_hits` is this search's own.
    return db.transaction(
      (txn) => _runSearch(txn, ftsQuery, noteFilter, filterArgs),
    );
  }

  Future<List<SearchResult>> _runSearch(
    DatabaseExecutor db,
    String ftsQuery,
    String noteFilter,
    List<String> filterArgs,
  ) async {
    try {
      // The full-text matches are read once into the temporary table
      // `search_hits` (a CTE read twice would run the full-text query twice:
      // the recursive walk does not reuse it). Without a note filter, only
      // the best 50 go in, and only they are walked up to their note
      // (FR-3.28): a common word matches tens of thousands of blocks. With
      // one, every match needs its note to be filtered.
      const weight = '''
            CASE b.type
              WHEN 'note'      THEN 5.0
              WHEN 'heading1'  THEN 4.0
              WHEN 'heading2'  THEN 3.0
              WHEN 'heading3'  THEN 2.5
              WHEN 'listItem'  THEN 1.5
              WHEN 'numberedItem' THEN 1.5
              ELSE                  1.0
            END''';
      final filtered = noteFilter.isNotEmpty;
      await db.execute(
        'CREATE TEMP TABLE IF NOT EXISTS search_hits '
        '(block_id TEXT PRIMARY KEY, content TEXT, weighted_rank REAL)',
      );
      await db.delete('search_hits');
      await db.rawInsert(
        '''
        INSERT OR IGNORE INTO temp.search_hits
        SELECT fts.block_id, fts.content, bm25(block_content_fts) * $weight
        FROM block_content_fts fts CROSS JOIN block b ON b.id = fts.block_id
        WHERE block_content_fts MATCH ?
        ${filtered ? '' : 'ORDER BY 3 ASC LIMIT 50'}
        ''',
        [ftsQuery],
      );
      final rows = await db.rawQuery('''
        WITH RECURSIVE
        ${NoteTreeSql.blockNote('SELECT block_id FROM temp.search_hits')}
        SELECT
          r.block_id                            AS block_id,
          r.content                             AS content,
          b.type                                AS type,
          $_noteOf AS note_id,
          note_bc.content                       AS note_title,
          r.weighted_rank                       AS weighted_rank
        FROM temp.search_hits r
        CROSS JOIN block b ON b.id = r.block_id
        LEFT JOIN block_note bn ON bn.block_id = b.id
        LEFT JOIN block_content note_bc
               ON note_bc.block_id = $_noteOf
        WHERE 1 = 1 $noteFilter
        ORDER BY weighted_rank ASC
        LIMIT 50
        ''', filterArgs);

      return rows.map((row) {
        return SearchResult(
          blockId: row['block_id'] as String,
          blockType: row['type'] as String,
          content: row['content'] as String,
          noteId: row['note_id'] as String,
          noteTitle: row['note_title'] as String? ?? '',
          rank: (row['weighted_rank'] as num?)?.toDouble(),
        );
      }).toList();
    } catch (_) {
      // Malformed query or other FTS error — return empty rather than crash.
      print("FTS5 not supported");
      final rows = await db.rawQuery(
        '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('SELECT block_id FROM block_content_fts WHERE block_content_fts MATCH ?')}
      SELECT
        block_content_fts.block_id              AS block_id,
        block_content_fts.content               AS content,
        b.type                                  AS type,
        $_noteOf AS note_id,
        note_bc.content                         AS note_title,
        matchinfo(block_content_fts, 'pcnalx')  AS match_info,
        CASE b.type
          WHEN 'note'     THEN 5.0
          WHEN 'heading1' THEN 4.0
          WHEN 'heading2' THEN 3.0
          WHEN 'heading3' THEN 2.5
          WHEN 'listItem' THEN 1.5
          WHEN 'numberedItem' THEN 1.5
          ELSE                 1.0
        END                                     AS type_weight
      FROM block_content_fts
      JOIN block b ON b.id = block_content_fts.block_id
      LEFT JOIN block_note bn ON bn.block_id = b.id
      LEFT JOIN block_content note_bc
            ON note_bc.block_id = $_noteOf
      WHERE block_content_fts MATCH ? $noteFilter
      ORDER BY type_weight DESC
      LIMIT 50;
        ''',
        [ftsQuery, ftsQuery, ...filterArgs],
      );

      return rows.map((row) {
        return SearchResult(
          blockId: row['block_id'] as String,
          blockType: row['type'] as String,
          content: row['content'] as String,
          noteId: row['note_id'] as String,
          noteTitle: row['note_title'] as String? ?? '',
        );
      }).toList();
    }
  }

  // ---------------------------------------------------------------------------
  // Note-link autocomplete
  // ---------------------------------------------------------------------------

  /// Returns note suggestions for the [[ autocomplete overlay.
  ///
  /// Empty [query] → most-recently-updated notes (up to 20).
  /// Non-empty   → FTS search deduplicated by note, up to 10 results.
  /// The current note [excludeNoteId] is omitted when provided.
  Future<List<NoteLinkSuggestion>> searchNotesForLink(
    String query, {
    String? excludeNoteId,
  }) async {
    final db = await database;

    if (query.trim().isEmpty) {
      final rows = await db.rawQuery('''
        SELECT b.id AS note_id, bc.content AS note_title
        FROM block b
        JOIN block_content bc ON bc.block_id = b.id
        WHERE b.type = 'note'
          AND bc.content IS NOT NULL AND bc.content != ''
          ${excludeNoteId != null ? "AND b.id != '$excludeNoteId'" : ''}
        ORDER BY b.updated_at DESC
        LIMIT 20
      ''');
      return rows
          .map(
            (r) => NoteLinkSuggestion(
              noteId: r['note_id'] as String,
              noteTitle: r['note_title'] as String,
            ),
          )
          .toList();
    }

    // Aliases that hold the query come first, listed with their note.
    final wanted = NoteTitles.normalize(query);
    final suggestions = <NoteLinkSuggestion>[];
    final aliases = [
      for (final (id, alias) in await NoteAliases.all(db))
        if (id != excludeNoteId && NoteTitles.normalize(alias).contains(wanted))
          (id, alias),
    ]..sort((a, b) {
      // Those that start with the query before the others.
      final aStarts = NoteTitles.normalize(a.$2).startsWith(wanted) ? 0 : 1;
      final bStarts = NoteTitles.normalize(b.$2).startsWith(wanted) ? 0 : 1;
      return aStarts != bStarts ? aStarts - bStarts : a.$2.compareTo(b.$2);
    });
    if (aliases.isNotEmpty) {
      final titles = {
        for (final r in await db.query(
          'block_content',
          columns: ['block_id', 'content'],
          where: 'block_id IN (${List.filled(aliases.length, '?').join(', ')})',
          whereArgs: [for (final (id, _) in aliases) id],
        ))
          r['block_id'] as String: (r['content'] as String?) ?? '',
      };
      for (final (id, alias) in aliases.take(5)) {
        suggestions.add(
          NoteLinkSuggestion(
            noteId: id,
            noteTitle: alias,
            aliasOf: titles[id] ?? '',
          ),
        );
      }
    }

    // Re-use FTS results and deduplicate by note in Dart.
    final ftsResults = await searchBlocks(query);
    final seen = <String>{};
    for (final r in ftsResults) {
      // Only notes can be linked: a file found by its text is not a note.
      if (attachmentTypes.any((t) => t.name == r.blockType)) {
        continue;
      }
      if (excludeNoteId != null && r.noteId == excludeNoteId) continue;
      if (r.noteTitle.isEmpty) continue;
      if (!seen.contains(r.noteId)) {
        seen.add(r.noteId);
        suggestions.add(
          NoteLinkSuggestion(
            noteId: r.noteId,
            noteTitle: r.noteTitle,
            snippet: r.blockType != 'note' ? r.content : null,
          ),
        );
      }
      if (suggestions.length >= 10) break;
    }
    return suggestions;
  }
}
