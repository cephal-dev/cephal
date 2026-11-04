import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/components/search_result_tile.dart';

import 'package:flutter/material.dart';

class CephalSearchResults extends StatelessWidget {
  final bool isSearching;
  final String query;
  final List<SearchResult> results; // replace with your actual type
  final void Function(dynamic result) onTap;

  const CephalSearchResults({
    super.key,
    required this.isSearching,
    required this.query,
    required this.results,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (results.isEmpty) {
      return Center(
        child: Text(
          AppLocalizations.of(context).noResultsFor(query),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final result = results[index];
        return SearchResultTile(result: result, onTap: () => onTap(result));
      },
    );
  }
}
