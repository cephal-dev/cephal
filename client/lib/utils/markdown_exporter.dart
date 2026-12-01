import 'package:Cephal/models/block.dart';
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

  /// [refs] maps a referenced block id to its text, or to null when that block
  /// no longer exists.
  ///
  /// [mediaPath] rewrites the reference of an image or PDF into the link
  /// written in the Markdown (for a file that is not at the root of the
  /// attachments, e.g. `../attachments/...`); by default it is kept as is.
  static String note(
    List<BlockNode> blocks, {
    Map<String, String?> refs = const {},
    String Function(String reference)? mediaPath,
  }) {
    String media(String reference) => mediaPath?.call(reference) ?? reference;
    String resolve(String text) => text.replaceAllMapped(
      RegExp(r'\(\(([A-Za-z0-9-]+)\)\)'),
      (m) => refs[m.group(1)!] ?? deletedBlock,
    );

    final out = StringBuffer();
    var previousWasList = false;
    var number = 0;
    var wroteTitle = false;

    for (final block in blocks) {
      final raw = (block.blockContent.content ?? '').trim();
      if (raw.isEmpty) continue;

      final isTitle = !wroteTitle;
      wroteTitle = true;

      var isList = false;
      final String line;
      if (block.type != BlockType.numberedItem || isTitle) number = 0;
      if (isTitle) {
        line = '# ${resolve(raw)}';
      } else {
        switch (block.type) {
          case BlockType.heading1:
            line = '# ${resolve(raw)}';
          case BlockType.heading2:
            line = '## ${resolve(raw)}';
          case BlockType.heading3:
            line = '### ${resolve(raw)}';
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
            line = '${++number}. ${resolve(raw)}';
          case BlockType.quote:
            line = '> ${resolve(raw)}';
          case BlockType.code:
            line = '```\n$raw\n```';
          case BlockType.webbookmark:
            line = '<$raw>';
          case BlockType.image:
            line = '![${_fileName(raw)}](${media(raw)})';
          case BlockType.document || BlockType.file:
            line = '[${_fileName(raw)}](${media(raw)})';
          default:
            final ref = BlockParser.wholeBlockRef(raw);
            line =
                ref != null ? '> ${refs[ref] ?? deletedBlock}' : resolve(raw);
        }
      }

      // Consecutive list items stay together; everything else is a paragraph.
      if (out.isNotEmpty) out.write(isList && previousWasList ? '\n' : '\n\n');
      out.write(line);
      previousWasList = isList;
    }

    if (out.isEmpty) return '';
    out.write('\n');
    return out.toString();
  }

  static String _fileName(String reference) => reference.split('/').last;
}
