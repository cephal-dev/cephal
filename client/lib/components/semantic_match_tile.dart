import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/semantic_index.dart';

import 'package:material_ui/material_ui.dart';

/// A note found by meaning, with why (FR-7.12): its closest passage and how
/// close it is, as a figure and a small bar.
class SemanticMatchTile extends StatelessWidget {
  const SemanticMatchTile({
    super.key,
    required this.match,
    required this.onTap,
    this.dense = false,
  });

  final SemanticMatch match;
  final VoidCallback onTap;
  final bool dense;

  /// The similarity as a percent. Cosines of the model sit between about
  /// 0.5 (unrelated) and 1, so the figure is the cosine itself, not
  /// stretched.
  static int percent(double similarity) =>
      (similarity.clamp(0.0, 1.0) * 100).round();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final value = percent(match.similarity);
    final sameAsTitle =
        match.blockText.trim().toLowerCase() ==
        match.noteTitle.trim().toLowerCase();
    return ListTile(
      key: ValueKey('semantic-${match.noteId}'),
      dense: dense,
      leading: Icon(
        Icons.auto_awesome_outlined,
        size: 20,
        color: scheme.primary,
      ),
      title: Text(
        match.noteTitle.isEmpty ? l10n.untitled : match.noteTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        sameAsTitle
            ? l10n.semanticMatchTitle
            : l10n.semanticMatchPassage(match.blockText),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: Tooltip(
        message: l10n.semanticSimilarity(value),
        child: SizedBox(
          width: 44,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$value %', style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: ((match.similarity - 0.5) / 0.5).clamp(0.05, 1.0),
                  minHeight: 3,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
