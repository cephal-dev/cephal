import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/export/markdown_files.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:archive/archive.dart';
import 'package:sqflite/sqflite.dart';

/// A file ready to be saved: its suggested name and its bytes.
class ExportedFile {
  const ExportedFile(this.name, this.bytes, {required this.notes});

  final String name;
  final Uint8List bytes;

  /// How many notes it holds.
  final int notes;

  bool get isZip => name.toLowerCase().endsWith('.zip');
}

/// Exports one note, one folder or the whole workspace as Markdown, apart
/// from a backup (FR-11.2). The files are the ones of the `notes/` folder of
/// a backup (same front matter, same names), so they import back the same.
///
/// - A note alone is one `.md` file. When it holds images or PDFs, it is a
///   `.zip` with the `.md` file and an `attachments/` folder its links point
///   to.
/// - A folder is a `.zip` with a directory of its name, its notes and
///   sub-folders inside, and the `attachments/` folder at the top.
/// - The whole workspace is the same, with every top-level item.
class ItemExport {
  ItemExport._();

  /// What is written at the top of every zip, for whoever opens it.
  static const readme = '''Cephal Markdown export

One .md file per note, folders as directories. Each file starts with a YAML
front matter (id, type, title, created, updated, tags, aliases), then the
note in Markdown: headings, lists, quotes, code, to-dos, [[links]] to other
notes by title and #tags as typed. A quoted block is written as its text.

Images and PDFs are in attachments/, linked from the notes by relative paths.
The files open in any text editor, Obsidian, Logseq or Foam, and can be
imported back into Cephal (drop them on the home screen, or use
"Import Markdown files").
''';

  /// Exports the note or folder [blockId]. Null when it does not exist.
  static Future<ExportedFile?> block(
    DatabaseExecutor db,
    String blockId, {
    AttachmentStore? attachments,
  }) async {
    final snapshot = await WorkspaceSnapshot.read(db);
    final item = snapshot.byId[blockId];
    if (item == null) return null;
    final store = attachments ?? AttachmentStore.instance;

    if (item.type == BlockType.note) {
      final media = _attachmentsOf([item]);
      final name = MarkdownFiles.fileName(item);
      if (media.isEmpty) {
        return ExportedFile(
          name,
          Uint8List.fromList(
            utf8.encode(MarkdownFiles.note(snapshot, item, depth: 0)),
          ),
          notes: 1,
        );
      }
      final files = {name: MarkdownFiles.note(snapshot, item, depth: 0)};
      return _zip(
        '${name.substring(0, name.length - 3)}.zip',
        files,
        media,
        store,
      );
    }

    if (item.type == BlockType.folder) {
      final folderName = MarkdownFiles.fileName(item);
      final files = MarkdownFiles.tree(
        snapshot,
        item.children,
        dirs: [folderName],
      );
      return _zip(
        '$folderName.zip',
        files,
        _attachmentsOf(item.children),
        store,
      );
    }
    return null;
  }

  /// Exports every note and folder of the workspace.
  static Future<ExportedFile> workspace(
    DatabaseExecutor db, {
    AttachmentStore? attachments,
    String name = 'Cephal',
  }) async {
    final snapshot = await WorkspaceSnapshot.read(db);
    return _zip(
      '$name.zip',
      MarkdownFiles.tree(snapshot, snapshot.roots),
      _attachmentsOf(snapshot.roots),
      attachments ?? AttachmentStore.instance,
    );
  }

  /// The files of the images and PDFs in [blocks] and under them.
  static Set<String> _attachmentsOf(List<SnapshotBlock> blocks) {
    final found = <String>{};
    void walk(SnapshotBlock b) {
      if ((b.type == BlockType.image || b.type == BlockType.document) &&
          AttachmentStore.isManaged(b.content)) {
        found.add(b.content);
      }
      b.children.forEach(walk);
    }

    blocks.forEach(walk);
    return found;
  }

  static Future<ExportedFile> _zip(
    String name,
    Map<String, String> files,
    Set<String> media,
    AttachmentStore store,
  ) async {
    final archive = Archive();
    void addText(String path, String text) {
      final bytes = utf8.encode(text);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addText('README.txt', readme);
    files.forEach(addText);
    for (final reference in (media.toList()..sort())) {
      final file = File(store.resolve(reference));
      // A file gone missing leaves a broken link, not a failed export.
      if (!await file.exists()) continue;
      final bytes = await file.readAsBytes();
      archive.addFile(ArchiveFile(reference, bytes.length, bytes));
    }
    final notes = files.keys.where((k) => k.endsWith('.md')).length;
    return ExportedFile(
      name,
      Uint8List.fromList(ZipEncoder().encode(archive)),
      notes: notes,
    );
  }
}
