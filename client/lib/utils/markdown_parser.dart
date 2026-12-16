import 'dart:convert';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/file_kinds.dart';

/// One block read from Markdown.
class ParsedBlock {
  const ParsedBlock(this.type, this.text, {this.raw, this.alt});

  final BlockType type;

  /// The text of the block. For an [BlockType.image], [BlockType.document] or
  /// [BlockType.file] it is the path or URL written in the link, with
  /// `%20`-style escapes decoded.
  final String text;

  /// The Markdown line the block was read from (set for images, PDFs and files, so
  /// that a file that cannot be found is kept as text instead of lost).
  final String? raw;

  /// The alt text of an image.
  final String? alt;

  /// Whether [text] is a link to something that is not a file on this device.
  bool get isRemote => RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text);

  @override
  String toString() => 'ParsedBlock(${type.name}, $text)';

  @override
  bool operator ==(Object other) =>
      other is ParsedBlock && other.type == type && other.text == text;

  @override
  int get hashCode => Object.hash(type, text);
}

/// A Markdown document read into Cephal blocks (FR-11.3).
///
/// One line is one block, as in Cephal's own export: a paragraph is a single
/// line, consecutive list items or quote lines are separate blocks. An
/// indented list item is nested under the item above it ([ParsedMarkdown.
/// parents], FR-3.28); other nesting (quotes inside quotes) is flattened;
/// inline styles
/// (bold, italic, code, strikethrough, highlight, named links) are left as
/// typed, which is how Cephal stores them too (FR-3.13, FR-3.26).
class ParsedMarkdown {
  ParsedMarkdown({
    required this.blocks,
    List<int?>? parents,
    this.frontMatter = const {},
    this.hasFrontMatter = false,
  }) : parents = parents ?? List<int?>.filled(blocks.length, null);

  final List<ParsedBlock> blocks;

  /// For each block, the index in [blocks] of the block it is nested under
  /// (an indented list item, FR-3.28), or null at the top level.
  final List<int?> parents;

  /// The YAML front matter as keys (lowercase) to a string or a list of
  /// strings. Only what Cephal reads is kept in mind: `title`, `tags`,
  /// `created`, `updated`.
  final Map<String, Object?> frontMatter;
  final bool hasFrontMatter;

  String? get frontTitle {
    final v = frontMatter['title'];
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  DateTime? get created => _date(frontMatter['created'] ?? frontMatter['date']);
  DateTime? get updated =>
      _date(frontMatter['updated'] ?? frontMatter['modified']);

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  /// Tags of the front matter (`tags: [a, b]`, a YAML list, or `tags: a, b`),
  /// lowercase, without `#`, keeping only those Cephal accepts as a tag.
  List<String> get tags {
    final raw = frontMatter['tags'] ?? frontMatter['tag'];
    final items =
        raw is List
            ? raw.map((e) => '$e')
            : raw is String
            ? raw.split(RegExp(r'[,\s]+'))
            : const <String>[];
    final seen = <String>{};
    return [
      for (final item in items)
        if (_tag(item) case final t? when seen.add(t)) t,
    ];
  }

  /// [parents] for [pasteBlocks]: the tags added after the body are top
  /// level.
  List<int?> get pasteParents => [
    ...parents,
    ...List<int?>.filled(pasteBlocks.length - parents.length, null),
  ];

  /// Other names of the note (`aliases: [a, b]`, a YAML list, or one name),
  /// as written, without `[` and `]` (FR-6.8).
  List<String> get aliases {
    final raw = frontMatter['aliases'] ?? frontMatter['alias'];
    final items =
        raw is List
            ? raw.map((e) => '$e')
            : raw is String
            ? [raw]
            : const <String>[];
    final seen = <String>{};
    return [
      for (final item in items)
        if (item.replaceAll(RegExp(r'[\[\]\r\n]'), '').trim() case final a
            when a.isNotEmpty && seen.add(a.toLowerCase()))
          a,
    ];
  }

  static String? _tag(String item) {
    final t = item.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase();
    if (t.isEmpty) return null;
    final found = BlockParser.extractTags('#$t');
    return found.length == 1 && found.first == t ? t : null;
  }

  /// The blocks to insert when this text is pasted into a note: the document's
  /// own blocks (a front matter is not shown), then the tags it declares that
  /// the text does not hold. An image, PDF or file is kept as the Markdown line it
  /// was, because a pasted path cannot be resolved to a file.
  List<ParsedBlock> get pasteBlocks {
    final body = [
      for (final b in blocks)
        b.type.isAttachment
            ? ParsedBlock(BlockType.paragraph, b.raw ?? b.text)
            : b,
    ];
    return [...body, ..._missingTags(body)];
  }

  List<ParsedBlock> _missingTags(List<ParsedBlock> body) {
    final present = {
      for (final b in body)
        if (!b.type.isVerbatim) ...BlockParser.extractTags(b.text),
    };
    final missing = [
      for (final t in tags)
        if (!present.contains(t)) '#$t',
    ];
    return missing.isEmpty
        ? const []
        : [ParsedBlock(BlockType.paragraph, missing.join(' '))];
  }

  /// The document as a Cephal note: its title, and the blocks that follow the
  /// title block.
  ///
  /// The title is, in this order: the front matter `title`, the first block
  /// when it is a `# heading`, [fallbackTitle]. A first `# heading` that
  /// repeats the title is not kept twice. Front matter tags that the text does
  /// not already contain are added as a last paragraph.
  ///
  /// `parents` gives, for each block of `body`, the index in `body` of the
  /// block it is nested under (FR-3.28), or null.
  ({String title, List<ParsedBlock> body, List<int?> parents}) asNote({
    required String fallbackTitle,
  }) {
    var body = List<ParsedBlock>.of(blocks);
    var parentsOfBody = List<int?>.of(parents);
    var title = frontTitle;

    final first = body.isEmpty ? null : body.first;
    if (first != null && first.type == BlockType.heading1) {
      if (title == null || _same(title, first.text)) {
        title ??= first.text;
        body = body.sublist(1);
        // The title holds no children: what was under it is top level.
        parentsOfBody = [
          for (final p in parentsOfBody.skip(1))
            p == null || p == 0 ? null : p - 1,
        ];
      }
    }
    title = _cleanTitle(title ?? fallbackTitle);
    if (title.isEmpty) title = _cleanTitle(fallbackTitle);
    if (title.isEmpty) title = 'Untitled';

    final tags = _missingTags(body);
    body.addAll(tags);
    parentsOfBody.addAll(List<int?>.filled(tags.length, null));
    return (title: title, body: body, parents: parentsOfBody);
  }

  /// A title is one line without the brackets that would break `[[links]]`.
  static String _cleanTitle(String t) =>
      t
          .replaceAll(RegExp(r'[\[\]]'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  static bool _same(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();
}

class MarkdownParser {
  MarkdownParser._();

  static final _fence = RegExp(r'^(\s*)(`{3,}|~{3,})(.*)$');
  static final _rule = RegExp(r'^\s{0,3}([-*_])(?:\s*\1){2,}\s*$');
  static final _heading = RegExp(r'^\s{0,3}(#{1,6})\s+(.*?)(?:\s+#+)?\s*$');
  static final _quote = RegExp(r'^\s{0,3}(?:>\s?)+(.*)$');
  static final _bullet = RegExp(r'^\s*[-*+]\s+(.*)$');
  static final _task = RegExp(r'^\[( |x|X)\](?:\s+(.*))?$');
  static final _numbered = RegExp(r'^\s*\d+[.)]\s+(.*)$');
  static final _target =
      r'(?:<([^>]+)>|([^)\s]+))(?:\s+(?:"[^"]*"|'
      "'[^']*'"
      r'))?';
  static final _image = RegExp(r'^\s*!\[([^\]]*)\]\(' + _target + r'\)\s*$');
  static final _fileLink = RegExp(r'^\s*\[([^\]]*)\]\(' + _target + r'\)\s*$');
  static final _angleUrl = RegExp(r'^<(https?://[^>\s]+)>$');
  static final _tableRule = RegExp(
    r'^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$',
  );

  static ParsedMarkdown parse(String source) {
    final lines = source
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    if (lines.isNotEmpty) lines[0] = lines[0].replaceFirst('﻿', '');

    var i = 0;
    var front = <String, Object?>{};
    var hasFront = false;
    if (lines.isNotEmpty && lines[0].trimRight() == '---') {
      final end = lines.indexWhere(
        (l) => l.trimRight() == '---' || l.trimRight() == '...',
        1,
      );
      if (end > 0 && _looksLikeYaml(lines.sublist(1, end))) {
        front = _frontMatter(lines.sublist(1, end));
        hasFront = true;
        i = end + 1;
      }
    }

    final blocks = <ParsedBlock>[];
    final parents = <int?>[];
    // Indented list items nest under the item above (FR-3.28): the list
    // items still open, deepest last, with their indent.
    final open = <(int, int)>[];
    var lineIndent = 0;
    var lineIsItem = false;
    void place() {
      while (parents.length < blocks.length) {
        final index = parents.length;
        if (lineIsItem) {
          while (open.isNotEmpty && open.last.$1 >= lineIndent) {
            open.removeLast();
          }
          parents.add(open.isEmpty ? null : open.last.$2);
          open.add((lineIndent, index));
        } else if (lineIndent > 0 && open.isNotEmpty) {
          // Code or a file under a list item: list content, nested.
          while (open.isNotEmpty && open.last.$1 >= lineIndent) {
            open.removeLast();
          }
          parents.add(open.isEmpty ? null : open.last.$2);
        } else {
          open.clear();
          parents.add(null);
        }
      }
    }

    while (i < lines.length) {
      place();
      final line = lines[i++];
      if (line.trim().isEmpty) continue;
      lineIndent = _indentOf(line);
      lineIsItem = _bullet.hasMatch(line) || _numbered.hasMatch(line);

      final fence = _fence.firstMatch(line);
      if (fence != null) {
        final indent = fence.group(1)!.length;
        final marker = fence.group(2)!;
        // ```query opens a query block (FR-8.6); any other fence is code.
        final isQuery = fence.group(3)!.trim().toLowerCase() == 'query';
        final code = <String>[];
        while (i < lines.length) {
          final next = lines[i++];
          final t = next.trim();
          if (t.startsWith(marker) &&
              t.replaceAll(marker[0], '').isEmpty &&
              t.length >= marker.length) {
            break;
          }
          code.add(
            next.length >= indent && next.substring(0, indent).trim().isEmpty
                ? next.substring(indent)
                : next.trimLeft(),
          );
        }
        final text = code.join('\n').trimRight();
        if (text.isNotEmpty) {
          blocks.add(
            ParsedBlock(isQuery ? BlockType.query : BlockType.code, text),
          );
        }
        continue;
      }

      // A table (FR-3.24): a header row, its separator line, then the rows
      // up to a blank line or a line that is not a row.
      if (i < lines.length && TableModel.startsTable([line, lines[i]])) {
        final rows = [line, lines[i++]];
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            TableModel.isRow(lines[i])) {
          rows.add(lines[i++]);
        }
        blocks.add(
          ParsedBlock(
            BlockType.table,
            TableModel.parse(rows.join('\n')).toMarkdown(),
          ),
        );
        continue;
      }

      if (_rule.hasMatch(line) ||
          (line.contains("|") && _tableRule.hasMatch(line))) {
        continue;
      }

      final heading = _heading.firstMatch(line);
      if (heading != null) {
        final text = heading.group(2)!.trim();
        if (text.isEmpty) continue;
        final level = heading.group(1)!.length;
        blocks.add(
          ParsedBlock(
            level == 1
                ? BlockType.heading1
                : level == 2
                ? BlockType.heading2
                : BlockType.heading3,
            text,
          ),
        );
        continue;
      }

      final quote = _quote.firstMatch(line);
      if (quote != null) {
        final text = quote.group(1)!.trim();
        if (text.isNotEmpty) blocks.add(ParsedBlock(BlockType.quote, text));
        continue;
      }

      final bullet = _bullet.firstMatch(line);
      if (bullet != null) {
        final item = bullet.group(1)!.trim();
        // `- [ ] text` / `- [x] text` is a to-do item (FR-3.20).
        final task = _task.firstMatch(item);
        if (task != null) {
          final text = (task.group(2) ?? '').trim();
          if (text.isNotEmpty) {
            blocks.add(
              ParsedBlock(
                task.group(1)!.toLowerCase() == 'x'
                    ? BlockType.todoDone
                    : BlockType.todoItem,
                text,
              ),
            );
          }
          continue;
        }
        // A nested heading or quote is written after a bullet (FR-3.28).
        final heading = _heading.firstMatch(item);
        if (heading != null && heading.group(1)!.length <= 3) {
          final text = heading.group(2)!.trim();
          if (text.isNotEmpty) {
            blocks.add(
              ParsedBlock(switch (heading.group(1)!.length) {
                1 => BlockType.heading1,
                2 => BlockType.heading2,
                _ => BlockType.heading3,
              }, text),
            );
          }
          continue;
        }
        final quote = _quote.firstMatch(item);
        if (quote != null && item.startsWith('>')) {
          final text = quote.group(1)!.trim();
          if (text.isNotEmpty) blocks.add(ParsedBlock(BlockType.quote, text));
          continue;
        }
        if (item.isNotEmpty) blocks.add(ParsedBlock(BlockType.listItem, item));
        continue;
      }

      final numbered = _numbered.firstMatch(line);
      if (numbered != null) {
        final text = numbered.group(1)!.trim();
        if (text.isNotEmpty) {
          blocks.add(ParsedBlock(BlockType.numberedItem, text));
        }
        continue;
      }

      final media = _media(line);
      if (media != null) {
        blocks.add(media);
        continue;
      }

      final trimmed = line.trim();
      final angle = _angleUrl.firstMatch(trimmed);
      if (angle != null) {
        blocks.add(ParsedBlock(BlockType.webbookmark, angle.group(1)!));
        continue;
      }
      if (BlockParser.isUrl(trimmed)) {
        blocks.add(ParsedBlock(BlockType.webbookmark, trimmed));
        continue;
      }

      // A trailing backslash or two spaces is a Markdown line break: not text.
      blocks.add(
        ParsedBlock(
          BlockType.paragraph,
          trimmed.replaceFirst(RegExp(r'\\+$'), '').trimRight(),
        ),
      );
    }

    place();
    return ParsedMarkdown(
      blocks: blocks,
      parents: parents,
      frontMatter: front,
      hasFrontMatter: hasFront,
    );
  }

  /// `![alt](picture.png)` or `[name](file.pdf)` alone on a line.
  static ParsedBlock? _media(String line) {
    final image = _image.firstMatch(line);
    final link = image == null ? _fileLink.firstMatch(line) : null;
    final m = image ?? link;
    if (m == null) return null;

    final target = m.group(2) ?? m.group(3)!;
    final path = _decode(target);
    final extension =
        path.contains('.')
            ? path.split('?').first.split('.').last.toLowerCase()
            : '';

    final BlockType? type;
    if (extension == 'pdf') {
      type = BlockType.document;
    } else if (image != null && FileKinds.imageExtensions.contains(extension)) {
      type = BlockType.image;
    } else if (link != null && _isLocalFile(path, extension)) {
      // Any other file next to the note (FR-9.12); a link to another note
      // or to a web page stays text.
      type = BlockType.file;
    } else {
      type = null;
    }
    if (type == null) return null;
    return ParsedBlock(type, path, raw: line.trim(), alt: m.group(1));
  }

  static const _notFiles = {'md', 'markdown', 'html', 'htm'};

  static bool _isLocalFile(String path, String extension) =>
      extension.isNotEmpty &&
      !_notFiles.contains(extension) &&
      !path.contains('://') &&
      !path.startsWith('mailto:') &&
      !path.startsWith('#');

  /// The width of the leading whitespace of [line], a tab counting 4.
  static int _indentOf(String line) {
    var width = 0;
    for (final unit in line.codeUnits) {
      if (unit == 0x20) {
        width++;
      } else if (unit == 0x09) {
        width += 4;
      } else {
        break;
      }
    }
    return width;
  }

  static String _decode(String target) {
    try {
      return Uri.decodeFull(target);
    } catch (_) {
      return target;
    }
  }

  // ---------------------------------------------------------------------------
  // YAML front matter (the small subset note apps write)
  // ---------------------------------------------------------------------------

  static final _yamlLine = RegExp(
    r'^(?:\s+.*|#.*|-\s.*|-|[^\s:#][^:]*:(?:\s.*)?)$',
  );

  static bool _looksLikeYaml(List<String> lines) {
    var keys = 0;
    for (final l in lines) {
      if (l.trim().isEmpty) continue;
      if (!_yamlLine.hasMatch(l)) return false;
      if (RegExp(r'^[^\s:#-][^:]*:(?:\s|$)').hasMatch(l)) keys++;
    }
    return keys > 0;
  }

  static Map<String, Object?> _frontMatter(List<String> lines) {
    final out = <String, Object?>{};
    for (var i = 0; i < lines.length; i++) {
      final m = RegExp(
        r'^([^\s:#-][^:]*?)\s*:(?:\s+(.*))?$',
      ).firstMatch(lines[i]);
      if (m == null) continue;
      final key = m.group(1)!.trim().toLowerCase();
      final value = (m.group(2) ?? '').trim();
      if (value.isEmpty) {
        final items = <String>[];
        while (i + 1 < lines.length &&
            RegExp(r'^\s*-\s+').hasMatch(lines[i + 1])) {
          items.add(_scalar(lines[++i].replaceFirst(RegExp(r'^\s*-\s+'), '')));
        }
        out[key] = items.isEmpty ? '' : items;
      } else if (value.startsWith('[') && value.endsWith(']')) {
        out[key] = _flowList(value.substring(1, value.length - 1));
      } else {
        out[key] = _scalar(value);
      }
    }
    return out;
  }

  static String _scalar(String raw) {
    final v = raw.trim();
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
      try {
        return jsonDecode(v) as String;
      } catch (_) {
        return v.substring(1, v.length - 1);
      }
    }
    if (v.length >= 2 && v.startsWith("'") && v.endsWith("'")) {
      return v.substring(1, v.length - 1).replaceAll("''", "'");
    }
    return v;
  }

  /// `a, "b, c", 'd'` → [a, "b, c", d].
  static List<String> _flowList(String inner) {
    final items = <String>[];
    final buffer = StringBuffer();
    String? quote;
    for (var i = 0; i < inner.length; i++) {
      final c = inner[i];
      if (quote != null) {
        buffer.write(c);
        if (c == r'\' && quote == '"' && i + 1 < inner.length) {
          buffer.write(inner[++i]);
        } else if (c == quote) {
          quote = null;
        }
      } else if (c == '"' || c == "'") {
        quote = c;
        buffer.write(c);
      } else if (c == ',') {
        items.add(_scalar(buffer.toString()));
        buffer.clear();
      } else {
        buffer.write(c);
      }
    }
    if (buffer.toString().trim().isNotEmpty)
      items.add(_scalar(buffer.toString()));
    return items;
  }
}
