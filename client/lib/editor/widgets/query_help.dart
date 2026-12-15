import 'package:Cephal/components/query_guide_view.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The help of the query blocks (FR-8.6): examples, then everything a query
/// can hold (`query/query_guide.dart`, also in the settings). Returns the
/// example the user chose, or null.
Future<String?> showQueryHelp(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const QueryHelp());

class QueryHelp extends StatelessWidget {
  const QueryHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('query-help'),
      title: Text(l10n.queryHelpTitle),
      content: SizedBox(
        width: 520,
        child: QueryGuideView(
          examplesTitle: l10n.queryHelpExamples,
          onExample: (query) => Navigator.of(context).pop(query),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
