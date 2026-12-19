import 'package:material_ui/material_ui.dart';

import 'package:Cephal/editor/widgets/link_preview.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/note_sections.dart';
import 'package:Cephal/utils/inline_styles.dart';

/// A note that holds a block made by a newer version of Cephal, read-only
/// (FR-12.9, sync design §7.7): this version would not keep what it does
/// not understand while it edits, so it shows the note and says to update.
class NewerNoteView extends StatelessWidget {
  const NewerNoteView({super.key, required this.node});

  final BlockNode node;

  /// Whether [node] holds a block of a type this version does not know.
  static bool holdsNewer(BlockNode node) =>
      (node.children ?? const <BlockNode>[]).any(
        (c) => c.type == BlockType.unknown,
      );

  /// Blocks that are not drawn on their own: a list of to-dos holds its
  /// items, a table's cells are drawn as lines.
  static const _notDrawn = {
    BlockType.todoList,
    BlockType.table,
    BlockType.tableColumn,
    BlockType.tableRow,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final children = node.children ?? const <BlockNode>[];
    final depth = <String, int>{};
    for (final c in children) {
      final parent = c.parentId;
      depth[c.id] =
          parent == null || parent == node.id ? 0 : (depth[parent] ?? -1) + 1;
      if (_notDrawn.contains(c.type)) depth[c.id] = depth[c.id]! - 1;
    }
    final title = children.isEmpty ? '' : children.first.blockContent.content;

    return ListView(
      key: const ValueKey('newer-note'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Container(
          key: const ValueKey('newer-note-banner'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline, color: scheme.onSecondaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.newerNoteTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.newerNoteBody,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          (title ?? '').trim().isEmpty
              ? l10n.untitled
              : InlineStyles.plain(title!),
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        for (final c in children.skip(1))
          if (!_notDrawn.contains(c.type))
            Padding(
              padding: EdgeInsets.only(
                left: 20.0 * (depth[c.id] ?? 0).clamp(0, 8),
              ),
              child: PreviewBlock(
                block: SectionBlock(c.id, c.type, c.blockContent.content ?? ''),
              ),
            ),
      ],
    );
  }
}
