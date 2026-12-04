import 'dart:async';

import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_saved_events.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/sync/sync_applier.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// What the user reads when [error] stops a query.
String queryErrorText(AppLocalizations l10n, QueryError error) {
  final word = error.detail;
  return switch (error.kind) {
    QueryErrorKind.empty => l10n.queryErrorEmpty,
    QueryErrorKind.unclosedQuote => l10n.queryErrorUnclosedQuote,
    QueryErrorKind.unbalancedParentheses => l10n.queryErrorParentheses,
    QueryErrorKind.emptyGroup => l10n.queryErrorEmptyGroup,
    QueryErrorKind.danglingOr => l10n.queryErrorOr,
    QueryErrorKind.unknownIs => l10n.queryErrorIs(word),
    QueryErrorKind.badDate => l10n.queryErrorDate(word),
    QueryErrorKind.badDue => l10n.queryErrorDue(word),
    QueryErrorKind.badComparison => l10n.queryErrorComparison(word),
    QueryErrorKind.badSort => l10n.queryErrorSort(word),
    QueryErrorKind.sortNeedsTasks => l10n.queryErrorSortDue,
    QueryErrorKind.badLimit => l10n.queryErrorLimit(word),
    QueryErrorKind.badView => l10n.queryErrorView(word),
    QueryErrorKind.boardNotYet => l10n.queryErrorBoard,
    QueryErrorKind.optionPlacement => l10n.queryErrorOption(word),
    QueryErrorKind.negatedKind => l10n.queryErrorNegatedKind(word),
    QueryErrorKind.mixedKinds => l10n.queryErrorMixed,
    QueryErrorKind.blockNeedsTerm => l10n.queryErrorBlockTerm,
  };
}

/// A query block (FR-8.6): the query, typed in [field], and under it the
/// list it computes. The list is worked out again when the text changes,
/// and after a save, a sync or a change made elsewhere; it is never stored.
class QueryBlockView extends StatefulWidget {
  const QueryBlockView({
    super.key,
    required this.editorBlock,
    required this.field,
  });

  final EditorBlock editorBlock;
  final Widget field;

  /// How many lines are shown before "Show more".
  static const page = 50;

  /// How long typing must pause before the query runs again.
  static const typingPause = Duration(milliseconds: 400);

  @override
  State<QueryBlockView> createState() => _QueryBlockViewState();
}

class _QueryBlockViewState extends State<QueryBlockView> {
  QueryResult? _result;
  QueryError? _error;
  var _failed = false;
  var _shown = QueryBlockView.page;
  String? _ranText;
  var _runs = 0;
  Timer? _again;
  final _subscriptions = <StreamSubscription<Object?>>[];

  TextEditingController get _controller => widget.editorBlock.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
    _subscriptions.addAll([
      NoteSavedEvents.stream.listen((_) => _runSoon()),
      RefactoringEvents.stream.listen((_) => _runSoon()),
      SyncEvents.stream.listen((_) => _runSoon()),
      BlockTextEvents.stream.listen((_) => _runSoon()),
    ]);
    // Not from initState itself: the result is set with setState.
    Future.microtask(_run);
    // A new query block (slash menu, ```query): the caret goes in it.
    if (_controller.text.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.editorBlock.focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onText);
    _again?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  void _onText() {
    if (_controller.text == _ranText) return;
    _runSoon(after: QueryBlockView.typingPause);
  }

  void _runSoon({Duration after = const Duration(milliseconds: 200)}) {
    _again?.cancel();
    _again = Timer(after, _run);
  }

  Future<void> _run() async {
    final text = _controller.text;
    final run = ++_runs;
    final changed = text != _ranText;
    _ranText = text;
    final (query, error) = ParsedQuery.tryParse(text);
    if (query == null) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _failed = false;
        _result = null;
      });
      return;
    }
    try {
      final db = await BlockDatabase.instance.database;
      final result = await QueryEngine(
        db,
      ).run(query, ownNoteId: widget.editorBlock.hostNoteId);
      if (!mounted || run != _runs) return;
      setState(() {
        _result = result;
        _error = null;
        _failed = false;
        if (changed) _shown = QueryBlockView.page;
      });
    } catch (e) {
      debugPrint('The query failed: $e');
      if (!mounted || run != _runs) return;
      setState(() {
        _failed = true;
        _error = null;
      });
    }
  }

  void _open(String noteId, {String? blockId}) =>
      widget.editorBlock.onOpenNote?.call(noteId, blockId: blockId);

  Future<void> _tick(TaskHit hit, bool done) async {
    await TaskService.instance.setDone(hit.blockId, done);
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    final Widget body;
    final error = _error;
    final result = _result;
    if (error != null) {
      body = Text(
        queryErrorText(l10n, error),
        key: const ValueKey('query-error'),
        style: small?.copyWith(color: scheme.error),
      );
    } else if (_failed) {
      body = Text(
        l10n.queryFailed,
        key: const ValueKey('query-error'),
        style: small?.copyWith(color: scheme.error),
      );
    } else if (result == null) {
      body = const SizedBox(height: 20);
    } else {
      final hits = result.hits.take(_shown).toList();
      final more = result.hits.length - hits.length;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            result.hits.length < result.total
                ? l10n.queryCountOf(result.hits.length, result.total)
                : l10n.queryCount(result.total),
            key: const ValueKey('query-count'),
            style: small,
          ),
          const SizedBox(height: 4),
          for (final hit in hits) _hitTile(context, hit),
          if (more > 0)
            TextButton(
              key: const ValueKey('query-more'),
              onPressed: () => setState(() => _shown += QueryBlockView.page),
              child: Text(
                l10n.queryShowMore(
                  more < QueryBlockView.page ? more : QueryBlockView.page,
                ),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.field,
        Padding(padding: const EdgeInsets.fromLTRB(10, 6, 0, 4), child: body),
      ],
    );
  }

  Widget _hitTile(BuildContext context, QueryHit hit) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final title = hit.noteTitle.isEmpty ? l10n.untitled : hit.noteTitle;

    switch (hit) {
      case NoteHit():
        final where = [
          if (hit.folderTitle case final folder? when folder.isNotEmpty) folder,
          DateFormat.yMMMd(locale).format(hit.modified),
        ].join(' · ');
        return _Line(
          key: ValueKey('query-hit-${hit.noteId}'),
          onTap: () => _open(hit.noteId),
          leading: Icon(
            Icons.description_outlined,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(where, style: small),
            ],
          ),
        );
      case TaskHit():
        final due = hit.due;
        final overdue = due != null && !hit.done && due.isOverdue();
        return _Line(
          key: ValueKey('query-hit-${hit.blockId}'),
          onTap: () => _open(hit.noteId, blockId: hit.blockId),
          leading: SizedBox(
            width: 18,
            height: 18,
            child: Checkbox(
              key: ValueKey('query-todo-${hit.blockId}'),
              value: hit.done,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (v) => _tick(hit, v ?? false),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hit.label,
                style:
                    hit.done
                        ? TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: scheme.outline,
                        )
                        : null,
              ),
              Text.rich(
                TextSpan(
                  children: [
                    if (due != null)
                      TextSpan(
                        text:
                            '${due.hasTime ? '${DateFormat.MMMd(locale).format(due.date)} ${DateFormat.Hm(locale).format(due.date)}' : DateFormat.MMMd(locale).format(due.date)} · ',
                        style: TextStyle(
                          color: overdue ? scheme.error : null,
                          fontWeight: overdue ? FontWeight.w600 : null,
                        ),
                      ),
                    TextSpan(text: title),
                  ],
                ),
                style: small,
              ),
            ],
          ),
        );
      case BlockHit():
        return _Line(
          key: ValueKey('query-hit-${hit.blockId}'),
          onTap: () => _open(hit.noteId, blockId: hit.blockId),
          leading: Icon(
            Icons.short_text,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(hit.text, maxLines: 3, overflow: TextOverflow.ellipsis),
              Text(title, style: small),
            ],
          ),
        );
    }
  }
}

/// One line of the result: a marker and what it says, tappable.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.leading,
    required this.child,
    required this.onTap,
  });

  final Widget leading;
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(6),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: leading),
          const SizedBox(width: 8),
          Expanded(child: child),
        ],
      ),
    ),
  );
}
