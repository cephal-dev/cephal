import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/sample_content.dart';
import 'package:Cephal/sync/sync_schema.dart';

import 'package:flutter/foundation.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class BlockDatabase {
  // Singleton
  BlockDatabase._privateConstructor();
  static final BlockDatabase instance = BlockDatabase._privateConstructor();

  static Database? _database;

  /// Current schema version; a backup made by a newer one cannot be restored.
  static const schemaVersion = 15;

  /// File name of the database inside the databases folder.
  static const fileName = 'pkm_database.db';

  /// Closes the connection; the next access reopens (and migrates) the file.
  /// Used by the restore of a backup (FR-11.4), which swaps the file.
  Future<void> close() async {
    final db = _database;
    _database = null;
    await db?.close();
  }

  /// Lets tests run the singleton services against an in-memory database.
  @visibleForTesting
  static void useDatabaseForTesting(Database? database) => _database = database;

  /// Whether this launch created the database: the app's first launch on
  /// this device (or after its data was deleted).
  bool createdNow = false;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), fileName);
    var isNew = false;
    final db = await openDatabase(
      path,
      version: schemaVersion,
      onConfigure: _onConfigure,
      onCreate: (db, version) async {
        await onCreate(db, version);
        isNew = true;
      },
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );

    createdNow = isNew;
    // First launch only: an existing user never gets it back after deleting it.
    if (isNew) {
      try {
        // Written in the system language: no choice was saved yet.
        final language =
            PlatformDispatcher.instance.locale.languageCode == 'fr'
                ? 'fr'
                : 'en';
        await SampleContent.seed(db, language: language);
      } catch (e) {
        debugPrint('Sample content failed: $e');
      }
    }
    return db;
  }

  /// Write-ahead logging makes a commit cost well under a millisecond instead
  /// of a full `fsync` (about 20 ms on a typical disk), which matters because
  /// most actions write several rows. `synchronous = NORMAL` can lose the last
  /// transactions on power loss but never corrupts the database.
  static Future<void> _onConfigure(Database db) async {
    try {
      await db.rawQuery('PRAGMA journal_mode = WAL');
      await db.execute('PRAGMA synchronous = NORMAL');
    } catch (_) {
      // Keep the default journal mode if the platform refuses the pragma.
    }
  }

  /// Migrations
  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      // Drop the old incorrectly-defined FTS table (wrong content= reference
      // and wrong rowid mapping). Recreate with the correct schema and
      // re-index all existing block_content rows so old notes are searchable.
      await db.execute('DROP TABLE IF EXISTS blocks_content_fts');
      await db.execute('DROP TABLE IF EXISTS block_content_fts');
      await BlockContentDatabase.createFtsTable(db);

      final rows = await db.query(
        'block_content',
        columns: ['block_id', 'content'],
      );
      for (final row in rows) {
        await db.rawInsert(
          'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
          [row['content'] ?? '', row['block_id']],
        );
      }
    }
    if (oldVersion < 3) {
      await LinkDatabase.onCreate(db, newVersion);
    }
    if (oldVersion < 4) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_block_parent_id ON block(parent_id)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_block_type ON block(type)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_block_content_block_id ON block_content(block_id)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_links_source ON links(source_block_id)',
      );
    }
    if (oldVersion < 5) {
      // Note titles must be unique (FR-2.6).
      await NoteTitles.dedupeExisting(db);
    }
    if (oldVersion < 7) {
      // The block_property table was declared but never created.
      await BlockPropertyDatabase.onCreate(db, newVersion);
    }
    if (oldVersion < 8) {
      // Block references (FR-5.10 to FR-5.14).
      await BlockReferenceDatabase.onCreate(db, newVersion);
      await BlockReferenceDatabase.backfill(db);
    }
    if (oldVersion < 9) {
      // The trash (FR-2.13).
      await TrashService.onCreate(db, newVersion);
    }
    if (oldVersion < 10) {
      // Version history of notes (FR-2.14).
      await NoteVersions.onCreate(db, newVersion);
    }
    if (oldVersion < 11) {
      // Vectors of the semantic search (FR-7.8), filled in the background.
      await SemanticIndex.onCreate(db, newVersion);
    }
    if (oldVersion < 12) {
      // Links by their target: backlinks and the graph (FR-5.8, FR-8.x).
      await LinkDatabase.onCreate(db, newVersion);
    }
    if (oldVersion < 13) {
      // Sync side tables and the triggers that note changes (FR-12.x); they
      // stay empty until sync is turned on.
      await SyncSchema.onCreate(db);
    } else if (oldVersion < 14) {
      // A deleted block keeps what was last known of it (sync design §4.5).
      await SyncSchema.upgradeTo14(db);
    }
    if (oldVersion >= 11 && oldVersion < 15) {
      // Semantic search by passages of notes, not one vector per block.
      await SemanticIndex.upgradeTo15(db);
    }
    if (oldVersion < 6) {
      // Tags (FR-6.x): index the tags already typed in existing blocks.
      await TagDatabase.onCreate(db, newVersion);
      await TagDatabase.backfill(db);
    }
  }

  /// Called on first install
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE block (
        id TEXT PRIMARY KEY,
        parent_id TEXT,
        type TEXT DEFAULT 'paragraph',
        "order" DOUBLE NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_parent_id ON block(parent_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_type ON block(type)',
    );

    await BlockContentDatabase.onCreate(db, version);
    await LinkDatabase.onCreate(db, version);
    await TagDatabase.onCreate(db, version);
    await BlockPropertyDatabase.onCreate(db, version);
    await BlockReferenceDatabase.onCreate(db, version);
    await TrashService.onCreate(db, version);
    await NoteVersions.onCreate(db, version);
    await SemanticIndex.onCreate(db, version);
    await SyncSchema.onCreate(db);

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_content_block_id ON block_content(block_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_links_source ON links(source_block_id)',
    );
  }

  /// [id] if no block and no trash item uses it, otherwise a new random
  /// id. For the fixed ids of `IdFactory.named`: a block made again after
  /// its first one went to the trash must not collide with it on restore.
  static Future<String> freeId(DatabaseExecutor db, String id) async {
    final rows = await db.rawQuery(
      'SELECT 1 FROM block WHERE id = ?1 '
      'UNION ALL SELECT 1 FROM trash_item WHERE block_id = ?1 LIMIT 1',
      [id],
    );
    return rows.isEmpty ? id : IdFactory.generate();
  }

  Future<void> insertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.insert('block', {
      'id': block.id,
      'parent_id': block.parentId,
      'type': block.type.name,
      'order': block.order,
      'created_at': block.createdAt.millisecondsSinceEpoch,
      'updated_at': block.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    await db.update(
      'block',
      {
        'type': block.type.name,
        'order': block.order,
        'parent_id': block.parentId,
        'updated_at': block.updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [block.id],
    );
  }

  Future<void> upsertBlock(Block block, {Transaction? txn}) async {
    final db = txn ?? await database;
    final exists = await db.query(
      'block',
      where: 'id = ?',
      whereArgs: [block.id],
    );
    if (exists.isEmpty) {
      await insertBlock(block, txn: txn);
    } else {
      await updateBlock(block, txn: txn);
    }
  }

  Future<void> deleteBlock(String blockId, {Transaction? txn}) async {
    final db = txn ?? await database;
    // Clean up FTS before the cascade removes block_content.
    await db.rawDelete('DELETE FROM block_content_fts WHERE block_id = ?', [
      blockId,
    ]);
    await db.delete('block', where: 'id = ?', whereArgs: [blockId]);
  }

  /// Deletes [blockId] and ALL its descendants (any depth) in a single
  /// transaction. block_content rows are removed via ON DELETE CASCADE.
  /// FTS entries are cleaned manually for every descendant since the FTS
  /// virtual table is not covered by the CASCADE.
  Future<void> deleteBlockWithChildren(String blockId) async {
    final db = await database;
    await db.transaction((txn) async {
      // Collect ALL descendant IDs (including blockId itself) via recursive CTE.
      final rows = await txn.rawQuery(
        '''
        WITH RECURSIVE subtree AS (
          SELECT id FROM block WHERE id = ?
          UNION ALL
          SELECT b.id FROM block b
          INNER JOIN subtree s ON b.parent_id = s.id
        )
        SELECT id FROM subtree
      ''',
        [blockId],
      );

      final allIds = rows.map((r) => r['id'] as String).toList();

      // Clean FTS for every node in the subtree.
      for (final id in allIds) {
        await txn.rawDelete(
          'DELETE FROM block_content_fts WHERE block_id = ?',
          [id],
        );
      }

      // Delete all block rows (block_content cascades automatically).
      for (final id in allIds) {
        await txn.delete('block', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  /// Every block of the note [noteId], at any depth (FR-3.28), in document
  /// order: a block's children come right after it. A block's `parentId` is
  /// the note for a top-level block, its parent block otherwise.
  Future<List<Block>> getBlocksByNoteId(String noteId) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
      SELECT b.* FROM note_blocks nb CROSS JOIN block b ON b.id = nb.id
      -- Two devices can pick one order (sync design §4.2): the id decides.
      ORDER BY b."order" ASC, b.id ASC
    ''',
      [noteId],
    );

    return documentOrder(
      noteId,
      result.map((row) {
        return Block(
          id: row['id'] as String,
          parentId: row['parent_id'] as String,
          type: BlockType.values.firstWhere(
            (e) => e.name == row['type'],
            orElse: () => BlockType.paragraph,
          ),
          order: row['order'] as double,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row['updated_at'] as int,
          ),
        );
      }).toList(),
    );
  }

  /// [blocks] (already in sibling order) as a depth-first walk from
  /// [noteId]: each block followed by its children. A block whose parent is
  /// not among them is read as top level, so none is lost.
  static List<Block> documentOrder(String noteId, List<Block> blocks) =>
      NoteTree.documentOrder(
        noteId,
        blocks,
        id: (b) => b.id,
        parent: (b) => b.parentId,
      );

  /// The note [blockId] is in, at any depth (FR-3.28): a note is its own, a
  /// block outside any note (a home-level image) has none.
  static Future<String?> noteIdOf(DatabaseExecutor db, String blockId) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.blockNote('?')}
      SELECT note_id FROM block_note
      UNION ALL
      SELECT id FROM block WHERE id = ? AND type = 'note'
    ''',
      [blockId, blockId],
    );
    return rows.isEmpty ? null : rows.first['note_id'] as String?;
  }

  Future<List<Block>> listRootBlocks() async {
    final db = await database;
    final result = await db.query('block', where: "parent_id IS NULL");
    return result.map((row) {
      return Block(
        id: row['id'] as String,
        parentId: row['parent_id'] as String?,
        type: BlockType.values.byName(row['type'] as String),
        order: row['order'] as double,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  static Block _homeBlock(Map<String, Object?> row) => Block(
    id: row['id'] as String,
    parentId: row['parent_id'] as String?,
    type: BlockType.values.byName(row['type'] as String),
    order: row['order'] as double,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
  );

  static const _homeTypes =
      "'note', 'folder', 'webbookmark', 'image', 'document', 'file'";

  /// The notes, folders, bookmarks, images and PDFs right inside [parentId]
  /// (null: the root), in order. One level only: the home screen shows one
  /// folder at a time, and reading every note of a large workspace to show a
  /// few dozen items took seconds (FR-15.3).
  Future<List<Block>> listChildHomeBlocks(String? parentId) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT * FROM block WHERE '
      '${parentId == null ? 'parent_id IS NULL' : 'parent_id = ?'} '
      'AND type IN ($_homeTypes) ORDER BY "order" ASC',
      [if (parentId != null) parentId],
    );
    return rows.map(_homeBlock).toList();
  }

  /// The home-level blocks among [ids], in order.
  Future<List<Block>> listHomeBlocksByIds(Iterable<String> ids) async {
    final db = await database;
    final list = ids.toList();
    final out = <Block>[];
    for (var i = 0; i < list.length; i += 900) {
      final part = list.sublist(i, (i + 900).clamp(0, list.length));
      final rows = await db.rawQuery(
        'SELECT * FROM block WHERE id IN '
        '(${List.filled(part.length, '?').join(',')}) '
        'AND type IN ($_homeTypes)',
        part,
      );
      out.addAll(rows.map(_homeBlock));
    }
    out.sort((a, b) => a.order.compareTo(b.order));
    return out;
  }

  /// Loads all home-level blocks (note, folder, webbookmark, image, documents) at any nesting
  /// depth so that [BlockNode.buildRootNodes] can assemble the full tree.
  Future<List<Block>> listHomeBlocks() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT * FROM block
      WHERE type IN ('note', 'folder', 'webbookmark', 'image', 'document', 'file')
      ORDER BY "order" ASC
    ''');
    return result.map((row) {
      return Block(
        id: row['id'] as String,
        parentId: row['parent_id'] as String?,
        type: BlockType.values.byName(row['type'] as String),
        order: row['order'] as double,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] as int,
        ),
      );
    }).toList();
  }

  /// Fetches a single block by its ID, or null if not found.
  Future<Block?> getBlockById(String id) async {
    final db = await database;
    final result = await db.query('block', where: 'id = ?', whereArgs: [id]);
    if (result.isEmpty) return null;
    final row = result.first;
    return Block(
      id: row['id'] as String,
      parentId: row['parent_id'] as String?,
      type: BlockType.values.byName(row['type'] as String),
      order: row['order'] as double,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    );
  }

  /// The last change under each of [ids]: the latest `updated_at` of the
  /// blocks right under it and of their text (FR-4.7). Typing in a note
  /// changes its blocks, not the row of the note. Ids with no child are left
  /// out.
  Future<Map<String, DateTime>> lastChildChanges(List<String> ids) async {
    final db = await database;
    final result = <String, DateTime>{};
    // SQLite caps the number of parameters of a query.
    const chunk = 500;
    for (var i = 0; i < ids.length; i += chunk) {
      final part = ids.sublist(i, (i + chunk).clamp(0, ids.length));
      final marks = List.filled(part.length, '?').join(', ');
      final rows = await db.rawQuery('''
        SELECT b.parent_id AS id,
               MAX(MAX(b.updated_at, COALESCE(bc.updated_at, 0))) AS changed
        FROM block b
        LEFT JOIN block_content bc ON bc.block_id = b.id
        WHERE b.parent_id IN ($marks)
        GROUP BY b.parent_id
      ''', part);
      for (final row in rows) {
        final changed = row['changed'] as int?;
        if (changed == null) continue;
        result[row['id'] as String] = DateTime.fromMillisecondsSinceEpoch(
          changed,
        );
      }
    }
    return result;
  }

  /// Moves [blockId] under [newParentId] (null = root) and places it at the
  /// end of the destination's children by assigning a new order value.
  Future<void> updateBlockParent(String blockId, String? newParentId) async {
    final db = await database;

    // Compute order so the block lands at the end of the destination.
    final orderResult =
        newParentId != null
            ? await db.rawQuery(
              'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
              [newParentId],
            )
            : await db.rawQuery(
              'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL',
            );
    final maxOrder = (orderResult.first['m'] as double?) ?? 0.0;

    await db.update(
      'block',
      {
        'parent_id': newParentId,
        'order': maxOrder + 1.0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [blockId],
    );
  }
}
