import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';

/// The size and SHA-256 of an attachment file.
class FileMeta {
  const FileMeta({required this.size, required this.sha256});

  final int size;

  /// 32 bytes.
  final Uint8List sha256;
}

/// The attachment files of a sync session (sync design §7.6): which ones
/// this device lacks, serving one to the other device, and receiving one in
/// a partial file that outlives the session, moved into place once its hash
/// matches.
///
/// References are immutable (`attachments/<uuid>/<name>`), so a reference
/// names one content for ever: a partial file is resumed by its length
/// alone, and the hash is checked once it is whole.
class AttachmentFiles {
  AttachmentFiles(this.db, this.store);

  final DatabaseExecutor db;
  final AttachmentStore store;

  /// The size of a chunk on the wire.
  static const chunkSize = 256 * 1024;

  /// Next to `attachments/`, so that a backup or an export never takes a
  /// partial file.
  static const partialFolder = '.sync_partial';

  static const _media = attachmentTypesSql;

  /// The references of live image, PDF and file blocks whose file is not here. A
  /// file whose block is deleted is not asked for.
  Future<List<String>> missing() async {
    final rows = await db.rawQuery('''
      SELECT DISTINCT bc.content AS content FROM block b
      JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type IN $_media AND bc.content LIKE '${AttachmentStore.folderName}/%'
      ORDER BY bc.content
    ''');
    return [
      for (final row in rows)
        if (row['content'] case final String reference
            when AttachmentStore.isSafeReference(reference) &&
                !store.has(reference))
          reference,
    ];
  }

  /// Whether this device may send the file of [reference]: a safe
  /// reference that a live block or the trash uses. Nothing else of the
  /// disk is ever read for the other device.
  Future<bool> _servable(String reference) async {
    if (!AttachmentStore.isSafeReference(reference)) return false;
    final live = await db.rawQuery(
      '''
      SELECT 1 FROM block b JOIN block_content bc ON bc.block_id = b.id
      WHERE b.type IN $_media AND bc.content = ? LIMIT 1
    ''',
      [reference],
    );
    if (live.isNotEmpty) return true;
    final trashed = await db.rawQuery(
      'SELECT 1 FROM trash_attachment WHERE reference = ? LIMIT 1',
      [reference],
    );
    return trashed.isNotEmpty;
  }

  /// The size and hash of a file to send, or null when this device cannot
  /// send it. The hash is kept in `attachment_meta` for the next time.
  Future<FileMeta?> meta(String reference) async {
    if (!await _servable(reference)) return null;
    final file = File(store.resolve(reference));
    if (!await file.exists()) return null;
    final size = await file.length();
    final cached = await db.query(
      'attachment_meta',
      where: 'reference = ?',
      whereArgs: [reference],
    );
    if (cached.isNotEmpty && cached.first['size'] == size) {
      return FileMeta(
        size: size,
        sha256: _unhex(cached.first['sha256'] as String),
      );
    }
    final digest = await sha256.bind(file.openRead()).first;
    await _remember(reference, size, digest.bytes);
    return FileMeta(size: size, sha256: Uint8List.fromList(digest.bytes));
  }

  Future<void> _remember(String reference, int size, List<int> hash) =>
      db.insert('attachment_meta', {
        'reference': reference,
        'size': size,
        'sha256': _hex(hash),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// The file of [reference] from [offset], in chunks of [chunkSize].
  Stream<Uint8List> read(String reference, int offset) async* {
    final file = await File(store.resolve(reference)).open();
    try {
      await file.setPosition(offset);
      while (true) {
        final chunk = await file.read(chunkSize);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      await file.close();
    }
  }

  /// The partial file of [reference] while it is received.
  File partial(String reference) => File(
    p.join(
      store.baseDir,
      partialFolder,
      sha256.convert(utf8.encode(reference)).toString(),
    ),
  );

  /// How much of [reference] is already here, from an earlier session.
  Future<int> received(String reference) async {
    final file = partial(reference);
    return await file.exists() ? await file.length() : 0;
  }

  /// Opens the partial file of [reference] to add to it from [offset]
  /// (what [received] said, or 0 to start again).
  Future<RandomAccessFile> openPartial(String reference, int offset) async {
    final file = partial(reference);
    await file.parent.create(recursive: true);
    final out = await file.open(mode: FileMode.append);
    if (offset != await out.length()) {
      await out.truncate(offset);
      await out.setPosition(offset);
    }
    return out;
  }

  /// Moves the whole partial file of [reference] into place if its size and
  /// hash are [meta]'s, and tells the blocks waiting for it. A file that
  /// does not match is deleted, so the next session starts it again.
  Future<bool> complete(String reference, FileMeta meta) async {
    final file = partial(reference);
    final size = await file.length();
    final digest = await sha256.bind(file.openRead()).first;
    if (size != meta.size || !_equal(digest.bytes, meta.sha256)) {
      await file.delete();
      return false;
    }
    final target = File(store.resolve(reference));
    await target.parent.create(recursive: true);
    await file.rename(target.path);
    await _remember(reference, size, digest.bytes);
    AttachmentStore.notifyArrived(reference);
    return true;
  }

  /// Drops the partial file of [reference].
  Future<void> discard(String reference) async {
    final file = partial(reference);
    if (await file.exists()) await file.delete();
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _hex(List<int> bytes) =>
      [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

  static Uint8List _unhex(String hex) => Uint8List.fromList([
    for (var i = 0; i + 1 < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}
