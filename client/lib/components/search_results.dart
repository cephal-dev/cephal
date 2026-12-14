import 'package:Cephal/components/hybrid_result_tile.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/components/search_result_tile.dart';
import 'package:Cephal/services/hybrid_search.dart';

import 'package:material_ui/material_ui.dart';

/// The search results: the keyword hits, one per block, or, with semantic
/// search on, one list of notes found by their words, their meaning or both
/// (FR-7.9), each saying which.
class CephalSearchResults extends StatelessWidget {
  final bool isSearching;
  final String query;
  final List<SearchResult> results;
  final void Function(SearchResult result) onTap;

  /// "Open beside" in a result's right-click menu (FR-4.12).
  final void Function(SearchResult result)? onOpenBeside;

  /// The merged results; null when semantic search is off.
  final List<HybridResult>? hybridResults;

  /// More notes found by meaning may still come at the end of the list.
  final bool isSemanticSearching;

  const CephalSearchResults({
    super.key,
    required this.isSearching,
    required this.query,
    required this.results,
    required this.onTap,
    this.onOpenBeside,
    this.hybridResults,
    this.isSemanticSearching = false,
    this.footer = const [],
  });

  /// Shown after the notes found: the settings whose name matches
  /// (FR-14.6).
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    if (isSearching) {
      return const Center(child: CircularProgressIndicator());
    }
    final hybrid = hybridResults;
    final empty = hybrid == null ? results.isEmpty : hybrid.isEmpty;
    if (empty && !isSemanticSearching) {
      final none = Text(
        AppLocalizations.of(context).noResultsFor(query),
        style: Theme.of(context).textTheme.bodyMedium,
      );
      if (footer.isEmpty) return Center(child: none);
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: none),
          ),
          ...footer,
        ],
      );
    }
    if (hybrid == null && footer.isNotEmpty) {
      return ListView(
        children: [
          for (final r in results)
            SearchResultTile(
              result: r,
              onTap: () => onTap(r),
              onOpenBeside:
                  onOpenBeside == null ? null : () => onOpenBeside!(r),
            ),
          ...footer,
        ],
      );
    }
    if (hybrid == null) {
      return ListView.builder(
        itemCount: results.length,
        itemBuilder:
            (context, index) => SearchResultTile(
              result: results[index],
              onTap: () => onTap(results[index]),
              onOpenBeside:
                  onOpenBeside == null
                      ? null
                      : () => onOpenBeside!(results[index]),
            ),
      );
    }
    return ListView(
      children: [
        for (final r in hybrid)
          HybridResultTile(result: r, onTap: () => onTap(r.target)),
        if (isSemanticSearching)
          const Padding(
            key: ValueKey('semantic-pending'),
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ...footer,
      ],
    );
  }
}
