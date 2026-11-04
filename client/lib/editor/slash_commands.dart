import 'package:Cephal/models/block.dart';

import 'package:flutter/material.dart';

/// One entry of the `/` menu (FR-3.16).
class SlashCommand {
  final String label;
  final String hint;
  final IconData icon;

  /// The type the block becomes, or the media type to insert.
  final BlockType type;

  /// Image and PDF are inserted as a new block from a file the user picks,
  /// the others change the block being typed in.
  final bool isMedia;

  /// Extra words that find the command.
  final List<String> keywords;

  const SlashCommand(
    this.label,
    this.hint,
    this.icon,
    this.type, {
    this.isMedia = false,
    this.keywords = const [],
  });

  static const all = <SlashCommand>[
    SlashCommand(
      'Text',
      'Plain paragraph',
      Icons.notes,
      BlockType.paragraph,
      keywords: ['paragraph', 'plain'],
    ),
    SlashCommand(
      'Heading 1',
      'Big section heading',
      Icons.looks_one_outlined,
      BlockType.heading1,
      keywords: ['h1', 'title'],
    ),
    SlashCommand(
      'Heading 2',
      'Medium section heading',
      Icons.looks_two_outlined,
      BlockType.heading2,
      keywords: ['h2'],
    ),
    SlashCommand(
      'Heading 3',
      'Small section heading',
      Icons.looks_3_outlined,
      BlockType.heading3,
      keywords: ['h3'],
    ),
    SlashCommand(
      'Bulleted list',
      'A list item with a bullet',
      Icons.format_list_bulleted,
      BlockType.listItem,
      keywords: ['bullet', 'list', 'ul'],
    ),
    SlashCommand(
      'Numbered list',
      'A list item with a number',
      Icons.format_list_numbered,
      BlockType.numberedItem,
      keywords: ['number', 'list', 'ol'],
    ),
    SlashCommand(
      'Quote',
      'Set a passage apart',
      Icons.format_quote,
      BlockType.quote,
      keywords: ['blockquote', 'cite'],
    ),
    SlashCommand(
      'Code',
      'Monospace block, Enter adds a line',
      Icons.code,
      BlockType.code,
      keywords: ['snippet', 'monospace'],
    ),
    SlashCommand(
      'Image',
      'Insert a picture from a file',
      Icons.image_outlined,
      BlockType.image,
      isMedia: true,
      keywords: ['picture', 'photo'],
    ),
    SlashCommand(
      'PDF',
      'Insert a PDF from a file',
      Icons.picture_as_pdf_outlined,
      BlockType.document,
      isMedia: true,
      keywords: ['document', 'file'],
    ),
  ];

  /// The commands matching what was typed after the `/`: by label or keyword,
  /// ignoring case; labels that start with it come first.
  static List<SlashCommand> filter(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    final starts = <SlashCommand>[];
    final contains = <SlashCommand>[];
    for (final c in all) {
      final names = [c.label.toLowerCase(), ...c.keywords];
      if (names.any((n) => n.startsWith(q))) {
        starts.add(c);
      } else if (names.any((n) => n.contains(q))) {
        contains.add(c);
      }
    }
    return [...starts, ...contains];
  }
}
