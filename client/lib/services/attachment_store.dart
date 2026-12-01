import 'dart:async';
import 'dart:io';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/factories/id_factory.dart';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Owns the copies of images, PDFs and other files added to Cephal (FR-2.11, FR-2.12).
///
/// A media block stores a **relative** reference (`attachments/<id>/<name>`)
/// so that it survives a change of the app container path (e.g. iOS updates).
/// Use [resolve] to get a real file path for display.
class AttachmentStore {
  AttachmentStore(this.baseDir);

  /// Folder that contains the `attachments/` directory (next to the database).
  final String baseDir;

  static const folderName = 'attachments';

  /// Set once at startup by [init].
  static late AttachmentStore instance;

  static Future<void> init() async {
    instance = AttachmentStore(await getDatabasesPath());
  }

  /// Whether [reference] points inside the store (as opposed to a legacy
  /// absolute path).
  static bool isManaged(String reference) =>
      reference.startsWith('$folderName/');

  /// Whether [reference] is exactly `attachments/<id>/<name>` with no `.`,
  /// `..`, separator or empty segment: a reference from another device
  /// (sync, §7.6) is written to and read from only when it is.
  static bool isSafeReference(String reference) {
    final parts = reference.split('/');
    if (parts.length != 3 || parts.first != folderName) return false;
    for (final part in parts.skip(1)) {
      if (part.isEmpty || part == '.' || part == '..') return false;
      if (part.contains('\\') || part.contains('\u0000')) return false;
    }
    return true;
  }

  static final _arrived = StreamController<String>.broadcast();

  /// References whose file has just arrived from another device (sync):
  /// the image and PDF blocks waiting for it show it.
  static Stream<String> get arrived => _arrived.stream;

  static void notifyArrived(String reference) => _arrived.add(reference);

  /// Whether the file of [reference] is here. A legacy absolute path
  /// counts as here: it is not the sync's to fetch.
  bool has(String reference) =>
      !isManaged(reference) || File(resolve(reference)).existsSync();

  /// Absolute path of [reference]. Legacy absolute paths are returned as is.
  String resolve(String reference) =>
      isManaged(reference) ? p.join(baseDir, reference) : reference;

  /// Copies [sourcePath] into the store and returns the relative reference to
  /// store in the block. The original file name is kept as the last segment.
  Future<String> import(String sourcePath) async {
    final name = p.basename(sourcePath);
    final reference = p.posix.join(folderName, IdFactory.generate(), name);
    final target = File(p.join(baseDir, reference));
    await target.parent.create(recursive: true);
    await File(sourcePath).copy(target.path);
    return reference;
  }

  /// Deletes the file for [reference] unless another block still uses it.
  Future<void> deleteIfUnreferenced(
    DatabaseExecutor db,
    String reference,
  ) async {
    if (!isManaged(reference)) return;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM block_content WHERE content = ?',
      [reference],
    );
    if ((rows.first['n'] as int) > 0) return;
    // A file of something in the trash stays until it is purged (FR-2.13).
    final trashed = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM trash_attachment WHERE reference = ?',
      [reference],
    );
    if ((trashed.first['n'] as int) > 0) return;

    final file = File(resolve(reference));
    if (await file.exists()) await file.delete();
    final dir = file.parent;
    if (await dir.exists() && (await dir.list().isEmpty)) await dir.delete();
  }

  /// Managed references used by [blockId] and all its descendants. Call this
  /// **before** deleting the subtree.
  static Future<List<String>> referencesInSubtree(
    DatabaseExecutor db,
    String blockId,
  ) async {
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE subtree AS (
        SELECT id FROM block WHERE id = ?
        UNION ALL
        SELECT b.id FROM block b INNER JOIN subtree s ON b.parent_id = s.id
      )
      SELECT DISTINCT bc.content AS content FROM block b
      JOIN subtree s ON s.id = b.id
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type IN $attachmentTypesSql AND bc.content LIKE ?
    ''',
      [blockId, '$folderName/%'],
    );
    return [for (final r in rows) r['content'] as String];
  }

  /// Copies media blocks that still point to an external absolute path into
  /// the store and rewrites their content. Missing files are left untouched.
  /// Returns the number of migrated blocks.
  Future<int> migrateLegacy(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      SELECT bc.id AS id, bc.content AS content FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type IN $attachmentTypesSql
        AND bc.content IS NOT NULL AND bc.content != ''
        AND bc.content NOT LIKE '$folderName/%'
    ''');

    var migrated = 0;
    for (final row in rows) {
      final path = row['content'] as String;
      if (!await File(path).exists()) continue;
      final reference = await import(path);
      await db.update(
        'block_content',
        {
          'content': reference,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      migrated++;
    }
    return migrated;
  }
}
