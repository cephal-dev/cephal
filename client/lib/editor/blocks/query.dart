import 'dart:async';

import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/query/query_completion.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/block_text_events.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_saved_events.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/sync/sync_applier.dart';

import 'package:flutter/services.dart';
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

/// The help shown beside a suggested word of a query.
String queryHintText(AppLocalizations l10n, QueryHint hint) => switch (hint) {
  QueryHint.kind => l10n.queryHintKind,
  QueryHint.due => l10n.queryHintDue,
  QueryHint.folder => l10n.queryHintFolder,
  QueryHint.created => l10n.queryHintCreated,
  QueryHint.modified => l10n.queryHintModified,
  QueryHint.sort => l10n.queryHintSort,
  QueryHint.limit => l10n.queryHintLimit,
  QueryHint.property => l10n.queryHintProperty,
};

/// A query block (FR-8.6): the query, typed in [field], and under it the
/// list it computes. The list is worked out again when the text changes,
/// and after a save, a sync or a change made elsewhere; it is never stored.
/// While the query is typed, the word under the caret is completed: tags,
/// property keys and values, the query's own words ([QueryCompletion]).
class QueryBlockView extends StatefulWidget {
  const QueryBlockView({
    super.key,
    required this.editorBlock,
    required this.field,
    this.completion,
  });

  final EditorBlock editorBlock;
  final Widget field;

  /// Where suggestions come from; the workspace when null.
  final QueryCompletion? completion;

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

  // The autocompletion.
  late final QueryCompletion _completion =
      widget.completion ?? QueryCompletion();
  CompletionSlot? _slot;
  var _suggestions = const <QuerySuggestion>[];
  var _index = 0;
  var _asks = 0;

  /// The text on which Escape put the suggestions away, until it changes.
  String? _dismissedFor;

  TextEditingController get _controller => widget.editorBlock.controller;
  FocusNode get _focus => widget.editorBlock.focusNode;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
    _focus.addListener(_complete);
    widget.editorBlock.onViewKey = _onKey;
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
    _focus.removeListener(_complete);
    if (widget.editorBlock.onViewKey == _onKey) {
      widget.editorBlock.onViewKey = null;
    }
    _again?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  void _onText() {
    _complete();
    if (_controller.text == _ranText) return;
    _runSoon(after: QueryBlockView.typingPause);
  }

  /// Looks for suggestions for the word under the caret.
  Future<void> _complete() async {
    final value = _controller.value;
    final selection = value.selection;
    final slot =
        _focus.hasFocus &&
                selection.isValid &&
                selection.isCollapsed &&
                value.text != _dismissedFor
            ? CompletionSlot.at(value.text, selection.baseOffset)
            : null;
    if (value.text != _dismissedFor) _dismissedFor = null;
    final ask = ++_asks;
    if (slot == null) {
      if (_suggestions.isNotEmpty && mounted) _hideSuggestions();
      return;
    }
    List<QuerySuggestion> found;
    try {
      found = await _completion.suggest(slot);
    } catch (e) {
      debugPrint('Query suggestions failed: $e');
      found = const [];
    }
    if (!mounted || ask != _asks) return;
    setState(() {
      // Keep the line chosen when it is still there.
      final chosen = _index < _suggestions.length ? _suggestions[_index] : null;
      _slot = slot;
      _suggestions = found;
      final again = chosen == null ? -1 : found.indexOf(chosen);
      _index = again < 0 ? 0 : again;
    });
  }

  void _hideSuggestions() => setState(() {
    _slot = null;
    _suggestions = const [];
    _index = 0;
  });

  /// The arrows choose a suggestion, Enter or Tab takes it, Escape puts the
  /// list away; other keys go to the editor.
  bool _onKey(LogicalKeyboardKey key) {
    if (_suggestions.isEmpty) return false;
    final count = _suggestions.length;
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() => _index = (_index + 1) % count);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() => _index = (_index - 1 + count) % count);
      return true;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) {
      _accept(_suggestions[_index.clamp(0, count - 1)]);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      _dismissedFor = _controller.text;
      _hideSuggestions();
      return true;
    }
    return false;
  }

  void _accept(QuerySuggestion suggestion) {
    final slot = _slot;
    if (slot == null) return;
    final (text, caret) = QueryCompletion.apply(
      _controller.text,
      slot,
      suggestion,
    );
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
    );
    if (!_focus.hasFocus) _focus.requestFocus();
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
        if (_suggestions.isNotEmpty) _suggestionList(context),
        Padding(padding: const EdgeInsets.fromLTRB(10, 6, 0, 4), child: body),
      ],
    );
  }

  /// The suggestions for the word under the caret, under the query. A tap
  /// on one keeps the focus in the field ([TextFieldTapRegion]).
  Widget _suggestionList(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return TextFieldTapRegion(
      child: Container(
        key: const ValueKey('query-suggestions'),
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, suggestion) in _suggestions.indexed)
              InkWell(
                key: ValueKey('query-suggestion-${suggestion.insert}'),
                onTap: () => _accept(suggestion),
                child: Container(
                  color: i == _index ? scheme.secondaryContainer : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      Text(
                        suggestion.label,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          color:
                              i == _index
                                  ? scheme.onSecondaryContainer
                                  : scheme.onSurface,
                        ),
                      ),
                      if (suggestion.hint case final hint?) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            queryHintText(l10n, hint),
                            style: small,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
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
