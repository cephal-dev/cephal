import 'package:client/services/database/block_database.dart';
import 'package:client/services/factories/id_factory.dart';
import 'package:sqflite/sqflite.dart';

class LinkDatabase {
  LinkDatabase._privateConstructor();
  static final LinkDatabase instance = LinkDatabase._privateConstructor();

  Future<Database> get database async => BlockDatabase.instance.database;

  /// Called by BlockDatabase.onCreate and migrations.
  static Future<void> onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS links (
        id TEXT PRIMARY KEY,
        source_block_id TEXT NOT NULL,
        target_note_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (source_block_id) REFERENCES block(id) ON DELETE CASCADE,
        FOREIGN KEY (target_note_id) REFERENCES block(id) ON DELETE CASCADE
      )
    ''');
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Replaces all outgoing links from [sourceBlockId] with [targetNoteIds].
  /// Pass an empty list to clear all links from that block.
  Future<void> syncLinksForBlock(
    String sourceBlockId,
    List<String> targetNoteIds,
  ) async {
    final db = await database;
    await db.delete(
      'links',
      where: 'source_block_id = ?',
      whereArgs: [sourceBlockId],
    );
    for (final targetId in targetNoteIds) {
      await db.insert('links', {
        'id': IdFactory.generate(),
        'source_block_id': sourceBlockId,
        'target_note_id': targetId,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// Returns the note block ID whose title exactly matches [title], or null.
  Future<String?> getNoteIdByTitle(String title) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT b.id FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type = 'note' AND bc.content = ?
      LIMIT 1
    ''', [title]);
    if (rows.isEmpty) return null;
    return rows.first['id'] as String;
  }
}
