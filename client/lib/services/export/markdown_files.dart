import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_aliases.dart';
import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/markdown_exporter.dart';

/// The workspace as a folder of Markdown files, one per note, each starting
/// with a YAML front matter (FR-11.2, FR-11.7):
///
/// ```
/// ---
/// id: 3f9c...
/// type: note
/// title: "My note"
/// created: 2026-03-02T09:14:00.000Z
/// updated: 2026-11-05T18:02:11.000Z
/// tags: ["project/cephal", "idea"]
/// ---
/// # My note
/// ...
/// ```
///
/// Folders become directories. `[[links]]` and `#tags` stay as typed, so the
/// files open as they are in Obsidian, Logseq or Foam. Images and PDFs are
/// links to the `attachments/` folder of the archive.
class MarkdownFiles {
  MarkdownFiles._();

  /// Folder of the archive that holds the files.
  static const folder = 'notes';

  /// Returns archive path (`notes/Projects/Cephal.md`) → file content.
  static Map<String, String> build(WorkspaceSnapshot snapshot) {
    final files = <String, String>{};
    _directory(snapshot, snapshot.roots, [folder], files);
    return files;
  }

  /// The notes of [blocks] (and of the folders among them) as files under
  /// [dirs] (`['Projects']` → `Projects/Cephal.md`), for an export of one
  /// folder (FR-11.2). The images and PDFs are linked as `attachments/…` next
  /// to the top of [dirs], where the export puts them.
  static Map<String, String> tree(
    WorkspaceSnapshot snapshot,
    List<SnapshotBlock> blocks, {
    List<String> dirs = const [],
  }) {
    final files = <String, String>{};
    _directory(snapshot, blocks, dirs, files);
    return files;
  }

  /// The file name of a note or folder, made safe.
  static String fileName(SnapshotBlock block) => switch (block.type) {
    BlockType.folder => sanitizeName(
      block.content,
      fallback: 'Untitled folder',
    ),
    _ => '${sanitizeName(block.content, fallback: 'Untitled')}.md',
  };

  /// [dirs] is the path from the top of the archive to [blocks]: a note
  /// there reaches `attachments/` with one `../` per directory.
  static void _directory(
    WorkspaceSnapshot snapshot,
    List<SnapshotBlock> blocks,
    List<String> dirs,
    Map<String, String> files,
  ) {
    final used = <String>{};
    String unique(String base, String id, String extension) {
      var name = '$base$extension';
      if (!used.add(name.toLowerCase())) {
        name = '$base-${_shortId(id)}$extension';
        used.add(name.toLowerCase());
      }
      return name;
    }

    for (final block in blocks) {
      switch (block.type) {
        case BlockType.folder:
          final name = unique(
            sanitizeName(block.content, fallback: 'Untitled folder'),
            block.id,
            '',
          );
          _directory(snapshot, block.children, [...dirs, name], files);
        case BlockType.note:
          final name = unique(
            sanitizeName(block.content, fallback: 'Untitled'),
            block.id,
            '.md',
          );
          files[[...dirs, name].join('/')] = note(
            snapshot,
            block,
            depth: dirs.length,
          );
        case BlockType.webbookmark:
          final name = unique(
            '${sanitizeName(_host(block.content), fallback: 'Bookmark')}'
                '-${_shortId(block.id)}',
            block.id,
            '.md',
          );
          files[[...dirs, name].join('/')] = [
            _frontMatter(block, title: block.content, tags: const []),
            '<${block.content}>\n',
          ].join('\n');
        default:
          // Images and PDFs are in `attachments/` and in cephal.json.
          break;
      }
    }
  }

  /// One note: front matter, then the body. [depth] is how many folders deep
  /// the file is from where `attachments/` is, reached with `../`.
  static String note(
    WorkspaceSnapshot snapshot,
    SnapshotBlock note, {
    int depth = 1,
  }) {
    final title = note.content.trim();
    // Every block at any depth, each after its parent (FR-3.28). Indenting
    // the nested ones is the Markdown step of the nesting design (§7).
    final blocks = <SnapshotBlock>[];
    void walk(SnapshotBlock b) {
      blocks.add(b);
      b.children.forEach(walk);
    }

    note.children.forEach(walk);
    final nodes = [for (final c in blocks) _node(c)];

    final refs = <String, String?>{};
    final tags = <String>{};
    for (final child in blocks) {
      tags.addAll(child.tags);
      for (final id in BlockParser.extractBlockRefIds(child.content)) {
        refs[id] = snapshot.byId[id]?.content;
      }
    }

    final prefix = '../' * depth;
    var body = MarkdownExporter.note(
      nodes,
      refs: refs,
      mediaPath: (reference) => '$prefix${Uri.encodeFull(reference)}',
    );
    if (body.isEmpty) body = title.isEmpty ? '' : '# $title\n';

    final sortedTags = tags.toList()..sort();
    final aliases = NoteAliases.decode(
      note.properties[BlockPropertyDatabase.keyAliases],
    );
    return '${_frontMatter(note, title: title, tags: sortedTags, aliases: aliases)}\n$body';
  }

  static String _frontMatter(
    SnapshotBlock block, {
    required String title,
    required List<String> tags,
    List<String> aliases = const [],
  }) {
    // JSON strings are valid YAML double-quoted strings, so they escape
    // quotes, colons and line breaks safely.
    String q(String s) => jsonEncode(s);
    return [
      '---',
      'id: ${block.id}',
      'type: ${block.type.name}',
      'title: ${q(title)}',
      'created: ${block.createdAt.toUtc().toIso8601String()}',
      'updated: ${block.updatedAt.toUtc().toIso8601String()}',
      if (tags.isNotEmpty) 'tags: [${tags.map(q).join(', ')}]',
      if (aliases.isNotEmpty) 'aliases: [${aliases.map(q).join(', ')}]',
      '---',
    ].join('\n');
  }

  static BlockNode _node(SnapshotBlock b) => BlockNode(
    id: b.id,
    parentId: b.parentId,
    type: b.type,
    order: b.order,
    blockContent: BlockContent(
      id: b.id,
      blockId: b.id,
      content: b.content,
      createdAt: b.createdAt,
      updatedAt: b.updatedAt,
    ),
    children: null,
    createdAt: b.createdAt,
    updatedAt: b.updatedAt,
  );

  static String _shortId(String id) =>
      id.replaceAll('-', '').padRight(8, '0').substring(0, 8);

  static String _host(String url) =>
      Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? '';

  /// A title made safe as a file or folder name on every system: no path
  /// separators or reserved characters, no leading / trailing dot or space,
  /// at most 100 characters. [fallback] is used when nothing is left.
  static String sanitizeName(String title, {required String fallback}) {
    var name =
        title
            .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    if (name.length > 100) name = name.substring(0, 100).trim();
    name = name.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (name.isEmpty) return fallback;
    // Windows reserved device names.
    if (RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])$',
      caseSensitive: false,
    ).hasMatch(name)) {
      return '_$name';
    }
    return name;
  }
}
