import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';

import 'package:material_ui/material_ui.dart';

/// One entry of the `/` menu (FR-3.16).
class SlashCommand {
  /// The name and the hint, in the language of the interface.
  final String Function(AppLocalizations l10n) label;
  final String Function(AppLocalizations l10n) hint;
  final IconData icon;

  /// The type the block becomes, or the media type to insert.
  final BlockType type;

  /// Image, PDF and file are inserted as a new block from a file the user
  /// picks, a voice recording from the microphone, a secret from the vault;
  /// the others change the
  /// block being typed in.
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

  static final all = <SlashCommand>[
    SlashCommand(
      (l) => l.slashText,
      (l) => l.slashTextHint,
      Icons.notes,
      BlockType.paragraph,
      keywords: ['paragraph', 'plain', 'paragraphe'],
    ),
    SlashCommand(
      (l) => l.heading1,
      (l) => l.slashH1Hint,
      Icons.looks_one_outlined,
      BlockType.heading1,
      keywords: ['h1', 'title', 'titre'],
    ),
    SlashCommand(
      (l) => l.heading2,
      (l) => l.slashH2Hint,
      Icons.looks_two_outlined,
      BlockType.heading2,
      keywords: ['h2'],
    ),
    SlashCommand(
      (l) => l.heading3,
      (l) => l.slashH3Hint,
      Icons.looks_3_outlined,
      BlockType.heading3,
      keywords: ['h3'],
    ),
    SlashCommand(
      (l) => l.slashBulleted,
      (l) => l.slashBulletedHint,
      Icons.format_list_bulleted,
      BlockType.listItem,
      keywords: ['bullet', 'list', 'ul'],
    ),
    SlashCommand(
      (l) => l.slashNumbered,
      (l) => l.slashNumberedHint,
      Icons.format_list_numbered,
      BlockType.numberedItem,
      keywords: ['number', 'list', 'ol'],
    ),
    SlashCommand(
      (l) => l.slashTodo,
      (l) => l.slashTodoHint,
      Icons.check_box_outlined,
      BlockType.todoItem,
      keywords: ['task', 'todo', 'checkbox', 'check', 'tâche', 'case'],
    ),
    SlashCommand(
      (l) => l.slashQuote,
      (l) => l.slashQuoteHint,
      Icons.format_quote,
      BlockType.quote,
      keywords: ['blockquote', 'cite'],
    ),
    SlashCommand(
      (l) => l.slashCode,
      (l) => l.slashCodeHint,
      Icons.code,
      BlockType.code,
      keywords: ['snippet', 'monospace'],
    ),
    SlashCommand(
      (l) => l.slashQuery,
      (l) => l.slashQueryHint,
      Icons.manage_search,
      BlockType.query,
      keywords: ['query', 'search', 'filter', 'requête', 'recherche'],
    ),
    SlashCommand(
      (l) => l.slashTable,
      (l) => l.slashTableHint,
      Icons.table_chart_outlined,
      BlockType.table,
      keywords: ['table', 'grid', 'tableau', 'grille', 'colonnes'],
    ),
    SlashCommand(
      (l) => l.slashImage,
      (l) => l.slashImageHint,
      Icons.image_outlined,
      BlockType.image,
      isMedia: true,
      keywords: ['picture', 'photo'],
    ),
    SlashCommand(
      (l) => l.slashPdf,
      (l) => l.slashPdfHint,
      Icons.picture_as_pdf_outlined,
      BlockType.document,
      isMedia: true,
      keywords: ['document'],
    ),
    SlashCommand(
      (l) => l.slashFile,
      (l) => l.slashFileHint,
      Icons.attach_file,
      BlockType.file,
      isMedia: true,
      keywords: ['file', 'attachment', 'fichier', 'joindre'],
    ),
    SlashCommand(
      (l) => l.slashVoice,
      (l) => l.slashVoiceHint,
      Icons.mic_none,
      BlockType.audio,
      isMedia: true,
      keywords: [
        'voice',
        'audio',
        'record',
        'dictate',
        'vocal',
        'enregistrer',
        'micro',
        'dictée',
      ],
    ),
    SlashCommand(
      (l) => l.slashSecret,
      (l) => l.slashSecretHint,
      Icons.lock_outline,
      BlockType.vaultRef,
      isMedia: true,
      keywords: [
        'secret',
        'password',
        'vault',
        'code',
        'mot de passe',
        'coffre',
      ],
    ),
  ];

  /// The commands matching what was typed after the `/`: by label or keyword,
  /// ignoring case; labels that start with it come first.
  static List<SlashCommand> filter(String query, AppLocalizations l10n) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    final starts = <SlashCommand>[];
    final contains = <SlashCommand>[];
    for (final c in all) {
      final names = [c.label(l10n).toLowerCase(), ...c.keywords];
      if (names.any((n) => n.startsWith(q))) {
        starts.add(c);
      } else if (names.any((n) => n.contains(q))) {
        contains.add(c);
      }
    }
    return [...starts, ...contains];
  }
}
