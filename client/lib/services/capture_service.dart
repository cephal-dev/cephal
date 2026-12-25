import 'dart:async';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/web/web_capture.dart';

import 'package:share_handler/share_handler.dart';
import 'package:sqflite/sqflite.dart';

/// What a capture added, to tell the user.
class CaptureResult {
  int notes = 0;
  int bookmarks = 0;
  int files = 0;
  int skipped = 0;

  /// The blocks of the images, PDFs and files saved, in order: the one
  /// shared alone can be renamed at once (#251).
  final fileIds = <String>[];

  /// Shared pages kept as notes with their text (FR-9.8), counted in
  /// [notes] too.
  int pages = 0;

  /// Shared pages that could not be read, kept as bookmarks; why the last
  /// one failed is in [pageError].
  int unreadPages = 0;
  Object? pageError;

  int get saved => notes + bookmarks + files;
}

/// Capture workflow (FR-4.8, FR-9.2): content that comes from outside the app
/// (system share sheet) lands in an **Inbox** folder, ready to be sorted later.
class CaptureService {
  CaptureService({WebCapture? webCapture}) : _webCapture = webCapture;

  final WebCapture? _webCapture;

  static const inboxName = 'Inbox';
  static const _maxTitleLength = 80;

  // ---------------------------------------------------------------------------
  // Pure helpers
  // ---------------------------------------------------------------------------

  /// Splits shared text into a note title (first non-empty line, without
  /// characters that would break a `[[link]]`) and its remaining lines.
  static ({String title, List<String> paragraphs}) splitText(String text) {
    final lines =
        text
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
    if (lines.isEmpty) return (title: '', paragraphs: const []);

    var title = lines.first.replaceAll(RegExp(r'[\[\]]'), '').trim();
    var rest = lines.skip(1).toList();
    if (title.length > _maxTitleLength) {
      // Keep the whole first line in the body rather than losing text.
      rest = [lines.first, ...rest];
      title = title.substring(0, _maxTitleLength).trim();
    }
    return (title: title, paragraphs: rest);
  }

  // ---------------------------------------------------------------------------
  // Inbox
  // ---------------------------------------------------------------------------

  /// The id of the Inbox folder, created at the root if it does not exist.
  /// It is found by a property, so renaming the folder does not lose it.
  Future<String> ensureInbox() async {
    final db = await BlockDatabase.instance.database;
    final existing = await BlockPropertyDatabase.findBlockWith(
      db,
      BlockPropertyDatabase.keySystem,
      'inbox',
    );
    if (existing != null) return existing;

    final folder = BlockFactory.create(
      type: BlockType.folder,
      id: await BlockDatabase.freeId(db, IdFactory.system('inbox')),
      order: await _nextOrder(db, null),
    );
    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(folder, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: folder.id, content: inboxName),
        folder,
        txn: txn,
      );
      await BlockPropertyDatabase.setValue(
        txn,
        folder.id,
        BlockPropertyDatabase.keySystem,
        'inbox',
      );
    });
    return folder.id;
  }

  // ---------------------------------------------------------------------------
  // Creating content
  // ---------------------------------------------------------------------------

  /// Creates a note from [text] in [parentId] (the Inbox by default): the first
  /// line is the title, the other lines are paragraphs. A title that is already
  /// used gets a `(2)` suffix. Returns the note id.
  Future<String> createNote(String text, {String? parentId}) async {
    final parts = splitText(text);
    final db = await BlockDatabase.instance.database;
    final parent = parentId ?? await ensureInbox();
    final title = await NoteTitles.uniqueTitle(
      db,
      parts.title.isEmpty ? 'Untitled' : parts.title,
    );

    final note = BlockFactory.create(
      type: BlockType.note,
      parent: parent,
      order: await _nextOrder(db, parent),
    );

    final children = <(Block, String)>[
      (
        BlockFactory.create(
          type: BlockType.heading1,
          parent: note.id,
          order: 0,
        ),
        title,
      ),
      for (var i = 0; i < parts.paragraphs.length; i++)
        (
          BlockFactory.create(
            type: BlockType.paragraph,
            parent: note.id,
            order: i + 1.0,
          ),
          parts.paragraphs[i],
        ),
    ];

    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(note, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: note.id, content: title),
        note,
        txn: txn,
      );
      for (final (block, content) in children) {
        await BlockDatabase.instance.insertBlock(block, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: block.id, content: content),
          block,
          txn: txn,
        );
      }
      await TagDatabase.syncTags(txn, {
        for (final (block, content) in children)
          block.id: BlockParser.extractTags(content),
      });
    });

    await _syncLinks(children);
    return note.id;
  }

  /// Adds a web bookmark for [url] in [parentId] (the Inbox by default).
  Future<String> createBookmark(String url, {String? parentId}) async {
    final db = await BlockDatabase.instance.database;
    final parent = parentId ?? await ensureInbox();
    final block = BlockFactory.create(
      type: BlockType.webbookmark,
      parent: parent,
      order: await _nextOrder(db, parent),
    );
    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(block, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: block.id, content: url.trim()),
        block,
        txn: txn,
      );
    });
    return block.id;
  }

  /// Copies the file at [sourcePath] into the app and adds an image, PDF or
  /// file block for it in [parentId] (null = root). Its text (OCR, PDF text,
  /// plain text) is extracted in the background so it becomes searchable.
  /// Returns the block id.
  Future<String> addMedia(
    String sourcePath,
    BlockType type, {
    String? parentId,
    bool index = true,
  }) async {
    assert(type.isAttachment);
    final db = await BlockDatabase.instance.database;
    final reference = await AttachmentStore.instance.import(sourcePath);
    final block = BlockFactory.create(
      type: type,
      parent: parentId,
      order: await _nextOrder(db, parentId),
    );
    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(block, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: block.id, content: reference),
        block,
        txn: txn,
      );
    });
    if (index) unawaited(MediaIndexer.index(block.id, type, reference));
    return block.id;
  }

  // ---------------------------------------------------------------------------
  // Shared content
  // ---------------------------------------------------------------------------

  /// Saves what another app shared into the Inbox: a URL becomes a bookmark,
  /// other text a note, images, PDFs and any other file attachment blocks
  /// (FR-9.12). A page shared by a browser, even with its title beside the
  /// URL ([sharedPage]), becomes a note holding its text (FR-9.8), or a
  /// bookmark when the page cannot be read or [WebCapture.capturesShared]
  /// is off.
  Future<CaptureResult> handleShared(SharedMedia media) async {
    final result = CaptureResult();
    final inbox = await ensureInbox();

    final text = media.content?.trim() ?? '';
    if (text.isNotEmpty) {
      if (sharedPage(text) case final url?) {
        if (await WebCapture.capturesShared()) {
          try {
            await (_webCapture ?? WebCapture()).capture(url, parentId: inbox);
            result.notes++;
            result.pages++;
          } catch (e) {
            result.unreadPages++;
            result.pageError = e;
          }
        }
        if (result.pages == 0) {
          await createBookmark(url, parentId: inbox);
          result.bookmarks++;
        }
      } else {
        await createNote(text, parentId: inbox);
        result.notes++;
      }
    }

    for (final attachment in media.attachments ?? const <SharedAttachment?>[]) {
      if (attachment == null) continue;
      final type = _mediaTypeOf(attachment);
      if (type == null) {
        result.skipped++;
        continue;
      }
      try {
        result.fileIds.add(
          await addMedia(attachment.path, type, parentId: inbox),
        );
        result.files++;
      } catch (_) {
        result.skipped++;
      }
    }
    return result;
  }

  /// The URL of a page shared by a browser, or null when [text] is
  /// something else. Safari shares the URL alone; Firefox and Chrome on iOS
  /// share the URL and the page's title, which the share extension joins
  /// with a line break, in either order. So: one line that is a URL, and at
  /// most two short lines without one beside it. A message that only holds
  /// a link ("Look at this: https://…" on one line) stays a note.
  static String? sharedPage(String text) {
    final lines = [
      for (final line in text.split(RegExp(r'\r?\n')))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    final urls = lines.where(BlockParser.isUrl).toList();
    if (urls.length != 1) return null;
    final others = lines.where((l) => !BlockParser.isUrl(l)).toList();
    if (others.length > 2) return null;
    if (others.any((l) => l.length > 200 || l.contains('://'))) return null;
    return urls.single;
  }

  static BlockType? _mediaTypeOf(SharedAttachment attachment) {
    if (attachment.path.isEmpty) return null;
    if (attachment.type == SharedAttachmentType.image) return BlockType.image;
    return FileKinds.blockTypeFor(attachment.path);
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  /// The order that places a new block after the last child of [parentId].
  Future<double> nextOrder(String? parentId) async =>
      _nextOrder(await BlockDatabase.instance.database, parentId);

  Future<double> _nextOrder(DatabaseExecutor db, String? parentId) async {
    final rows =
        parentId == null
            ? await db.rawQuery(
              'SELECT MAX("order") AS m FROM block WHERE parent_id IS NULL',
            )
            : await db.rawQuery(
              'SELECT MAX("order") AS m FROM block WHERE parent_id = ?',
              [parentId],
            );
    return ((rows.first['m'] as num?)?.toDouble() ?? 0) + 1;
  }

  /// Resolves the `[[links]]` of the new blocks, as the editor does on save.
  Future<void> _syncLinks(List<(Block, String)> children) async {
    final titles = {
      for (final (_, content) in children)
        ...BlockParser.extractLinkTitles(content),
    };
    if (titles.isEmpty) return;
    final idByTitle = await LinkDatabase.instance.getNoteIdsByTitles(
      titles.toList(),
    );
    await LinkDatabase.instance.syncLinksForBlocks({
      for (final (block, content) in children)
        block.id: [
          for (final t in BlockParser.extractLinkTitles(content))
            if (idByTitle[t] != null) idByTitle[t]!,
        ],
    });
  }
}
