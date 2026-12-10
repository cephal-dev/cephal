import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The help of the query blocks (FR-8.6): examples, then everything a query
/// can hold. Returns the example the user chose, or null.
Future<String?> showQueryHelp(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const QueryHelp());

/// What a query can hold, as written, with what it does.
List<(String, String)> querySyntax(AppLocalizations l10n) => [
  ('tea', l10n.queryHelpWord),
  ('"green tea"', l10n.queryHelpPhrase),
  ('#idea', l10n.queryHelpTag),
  ('status:done', l10n.queryHelpProperty),
  ('-#archive', l10n.queryHelpExclude),
  ('#a OR #b', l10n.queryHelpOr),
  ('( … )', l10n.queryHelpGroup),
  ('is:task  is:open  is:done  is:block', l10n.queryHintKind),
  ('due:today  due:week  due:overdue  due:none', l10n.queryHintDue),
  ('in:"Folder"', l10n.queryHintFolder),
  ('in:root', l10n.queryHintRoot),
  ('created:30d  created:>2026-01-01', l10n.queryHintCreated),
  ('modified:7d  modified:2026-01-01..2026-01-31', l10n.queryHintModified),
  ('sort:title  sort:created  sort:modified  sort:due', l10n.queryHintSort),
  ('limit:20', l10n.queryHintLimit),
  ('view:board', l10n.queryHintView),
  ('group:status  group:#tag', l10n.queryHintGroup),
  ('show:due,status', l10n.queryHintShow),
];

/// Whole queries to start from, with what they find.
List<(String, String)> queryExamples(AppLocalizations l10n) => [
  ('is:open due:week', l10n.queryExampleWeek),
  ('in:root sort:modified', l10n.queryExampleRoot),
  ('#idea -#archive', l10n.queryExampleIdeas),
  ('#book OR #article', l10n.queryExampleEither),
  ('modified:7d', l10n.queryExampleRecent),
  ('#project view:board group:status', l10n.queryExampleBoard),
];

class QueryHelp extends StatelessWidget {
  const QueryHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const code = TextStyle(fontFamily: 'monospace');

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    Widget line((String, String) entry) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(entry.$1, style: code), Text(entry.$2, style: small)],
      ),
    );

    return AlertDialog(
      key: const ValueKey('query-help'),
      title: Text(l10n.queryHelpTitle),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(l10n.queryHelpExamples),
              for (final example in queryExamples(l10n))
                InkWell(
                  key: ValueKey('query-example-${example.$1}'),
                  onTap: () => Navigator.of(context).pop(example.$1),
                  child: line(example),
                ),
              heading(l10n.queryHelpSyntax),
              for (final entry in querySyntax(l10n)) line(entry),
            ],
          ),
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
