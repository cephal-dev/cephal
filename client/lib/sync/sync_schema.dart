import 'package:sqflite/sqflite.dart';

/// The side tables of sync (sync design §8.1), schema version 13 (14 for
/// the `dead` and `created_at` columns of `block_clock`), and the
/// triggers that note every change to the synced tables.
///
/// The triggers replace the list of write sites of §6: every `INSERT`,
/// `UPDATE` and `DELETE` on `block`, `block_content` and `block_property`,
/// whoever makes it, writes the id of the block (and the key of a property)
/// into `sync_dirty` / `sync_dirty_property`, in the same transaction, with
/// the time of the write. `SyncRecorder.flush` then compares the live rows
/// with what it last recorded and stamps what changed. While sync is off
/// (no replica id in `sync_meta`) the triggers write nothing.
class SyncSchema {
  SyncSchema._();

  /// Time of the write in milliseconds since the epoch, in SQL.
  static const _now =
      "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";
  static const _on =
      "EXISTS (SELECT 1 FROM sync_meta WHERE key = 'replica_id')";

  static Future<void> onCreate(DatabaseExecutor db) async {
    for (final sql in _tables) {
      await db.execute(sql);
    }
    for (final sql in _triggers) {
      await db.execute(sql);
    }
  }

  /// From version 13: a deleted block keeps its clock row, marked dead.
  static Future<void> upgradeTo14(DatabaseExecutor db) async {
    final columns = {
      for (final r in await db.rawQuery('PRAGMA table_info(block_clock)'))
        r['name'] as String,
    };
    if (!columns.contains('dead')) {
      await db.execute(
        'ALTER TABLE block_clock ADD COLUMN dead INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!columns.contains('created_at')) {
      await db.execute(
        'ALTER TABLE block_clock ADD COLUMN created_at INTEGER NOT NULL '
        'DEFAULT 0',
      );
    }
  }

  static const _tables = [
    'CREATE TABLE IF NOT EXISTS sync_meta '
        '(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS sync_vv '
        '(replica TEXT PRIMARY KEY, stamp TEXT NOT NULL)',
    // What was last recorded of each block, and the stamps of its registers
    // (§4.2). `value` is the content of a block whose content is a plain
    // value (folder name, attachment reference, bookmark URL); text blocks
    // keep theirs in `block_text`. No foreign key: a deleted block keeps its
    // row, `dead`, with its text state and properties (§4.5), so a device
    // always has the values of the stamps it covers.
    '''
    CREATE TABLE IF NOT EXISTS block_clock (
      block_id TEXT PRIMARY KEY,
      parent_id TEXT,
      ord DOUBLE NOT NULL,
      type TEXT NOT NULL,
      value TEXT,
      position_stamp TEXT NOT NULL,
      type_stamp TEXT NOT NULL,
      content_stamp TEXT NOT NULL,
      max_stamp TEXT NOT NULL,
      dead INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX IF NOT EXISTS idx_block_clock_max ON block_clock(max_stamp)',
    'CREATE TABLE IF NOT EXISTS block_text '
        '(block_id TEXT PRIMARY KEY, state BLOB NOT NULL)',
    // One property per (block, key) (§4.4); a NULL value is a removal.
    '''
    CREATE TABLE IF NOT EXISTS property_clock (
      block_id TEXT NOT NULL,
      key TEXT NOT NULL,
      value TEXT,
      stamp TEXT NOT NULL,
      PRIMARY KEY (block_id, key)
    )''',
    'CREATE INDEX IF NOT EXISTS idx_property_clock_stamp '
        'ON property_clock(stamp)',
    'CREATE TABLE IF NOT EXISTS sync_tombstone '
        '(block_id TEXT PRIMARY KEY, stamp TEXT NOT NULL, seen TEXT NOT NULL)',
    'CREATE INDEX IF NOT EXISTS idx_sync_tombstone_stamp '
        'ON sync_tombstone(stamp)',
    'CREATE TABLE IF NOT EXISTS sync_rename '
        '(note_id TEXT NOT NULL, old_title TEXT NOT NULL, stamp TEXT NOT NULL)',
    '''
    CREATE TABLE IF NOT EXISTS sync_peer (
      peer_id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      public_key BLOB NOT NULL,
      vv TEXT,
      last_sync INTEGER,
      last_error TEXT
    )''',
    'CREATE TABLE IF NOT EXISTS attachment_meta '
        '(reference TEXT PRIMARY KEY, size INTEGER NOT NULL, '
        'sha256 TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS sync_dirty '
        '(block_id TEXT PRIMARY KEY, at INTEGER NOT NULL)',
    'CREATE TABLE IF NOT EXISTS sync_dirty_property '
        '(block_id TEXT NOT NULL, key TEXT NOT NULL, at INTEGER NOT NULL, '
        'PRIMARY KEY (block_id, key))',
  ];

  static String _dirty(String id) =>
      'INSERT OR REPLACE INTO sync_dirty(block_id, at) VALUES ($id, $_now);';

  static String _dirtyProperty(String row) =>
      'INSERT OR REPLACE INTO sync_dirty_property(block_id, key, at) '
      'VALUES ($row.block_id, $row.key, $_now);';

  static final _triggers = [
    'CREATE TRIGGER IF NOT EXISTS sync_block_insert AFTER INSERT ON block '
        'WHEN $_on BEGIN ${_dirty('NEW.id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_block_update '
        'AFTER UPDATE OF id, parent_id, "order", type ON block '
        'WHEN $_on AND (OLD.id IS NOT NEW.id OR '
        'OLD.parent_id IS NOT NEW.parent_id OR '
        'OLD."order" IS NOT NEW."order" OR OLD.type IS NOT NEW.type) '
        'BEGIN ${_dirty('OLD.id')} ${_dirty('NEW.id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_block_delete AFTER DELETE ON block '
        'WHEN $_on BEGIN ${_dirty('OLD.id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_content_insert '
        'AFTER INSERT ON block_content '
        'WHEN $_on BEGIN ${_dirty('NEW.block_id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_content_update '
        'AFTER UPDATE OF block_id, content ON block_content '
        'WHEN $_on AND (OLD.block_id IS NOT NEW.block_id OR '
        'OLD.content IS NOT NEW.content) '
        'BEGIN ${_dirty('OLD.block_id')} ${_dirty('NEW.block_id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_content_delete '
        'AFTER DELETE ON block_content '
        'WHEN $_on BEGIN ${_dirty('OLD.block_id')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_property_insert '
        'AFTER INSERT ON block_property '
        'WHEN $_on BEGIN ${_dirtyProperty('NEW')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_property_update '
        'AFTER UPDATE OF block_id, key, value ON block_property '
        'WHEN $_on AND (OLD.block_id IS NOT NEW.block_id OR '
        'OLD.key IS NOT NEW.key OR OLD.value IS NOT NEW.value) '
        'BEGIN ${_dirtyProperty('OLD')} ${_dirtyProperty('NEW')} END',
    'CREATE TRIGGER IF NOT EXISTS sync_property_delete '
        'AFTER DELETE ON block_property '
        'WHEN $_on BEGIN ${_dirtyProperty('OLD')} END',
  ];
}
