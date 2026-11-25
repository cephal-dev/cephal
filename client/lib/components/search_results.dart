import 'package:Cephal/components/semantic_match_tile.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/components/search_result_tile.dart';
import 'package:Cephal/semantic/semantic_index.dart';

import 'package:flutter/material.dart';

/// The keyword results, then the notes found by meaning (FR-7.9), in a
/// section of their own so that each one reads as a semantic match.
class CephalSearchResults extends StatelessWidget {
  final bool isSearching;
  final String query;
  final List<SearchResult> results;
  final void Function(SearchResult result) onTap;

  final List<SemanticMatch> semanticResults;
  final bool isSemanticSearching;

  const CephalSearchResults({
    super.key,
    required this.isSearching,
    required this.query,
    required this.results,
    required this.onTap,
    this.semanticResults = const [],
    this.isSemanticSearching = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isSearching) {
      return const Center(child: CircularProgressIndicator());
    }
    final l10n = AppLocalizations.of(context);
    final hasSemantic = semanticResults.isNotEmpty || isSemanticSearching;

    if (results.isEmpty && !hasSemantic) {
      return Center(
        child: Text(
          l10n.noResultsFor(query),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return ListView(
      children: [
        for (final result in results)
          SearchResultTile(result: result, onTap: () => onTap(result)),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              l10n.noResultsFor(query),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        if (hasSemantic)
          Padding(
            key: const ValueKey('semantic-results'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.semanticResultsTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (isSemanticSearching) ...[
                  const SizedBox(width: 12),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
          ),
        for (final match in semanticResults)
          SemanticMatchTile(
            match: match,
            onTap:
                () => onTap(
                  SearchResult(
                    blockId: match.blockId,
                    blockType: 'paragraph',
                    content: match.blockText,
                    noteId: match.noteId,
                    noteTitle: match.noteTitle,
                  ),
                ),
          ),
      ],
    );
  }
}
