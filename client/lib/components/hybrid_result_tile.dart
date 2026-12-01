import 'package:Cephal/components/search_result_tile.dart';
import 'package:Cephal/components/semantic_match_tile.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/hybrid_search.dart';

import 'package:material_ui/material_ui.dart';

/// One note of the hybrid search: its title, the passage that explains it
/// (the block whose words matched, else the closest one in meaning), and how
/// it was found (FR-7.9, FR-7.12).
class HybridResultTile extends StatelessWidget {
  const HybridResultTile({
    super.key,
    required this.result,
    required this.onTap,
  });

  final HybridResult result;
  final VoidCallback onTap;

  static const _titleTypes = {'note', 'folder', 'image', 'document', 'file'};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final keyword = result.keyword;
    final semantic = result.semantic;
    final hitIsTitle =
        keyword != null && _titleTypes.contains(keyword.blockType);
    final title =
        hitIsTitle && keyword.content.isNotEmpty
            ? keyword.content
            : result.noteTitle.isEmpty
            ? l10n.untitled
            : result.noteTitle;
    final String? passage =
        keyword != null && !hitIsTitle
            ? keyword.content
            : semantic != null &&
                semantic.blockText.trim().toLowerCase() !=
                    result.noteTitle.trim().toLowerCase()
            ? l10n.semanticMatchPassage(semantic.blockText)
            : null;
    final percent =
        semantic == null
            ? null
            : SemanticMatchTile.percent(semantic.similarity);
    final label = switch (result.kind) {
      MatchKind.words => l10n.matchWords,
      MatchKind.meaning => l10n.matchMeaning(percent ?? 0),
      MatchKind.both => l10n.matchBoth,
    };

    return ListTile(
      key: ValueKey('hybrid-${result.noteId}'),
      leading: Icon(
        result.kind == MatchKind.meaning
            ? Icons.auto_awesome_outlined
            : SearchResultTile.iconForType(keyword?.blockType ?? 'note'),
        size: 20,
        color:
            result.kind == MatchKind.meaning ? theme.colorScheme.primary : null,
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle:
          passage == null
              ? null
              : Text(
                passage,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
      trailing: Tooltip(
        message:
            percent == null
                ? l10n.matchWordsTooltip
                : l10n.semanticSimilarity(percent),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color:
                result.kind == MatchKind.words
                    ? theme.colorScheme.surfaceContainerHighest
                    : theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color:
                  result.kind == MatchKind.words
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
