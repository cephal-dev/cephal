import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/services/media_indexer.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/markdown_parser.dart';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// What an import created, to tell the user.
class ImportResult {
  int notes = 0;
  int folders = 0;

  /// Files and folders that held no Markdown and were left out.
  int skipped = 0;

  /// The first note created, for opening it after a single-file import.
  String? firstNoteId;
}

/// Markdown files and folders to notes and folders (FR-11.3).
///
/// A `.md` file becomes a note (see [MarkdownParser] for how it is read), a
/// folder becomes a folder holding its notes and sub-folders. Images and PDFs
/// that a note links to by a relative path are copied into the app when the
/// file is found next to it; otherwise the link stays in the text.
class MarkdownImporter {
  MarkdownImporter({this.indexMedia = true});

  /// Whether to extract text from the imported images and PDFs in the
  /// background (OCR, PDF text). Tests turn it off.
  final bool indexMedia;

  static const extensions = {'.md', '.markdown', '.mdown', '.mkd'};

  static bool isMarkdownFile(String path) =>
      extensions.contains(p.extension(path).toLowerCase());

  /// Imports [paths] (files and folders) into [parentId] (null = root).
  Future<ImportResult> importPaths(
    List<String> paths, {
    String? parentId,
  }) async {
    final result = ImportResult();
    final batch = _Batch();
    for (final path in paths) {
      try {
        switch (FileSystemEntity.typeSync(path)) {
          case FileSystemEntityType.file when isMarkdownFile(path):
            await _importFile(File(path), parentId, result, batch);
          case FileSystemEntityType.directory:
            await _importDirectory(Directory(path), parentId, result, batch);
          default:
            result.skipped++;
        }
      } catch (_) {
        result.skipped++;
      }
    }
    await _resolveLinks(batch);
    batch.startIndexing(indexMedia);
    // Imported tasks may have due dates (FR-3.22).
    TaskReminders.requestResync();
    return result;
  }

  /// Creates one note from Markdown [source] in [parentId]. [fallbackTitle]
  /// names it when the text has no title; [baseDir] is where relative image
  /// and PDF links are looked for. Returns the note id.
  Future<String> importText(
    String source, {
    String? parentId,
    String fallbackTitle = 'Untitled',
    String? baseDir,
  }) async {
    final batch = _Batch();
    final id = await _createNote(
      source,
      parentId: parentId,
      fallbackTitle: fallbackTitle,
      baseDir: baseDir,
      batch: batch,
    );
    await _resolveLinks(batch);
    batch.startIndexing(indexMedia);
    return id;
  }

  // ---------------------------------------------------------------------------
  // Files and folders
  // ---------------------------------------------------------------------------

  Future<void> _importFile(
    File file,
    String? parentId,
    ImportResult result,
    _Batch batch,
  ) async {
    final source = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    final id = await _createNote(
      source,
      parentId: parentId,
      fallbackTitle: p.basenameWithoutExtension(file.path),
      baseDir: p.dirname(file.path),
      batch: batch,
    );
    result.notes++;
    result.firstNoteId ??= id;
  }

  Future<void> _importDirectory(
    Directory dir,
    String? parentId,
    ImportResult result,
    _Batch batch,
  ) async {
    // A folder of pictures or of tool files is not a folder of notes.
    if (!await _holdsMarkdown(dir)) {
      result.skipped++;
      return;
    }
    final folderId = await _createFolder(p.basename(dir.path), parentId);
    result.folders++;

    final entries =
        await dir.list(followLinks: false).toList()
          ..sort(
            (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
          );
    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (name.startsWith('.')) continue; // .git, .obsidian, ...
      if (entry is File && isMarkdownFile(entry.path)) {
        await _importFile(entry, folderId, result, batch);
      } else if (entry is Directory && await _holdsMarkdown(entry)) {
        await _importDirectory(entry, folderId, result, batch);
      }
    }
  }

  Future<bool> _holdsMarkdown(Directory dir) async {
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      final inHidden = p
          .split(p.relative(e.path, from: dir.path))
          .any((part) => part.startsWith('.'));
      if (!inHidden && e is File && isMarkdownFile(e.path)) return true;
    }
    return false;
  }

  Future<String> _createFolder(String name, String? parentId) async {
    final db = await BlockDatabase.instance.database;
    final id = IdFactory.generate();
    final now = DateTime.now();
    final folder = Block(
      id: id,
      parentId: parentId,
      type: BlockType.folder,
      order: await _nextOrder(db, parentId),
      createdAt: now,
      updatedAt: now,
    );
    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(folder, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: id, content: name),
        folder,
        txn: txn,
      );
    });
    return id;
  }

  // ---------------------------------------------------------------------------
  // One note
  // ---------------------------------------------------------------------------

  Future<String> _createNote(
    String source, {
    required String? parentId,
    required String fallbackTitle,
    required String? baseDir,
    required _Batch batch,
  }) async {
    final parsed = MarkdownParser.parse(source);
    final draft = parsed.asNote(fallbackTitle: fallbackTitle);
    final db = await BlockDatabase.instance.database;
    final title = await NoteTitles.uniqueTitle(db, draft.title);

    final now = DateTime.now();
    final created = parsed.created ?? now;
    final updated = parsed.updated ?? created;

    Block block(BlockType type, String? parent, double order) => Block(
      id: IdFactory.generate(),
      parentId: parent,
      type: type,
      order: order,
      createdAt: created,
      updatedAt: updated,
    );

    final note = block(
      BlockType.note,
      parentId,
      await _nextOrder(db, parentId),
    );

    // The first block of a note is its title.
    final children = <(Block, String)>[
      (block(BlockType.heading1, note.id, 0), title),
    ];
    final media = <(String, BlockType, String)>[];
    // The id of each block of the body, for the ones nested under it
    // (FR-3.28); a file holds none, so its children go to its parent, but a
    // recording keeps its transcript (derived text design §7).
    final made = <String>[];
    for (var j = 0; j < draft.body.length; j++) {
      final item = draft.body[j];
      var type = item.type;
      var text = item.text;
      if (type.isAttachment) {
        final reference = await _copyMedia(item, baseDir);
        if (reference == null) {
          // Not found (or on the web): keep the link as text, do not lose it.
          type = BlockType.paragraph;
          text = item.raw ?? item.text;
        } else {
          text = reference;
        }
      }
      var parent = draft.parents[j];
      while (parent != null &&
          draft.body[parent].type.isAttachment &&
          !draft.body[parent].type.holdsDerivedText) {
        parent = draft.parents[parent];
      }
      if (type == BlockType.table) {
        // A table is a block per column, row and cell (FR-3.24).
        final nodes = TableTree.nodesFor(
          TableModel.parse(text),
          parentId: parent == null ? note.id : made[parent],
          order: children.length.toDouble(),
        );
        made.add(nodes.first.id);
        for (final n in nodes) {
          children.add((
            Block(
              id: n.id,
              parentId: n.parentId,
              type: n.type,
              order: n.order,
              createdAt: created,
              updatedAt: updated,
            ),
            n.blockContent.content ?? '',
          ));
        }
        continue;
      }
      final child = block(
        type,
        parent == null ? note.id : made[parent],
        children.length.toDouble(),
      );
      made.add(child.id);
      children.add((child, text));
      if (type.isAttachment) {
        media.add((child.id, type, text));
      }
    }

    // Links, tags and references are read from the text, as a save does;
    // code is not read.
    String indexed(Block b, String text) =>
        b.type.isVerbatim ||
                b.type.isAttachment ||
                b.type == BlockType.table ||
                b.type == BlockType.tableColumn ||
                b.type == BlockType.tableRow
            ? ''
            : text;

    await db.transaction((txn) async {
      await BlockDatabase.instance.insertBlock(note, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(blockId: note.id, content: title),
        note,
        txn: txn,
      );
      for (final (child, text) in children) {
        await BlockDatabase.instance.insertBlock(child, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: child.id, content: text),
          child,
          txn: txn,
        );
      }
      await TagDatabase.syncTags(txn, {
        for (final (child, text) in children)
          child.id: BlockParser.extractTags(indexed(child, text)),
      });
      await BlockReferenceDatabase.syncRefs(txn, {
        for (final (child, text) in children)
          child.id: BlockParser.extractBlockRefIds(indexed(child, text)),
      });
      // Aliases of the front matter (FR-6.8); one another note already has
      // as a title or an alias is left out.
      final aliases = <String>[];
      for (final alias in parsed.aliases) {
        if (NoteTitles.normalize(alias) == NoteTitles.normalize(title)) {
          continue;
        }
        if (aliases.any(
          (a) => NoteTitles.normalize(a) == NoteTitles.normalize(alias),
        )) {
          continue;
        }
        if (await NoteTitles.findNoteByTitle(txn, alias) != null) continue;
        aliases.add(alias);
      }
      if (aliases.isNotEmpty) {
        await BlockPropertyDatabase.setValue(
          txn,
          note.id,
          BlockPropertyDatabase.keyAliases,
          jsonEncode(aliases),
        );
      }
    });

    batch.linkable.addAll([
      for (final (child, text) in children) (child.id, indexed(child, text)),
    ]);
    batch.media.addAll(media);
    return note.id;
  }

  /// Copies the file a link points to into the app and returns its reference,
  /// or null when it is on the web or cannot be found.
  Future<String?> _copyMedia(ParsedBlock item, String? baseDir) async {
    if (item.isRemote) return null;
    final path =
        p.isAbsolute(item.text)
            ? item.text
            : baseDir == null
            ? null
            : p.normalize(p.join(baseDir, item.text));
    if (path == null || !await File(path).exists()) return null;
    try {
      return await AttachmentStore.instance.import(path);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  /// Resolves the `[[links]]` of everything imported, once every note of the
  /// batch exists: a note may link to one imported after it.
  Future<void> _resolveLinks(_Batch batch) async {
    if (batch.linkable.isEmpty) return;
    final db = await BlockDatabase.instance.database;
    await db.transaction((txn) async {
      for (final (id, text) in batch.linkable) {
        if (BlockParser.extractLinkTitles(text).isEmpty) continue;
        await LinkDatabase.resyncLinks(txn, id, text);
      }
    });
  }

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
}

class _Batch {
  /// (block id, text) of every block that may hold a `[[link]]`.
  final List<(String, String)> linkable = [];

  /// (block id, type, reference) of the images and PDFs to extract text from.
  final List<(String, BlockType, String)> media = [];

  void startIndexing(bool enabled) {
    if (!enabled) return;
    for (final (id, type, reference) in media) {
      unawaited(MediaIndexer.index(id, type, reference));
    }
  }
}
