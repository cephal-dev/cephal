import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/block_parser.dart';

/// Turns the blocks of a note into Markdown (the text copied by Ctrl/Cmd+C
/// when the whole note is selected).
///
/// - the first block is the title: `# Title`
/// - `heading2` / `heading3`: `##` / `###`; list items: `- `; quotes: `> `
/// - `[[Note]]` links and `#tags` are kept as typed (wiki-link syntax)
/// - a web bookmark is `<url>`, an image `![name](path)`, a PDF `[name](path)`
/// - a block that is only a reference to another block becomes a quote of its
///   text, and a reference inside a sentence is replaced by that text
/// - empty blocks are left out
class MarkdownExporter {
  MarkdownExporter._();

  /// What a reference to a deleted block turns into.
  static const deletedBlock = 'deleted block';

  /// What a secret of the vault is in a file: nothing of it (FR-11.17).
  static const secret = '(secret in the Cephal vault)';

  /// [refs] maps a referenced block id to its text, or to null when that block
  /// no longer exists.
  ///
  /// [mediaPath] rewrites the reference of an image or PDF into the link
  /// written in the Markdown (for a file that is not at the root of the
  /// attachments, e.g. `../attachments/...`); by default it is kept as is.
  /// [table] as a Markdown table, from its blocks among [blocks], the
  /// references in its cells resolved (FR-3.24).
  static String _table(
    BlockNode table,
    List<BlockNode> blocks,
    String Function(String) resolve,
  ) {
    final grid = TableGrid.ofNodes(table, blocks);
    if (grid.rowCount == 0) return '';
    final model = grid.toModel((n) => n);
    for (var r = 0; r < model.cells.length; r++) {
      for (var c = 0; c < model.columns; c++) {
        model.setCell(r, c, resolve(model.cells[r][c]));
      }
    }
    return model.toMarkdown();
  }

  /// The first of [blocks] is the title of the note, unless [titled] is false
  /// (a part of a note, FR-3.34).
  static String note(
    List<BlockNode> blocks, {
    bool titled = true,
    Map<String, String?> refs = const {},
    String Function(String reference)? mediaPath,
  }) {
    String media(String reference) => mediaPath?.call(reference) ?? reference;
    String resolve(String text) => text.replaceAllMapped(
      RegExp(r'\(\(([A-Za-z0-9-]+)\)\)'),
      (m) => refs[m.group(1)!] ?? deletedBlock,
    );

    // How deep each block is nested (FR-3.28): its parent is the note at
    // the top level, the block above it otherwise.
    final depthOf = <String, int>{};
    for (final block in blocks) {
      final parent = block.parentId;
      depthOf[block.id] =
          parent != null && depthOf.containsKey(parent)
              ? depthOf[parent]! + 1
              : 0;
      // A list of to-dos is not written, and is not a level (FR-3.32).
      if (block.type == BlockType.todoList)
        depthOf[block.id] = depthOf[block.id]! - 1;
    }
    // The last numbered sibling's number, by parent.
    final numbers = <String?, int>{};

    final out = StringBuffer();
    var previousWasList = false;
    var wroteTitle = !titled;

    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      // A table's columns, rows and cells are written by their table; a
      // block of a newer version is not written (sync design §7.7).
      if (block.type == BlockType.todoList ||
          block.type.isTablePart ||
          block.type == BlockType.unknown) {
        continue;
      }
      final isTable = block.type == BlockType.table;
      final raw =
          isTable
              ? _table(block, blocks, resolve)
              : (block.blockContent.content ?? '').trim();
      if (raw.isEmpty) continue;
      final depth = depthOf[block.id]!;
      final hasChildren =
          !isTable &&
          i + 1 < blocks.length &&
          depthOf[blocks[i + 1].id]! > depth;

      final isTitle = !wroteTitle;
      wroteTitle = true;
      // Markdown nests list items only: a nested block, or one with
      // children, is written as one (nesting design §7.1).
      final nested = !isTitle && (depth > 0 || hasChildren);
      final item = nested ? '- ' : '';

      var isList = nested;
      final String line;
      final parentKey = depth == 0 ? null : block.parentId;
      if (block.type != BlockType.numberedItem || isTitle) {
        numbers.remove(parentKey);
      }
      if (isTitle) {
        line = '# ${resolve(raw)}';
      } else {
        switch (block.type) {
          case BlockType.heading1:
            line = '$item# ${resolve(raw)}';
          case BlockType.heading2:
            line = '$item## ${resolve(raw)}';
          case BlockType.heading3:
            line = '$item### ${resolve(raw)}';
          case BlockType.listItem:
            isList = true;
            line = '- ${resolve(raw)}';
          case BlockType.todoItem:
            isList = true;
            line = '- [ ] ${resolve(raw)}';
          case BlockType.todoDone:
            isList = true;
            line = '- [x] ${resolve(raw)}';
          case BlockType.numberedItem:
            isList = true;
            final n = (numbers[parentKey] ?? 0) + 1;
            numbers[parentKey] = n;
            line = '$n. ${resolve(raw)}';
          case BlockType.quote:
            line = '$item> ${resolve(raw)}';
          // Code and files under a list item are its content: no marker.
          case BlockType.code:
            line = '```\n$raw\n```';
          // A query is kept as its text, never its result (FR-8.6).
          case BlockType.query:
            line = '```query\n$raw\n```';
          // A table is written as a Markdown table (FR-3.24).
          case BlockType.table:
            line = raw;
          // Only the vault says which: an export holds no secret.
          case BlockType.vaultRef:
            line = '$item$secret';
          case BlockType.webbookmark:
            line = '$item<$raw>';
          case BlockType.image:
            line = '![${_fileName(raw)}](${media(raw)})';
          case BlockType.document || BlockType.file || BlockType.audio:
            line = '[${_fileName(raw)}](${media(raw)})';
          default:
            final ref = BlockParser.wholeBlockRef(raw);
            line =
                item +
                (ref != null ? '> ${refs[ref] ?? deletedBlock}' : resolve(raw));
        }
      }

      // Consecutive list items stay together; everything else is a paragraph.
      if (out.isNotEmpty) out.write(isList && previousWasList ? '\n' : '\n\n');
      final indent = '    ' * depth;
      out.write(
        depth == 0 ? line : line.split('\n').map((l) => '$indent$l').join('\n'),
      );
      previousWasList = isList;
    }

    if (out.isEmpty) return '';
    out.write('\n');
    return out.toString();
  }

  static String _fileName(String reference) => reference.split('/').last;
}
