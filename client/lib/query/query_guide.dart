import 'package:Cephal/l10n/app_localizations.dart';

/// One thing a query can hold: as written, and what it does.
class QueryGuideEntry {
  const QueryGuideEntry(this.code, this.text);

  /// The query text, the same in every language.
  final String code;
  final String text;
}

/// A group of [entries] under a [title], with an optional [intro].
class QueryGuideGroup {
  const QueryGuideGroup(this.title, this.entries, {this.intro});

  final String title;
  final String? intro;
  final List<QueryGuideEntry> entries;
}

/// The guide of the query syntax (FR-8.6), shown by the help of a query
/// block and by the settings, where each entry can be searched. Keep it in
/// step with `query_syntax.dart`.
List<QueryGuideGroup> queryGuide(AppLocalizations l10n) => [
  QueryGuideGroup(l10n.queryGuideBasics, [
    QueryGuideEntry('tea coffee', l10n.queryGuideAnd),
    QueryGuideEntry('"green tea"', l10n.queryGuidePhrase),
    QueryGuideEntry('tea OR coffee', l10n.queryGuideOr),
    QueryGuideEntry('-#archive', l10n.queryGuideNot),
    QueryGuideEntry('(#book OR #article) -#read', l10n.queryGuideGroup),
  ]),
  QueryGuideGroup(l10n.queryGuideContent, [
    QueryGuideEntry('#idea', l10n.queryGuideTag),
    QueryGuideEntry('status:done', l10n.queryGuideProperty),
    QueryGuideEntry('priority:>2  pages:10..50', l10n.queryGuideCompare),
  ]),
  QueryGuideGroup(l10n.queryGuideTasks, [
    QueryGuideEntry('is:task', l10n.queryGuideIsTask),
    QueryGuideEntry('is:open  is:done', l10n.queryGuideIsOpen),
    QueryGuideEntry(
      'due:today  due:week  due:overdue  due:none',
      l10n.queryGuideDueWords,
    ),
    QueryGuideEntry('due:2026-12-24  due:<2026-12-31', l10n.queryGuideDueDays),
    QueryGuideEntry('is:block #idea', l10n.queryGuideIsBlock),
  ]),
  QueryGuideGroup(l10n.queryGuidePlace, [
    QueryGuideEntry('in:"Work notes"', l10n.queryGuideIn),
    QueryGuideEntry('in:root', l10n.queryGuideInRoot),
  ]),
  QueryGuideGroup(l10n.queryGuideDates, [
    QueryGuideEntry('created:30d  modified:7d', l10n.queryGuideLastDays),
    QueryGuideEntry('modified:2026-12-01', l10n.queryGuideOnDay),
    QueryGuideEntry(
      'created:>2026-01-01  modified:2026-01-01..2026-01-31',
      l10n.queryGuideDayRange,
    ),
  ]),
  QueryGuideGroup(l10n.queryGuideDisplay, intro: l10n.queryGuideDisplayIntro, [
    QueryGuideEntry(
      'sort:title  sort:created  sort:modified  sort:due',
      l10n.queryGuideSort,
    ),
    QueryGuideEntry('limit:20', l10n.queryGuideLimit),
    QueryGuideEntry('view:board', l10n.queryGuideView),
    QueryGuideEntry('group:status  group:#project', l10n.queryGuideGroupBy),
    QueryGuideEntry('group:state  group:due', l10n.queryGuideGroupTasks),
    QueryGuideEntry('show:due,status', l10n.queryGuideShow),
  ]),
];

/// Every entry of the guide, in its order.
List<QueryGuideEntry> queryGuideEntries(AppLocalizations l10n) => [
  for (final group in queryGuide(l10n)) ...group.entries,
];

/// Whole queries to start from, with what they find.
List<QueryGuideEntry> queryExamples(AppLocalizations l10n) => [
  QueryGuideEntry('is:open due:week', l10n.queryExampleWeek),
  QueryGuideEntry('in:root sort:modified', l10n.queryExampleRoot),
  QueryGuideEntry('#idea -#archive', l10n.queryExampleIdeas),
  QueryGuideEntry('#book OR #article', l10n.queryExampleEither),
  QueryGuideEntry('modified:7d', l10n.queryExampleRecent),
  QueryGuideEntry('#project view:board group:status', l10n.queryExampleBoard),
];
