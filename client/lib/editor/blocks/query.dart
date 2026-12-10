import 'dart:async';

import 'package:Cephal/editor/blocks/query_board_view.dart';
import 'package:Cephal/editor/editor_block.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/editor/widgets/query_help.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/query/query_board.dart';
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
    QueryErrorKind.badGroup => l10n.queryErrorGroup(word),
    QueryErrorKind.boardNeedsGroup => l10n.queryErrorBoardGroup,
    QueryErrorKind.boardOfBlocks => l10n.queryErrorBoardBlocks,
    QueryErrorKind.groupNeedsTasks => l10n.queryErrorGroupTasks(word),
    QueryErrorKind.showTooMany => l10n.queryErrorShow(word),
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
  QueryHint.root => l10n.queryHintRoot,
  QueryHint.created => l10n.queryHintCreated,
  QueryHint.modified => l10n.queryHintModified,
  QueryHint.sort => l10n.queryHintSort,
  QueryHint.limit => l10n.queryHintLimit,
  QueryHint.property => l10n.queryHintProperty,
  QueryHint.view => l10n.queryHintView,
  QueryHint.group => l10n.queryHintGroup,
  QueryHint.show => l10n.queryHintShow,
};

/// A query block (FR-8.6): the query, typed in [field], and under it the
/// list it computes, or with `view:board` its board (FR-8.8, [QueryBoardView]):
/// a card moved writes the change into its note, with an Undo, and the order
/// of the columns and cards is kept in the block's property
/// [BlockPropertyDatabase.keyBoard]. The list is worked out again when the text changes,
/// and after a save, a sync or a change made elsewhere; it is never stored.
/// While the query is typed, the word under the caret is completed: tags,
/// property keys and values, the query's own words ([QueryCompletion]).
/// An empty query lists all those words; the button beside the field opens
/// the help ([showQueryHelp]).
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
  ParsedQuery? _query;
  Board? _board;

  /// The board's order; [_layoutUnsaved] while the block is not in the
  /// database yet (written after the next save).
  BoardLayout _layout = const BoardLayout();
  var _layoutRead = false;
  var _layoutUnsaved = false;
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

  /// The line chosen, -1 for none.
  var _index = 0;
  var _asks = 0;

  /// The list is that of every command, shown for an empty query. No line
  /// is chosen until the down arrow: Enter, Tab and the up arrow stay the
  /// editor's.
  var _allCommands = false;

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
      NoteSavedEvents.stream.listen((_) {
        if (_layoutUnsaved) _saveLayout();
        _runSoon();
      }),
      RefactoringEvents.stream.listen((_) => _runSoon()),
      SyncEvents.stream.listen((_) {
        // Another device may have ordered the board.
        if (!_layoutUnsaved) _layoutRead = false;
        _runSoon();
      }),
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
    final typing =
        _focus.hasFocus &&
        selection.isValid &&
        selection.isCollapsed &&
        value.text != _dismissedFor;
    final slot =
        typing ? CompletionSlot.at(value.text, selection.baseOffset) : null;
    if (value.text != _dismissedFor) _dismissedFor = null;
    final ask = ++_asks;
    if (typing && value.text.trim().isEmpty) {
      if (_allCommands && _suggestions.isNotEmpty) return;
      setState(() {
        _allCommands = true;
        _slot = CompletionSlot(
          kind: CompletionKind.word,
          start: 0,
          end: value.text.length,
          typed: '',
        );
        _suggestions = QueryCompletion.commands;
        _index = -1;
      });
      return;
    }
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
      final chosen =
          _index >= 0 && _index < _suggestions.length
              ? _suggestions[_index]
              : null;
      _allCommands = false;
      _slot = slot;
      _suggestions = found;
      final again = chosen == null ? -1 : found.indexOf(chosen);
      _index = again < 0 ? 0 : again;
    });
  }

  void _hideSuggestions() => setState(() {
    _slot = null;
    _suggestions = const [];
    _allCommands = false;
    _index = 0;
  });

  /// The arrows choose a suggestion, Enter or Tab takes it, Escape puts the
  /// list away; other keys go to the editor.
  bool _onKey(LogicalKeyboardKey key) {
    if (_suggestions.isEmpty) return false;
    final count = _suggestions.length;
    if (_index < 0 &&
        key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.escape) {
      return false;
    }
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

  /// The help, whose examples replace the query.
  Future<void> _help() async {
    final example = await showQueryHelp(context);
    if (example == null || !mounted) return;
    _controller.value = TextEditingValue(
      text: example,
      selection: TextSelection.collapsed(offset: example.length),
    );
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
        _board = null;
      });
      return;
    }
    try {
      final db = await BlockDatabase.instance.database;
      final result = await QueryEngine(
        db,
      ).run(query, ownNoteId: widget.editorBlock.hostNoteId);
      Board? board;
      if (query.view == QueryView.board) {
        final boards = QueryBoard(db);
        if (!_layoutRead) {
          _layout = await boards.layoutOf(widget.editorBlock.node.id);
          _layoutRead = true;
        }
        board = await boards.build(query, result, layout: _layout);
      }
      if (!mounted || run != _runs) return;
      setState(() {
        _result = result;
        _query = query;
        _board = board;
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

  // ---------------------------------------------------------------------------
  // Board (FR-8.8)
  // ---------------------------------------------------------------------------

  /// Keeps [_layout], without what is no longer on the board.
  Future<void> _saveLayout() async {
    final board = _board;
    var layout = _layout;
    if (board != null) {
      layout = layout.keeping(
        {for (final c in board.columns) c.id},
        {
          for (final c in board.columns)
            for (final card in c.cards) card.id,
        },
      );
    }
    try {
      final db = await BlockDatabase.instance.database;
      _layoutUnsaved =
          !await QueryBoard(db).saveLayout(widget.editorBlock.node.id, layout);
    } catch (e) {
      debugPrint('The board order was not kept: $e');
      _layoutUnsaved = true;
    }
  }

  /// [board] with [card] taken out of its column and put at [index] of [to].
  static Board _moved(Board board, BoardCard card, BoardColumn to, int index) {
    final columns = [
      for (final c in board.columns)
        BoardColumn(
          c.kind,
          value: c.value,
          cards: [
            for (final other in c.cards)
              if (other.id != card.id) other,
          ],
        ),
    ];
    final target = columns.firstWhere((c) => c.id == to.id);
    target.cards.insert(index.clamp(0, target.cards.length), card);
    return Board(columns);
  }

  Future<void> _moveCard(
    BoardCard card,
    BoardColumn from,
    BoardColumn to,
    int index,
  ) async {
    final board = _board;
    final group = _query?.group;
    if (board == null || group == null) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final before = _layout;
    final target = board.columns.firstWhere((c) => c.id == to.id);
    _layout = _layout.withCardAt(card.id, to.id, index, [
      for (final c in target.cards) c.id,
    ]);
    setState(() => _board = _moved(board, card, to, index));
    await _saveLayout();
    if (from.id == to.id) return;

    Future<void> Function() undo;
    try {
      // Open editors write what they hold first: the change goes over it.
      await OpenEditors.saveAll();
      final db = await BlockDatabase.instance.database;
      undo = await QueryBoard(db).move(group, card, from, to);
    } catch (e) {
      debugPrint('The card was not moved: $e');
      _layout = before;
      await _saveLayout();
      await _run();
      messenger?.showSnackBar(SnackBar(content: Text(l10n.boardMoveFailed)));
      return;
    }
    await _run();
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.boardMoved(boardColumnLabel(l10n, group, to))),
          duration: const Duration(seconds: 8),
          // With an action a bar would stay until dismissed.
          persist: false,
          action: SnackBarAction(
            key: const ValueKey('board-undo'),
            label: l10n.boardUndo,
            onPressed: () async {
              try {
                await OpenEditors.saveAll();
                await undo();
                _layout = before;
                await _saveLayout();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.boardUndone)),
                );
              } catch (e) {
                debugPrint('The move was not undone: $e');
              }
              if (mounted) await _run();
            },
          ),
        ),
      );
  }

  Future<void> _moveColumn(BoardColumn column, int index) async {
    final board = _board;
    if (board == null) return;
    final order = [for (final c in board.columns) c.id];
    _layout = _layout.withColumnAt(column.id, index, order);
    setState(() => _board = Board(Board.arrange(board.columns, _layout)));
    await _saveLayout();
  }

  void _openHit(QueryHit hit) => switch (hit) {
    TaskHit(:final noteId, :final blockId) ||
    BlockHit(:final noteId, :final blockId) => _open(noteId, blockId: blockId),
    _ => _open(hit.noteId),
  };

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
          if (_board case final board?)
            QueryBoardView(
              board: board,
              group: _query?.group ?? const StateGroup(),
              onMoveCard: _moveCard,
              onMoveColumn: _moveColumn,
              onOpen: _openHit,
            )
          else
            for (final hit in hits) _hitTile(context, hit),
          if (more > 0 && _board == null)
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: widget.field),
            IconButton(
              key: const ValueKey('query-help-button'),
              onPressed: _help,
              tooltip: l10n.queryHelpTitle,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: scheme.onSurfaceVariant,
              icon: const Icon(Icons.help_outline),
            ),
          ],
        ),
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
