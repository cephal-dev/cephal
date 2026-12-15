import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/query/query_guide.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The guide of the query syntax (FR-8.6): what a query is, examples, then
/// every term and option by group. Scrolls on its own.
class QueryGuideView extends StatefulWidget {
  const QueryGuideView({
    super.key,
    required this.examplesTitle,
    required this.onExample,
    this.highlight,
  });

  /// The heading of the examples, which says what a tap does.
  final String examplesTitle;

  /// Called with the query of the example tapped.
  final void Function(String query) onExample;

  /// The [QueryGuideEntry.code] of an entry to scroll to and mark, as the
  /// settings' search found it.
  final String? highlight;

  @override
  State<QueryGuideView> createState() => _QueryGuideViewState();
}

class _QueryGuideViewState extends State<QueryGuideView> {
  final _highlighted = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.highlight != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _highlighted.currentContext;
        if (target != null && target.mounted) {
          Scrollable.ensureVisible(target, alignment: 0.2);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final code = theme.textTheme.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w600,
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 6),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
      ),
    );
    Widget entry(QueryGuideEntry e, {VoidCallback? onTap}) {
      final marked = e.code == widget.highlight;
      return Material(
        key: marked ? _highlighted : ValueKey('query-guide-${e.code}'),
        color: marked ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.code, style: code),
                const SizedBox(height: 2),
                Text(e.text, style: small),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(l10n.queryGuideIntro),
          ),
          heading(widget.examplesTitle),
          for (final e in queryExamples(l10n))
            KeyedSubtree(
              key: ValueKey('query-example-${e.code}'),
              child: entry(e, onTap: () => widget.onExample(e.code)),
            ),
          for (final group in queryGuide(l10n)) ...[
            heading(group.title),
            if (group.intro case final intro?)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Text(intro, style: small),
              ),
            for (final e in group.entries) entry(e),
          ],
        ],
      ),
    );
  }
}

/// The guide as a page of its own, opened from the settings (FR-14.6).
class QueryGuidePage extends StatelessWidget {
  const QueryGuidePage({super.key, this.highlight});

  final String? highlight;

  static Future<void> open(BuildContext context, {String? highlight}) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => QueryGuidePage(highlight: highlight)),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.queryGuideTitle)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: QueryGuideView(
              examplesTitle: l10n.queryGuideExamplesCopy,
              highlight: highlight,
              // In the settings there is no block to fill: the example is
              // copied, to paste in a query block or the search bar.
              onExample: (query) {
                Clipboard.setData(ClipboardData(text: query));
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text(l10n.queryGuideCopied)),
                  );
              },
            ),
          ),
        ),
      ),
    );
  }
}
