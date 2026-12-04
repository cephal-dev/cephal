import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/query/query_board.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The label of a board's column, whose columns [group] makes.
String boardColumnLabel(
  AppLocalizations l10n,
  BoardGroup group,
  BoardColumn column,
) => switch (column.kind) {
  BoardColumnKind.value =>
    group is TagGroup ? '#${column.value}' : column.value!,
  BoardColumnKind.none => switch (group) {
    TagGroup() => l10n.boardNoTag,
    DueGroup() => l10n.boardNoDate,
    _ => l10n.boardNoValue,
  },
  BoardColumnKind.todo => l10n.boardToDo,
  BoardColumnKind.done => l10n.boardDone,
  BoardColumnKind.overdue => l10n.boardOverdue,
  BoardColumnKind.today => l10n.boardToday,
  BoardColumnKind.week => l10n.boardThisWeek,
  BoardColumnKind.later => l10n.boardLater,
};

/// A card being dragged, and the column it comes from.
class _CardDrag {
  const _CardDrag(this.card, this.from);
  final BoardCard card;
  final BoardColumn from;
}

class _ColumnDrag {
  const _ColumnDrag(this.column);
  final BoardColumn column;
}

/// A query's result as columns of cards (FR-8.8). Cards are dragged to
/// another column, which writes the change into the note, or to another
/// place in theirs; columns are dragged by their header. On phones a long
/// press starts the drag and the columns scroll sideways.
class QueryBoardView extends StatefulWidget {
  const QueryBoardView({
    super.key,
    required this.board,
    required this.onMoveCard,
    required this.onMoveColumn,
    required this.onOpen,
    required this.group,
  });

  final Board board;

  /// [card] dropped in [to] at [index] (among its cards without [card]).
  final void Function(
    BoardCard card,
    BoardColumn from,
    BoardColumn to,
    int index,
  )
  onMoveCard;

  /// [column] dropped at [index] (among the columns without it).
  final void Function(BoardColumn column, int index) onMoveColumn;
  final void Function(QueryHit hit) onOpen;

  /// What the columns are, for their labels.
  final BoardGroup group;

  static const columnWidth = 260.0;

  /// How many cards a column shows before "N more".
  static const page = 50;

  @override
  State<QueryBoardView> createState() => _QueryBoardViewState();
}

class _QueryBoardViewState extends State<QueryBoardView> {
  final _scroll = ScrollController();
  final _shown = <String, int>{};

  static bool get _touch =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final columns = widget.board.columns;
    return Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        key: const ValueKey('query-board'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final column in columns) ...[
              _column(context, column),
              const SizedBox(width: 10),
            ],
          ],
        ),
      ),
    );
  }

  Widget _draggable<T extends Object>({
    required T data,
    required Widget feedback,
    required Widget child,
    required Widget whileDragging,
  }) =>
      _touch
          ? LongPressDraggable<T>(
            data: data,
            feedback: feedback,
            childWhenDragging: whileDragging,
            child: child,
          )
          : Draggable<T>(
            data: data,
            feedback: feedback,
            childWhenDragging: whileDragging,
            child: child,
          );

  Widget _column(BuildContext context, BoardColumn column) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = boardColumnLabel(l10n, widget.group, column);
    final limit = _shown[column.id] ?? QueryBoardView.page;
    final cards = column.cards.take(limit).toList();
    final more = column.cards.length - cards.length;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color:
                    column.kind == BoardColumnKind.overdue
                        ? scheme.error
                        : null,
              ),
            ),
          ),
          Text(
            '${column.cards.length}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    // The header drags the column, and takes a column dropped on it.
    final movableHeader = DragTarget<_ColumnDrag>(
      onWillAcceptWithDetails: (d) => d.data.column.id != column.id,
      onAcceptWithDetails: (d) {
        final order = [
          for (final c in widget.board.columns)
            if (c.id != d.data.column.id) c.id,
        ];
        widget.onMoveColumn(d.data.column, order.indexOf(column.id));
      },
      builder:
          (context, candidates, _) => Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color:
                      candidates.isEmpty ? Colors.transparent : scheme.primary,
                  width: 3,
                ),
              ),
            ),
            child: _draggable<_ColumnDrag>(
              data: _ColumnDrag(column),
              feedback: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                color: scheme.surfaceContainerHigh,
                child: SizedBox(
                  width: QueryBoardView.columnWidth,
                  child: header,
                ),
              ),
              whileDragging: Opacity(opacity: 0.4, child: header),
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: KeyedSubtree(
                  key: ValueKey('board-column-header-${column.id}'),
                  child: header,
                ),
              ),
            ),
          ),
    );

    return DragTarget<_CardDrag>(
      key: ValueKey('board-column-${column.id}'),
      onWillAcceptWithDetails: (_) => column.acceptsCards,
      onAcceptWithDetails: (d) {
        final rest = [
          for (final c in column.cards)
            if (c.id != d.data.card.id) c,
        ];
        widget.onMoveCard(d.data.card, d.data.from, column, rest.length);
      },
      builder:
          (context, candidates, _) => Container(
            width: QueryBoardView.columnWidth,
            constraints: const BoxConstraints(minHeight: 120),
            decoration: BoxDecoration(
              color:
                  candidates.isEmpty
                      ? scheme.surfaceContainerLow
                      : scheme.secondaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                movableHeader,
                for (final card in cards) _card(context, card, column),
                if (more > 0)
                  TextButton(
                    key: ValueKey('board-more-${column.id}'),
                    onPressed:
                        () => setState(
                          () => _shown[column.id] = limit + QueryBoardView.page,
                        ),
                    child: Text(
                      l10n.boardMore(
                        more < QueryBoardView.page ? more : QueryBoardView.page,
                      ),
                    ),
                  ),
                if (column.cards.isEmpty && column.acceptsCards)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      l10n.boardEmptyColumn,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.outline,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
              ],
            ),
          ),
    );
  }

  Widget _card(BuildContext context, BoardCard card, BoardColumn column) {
    final scheme = Theme.of(context).colorScheme;
    final face = _CardFace(card: card, onTap: () => widget.onOpen(card.hit));
    return DragTarget<_CardDrag>(
      onWillAcceptWithDetails:
          (d) => column.acceptsCards && d.data.card.id != card.id,
      onAcceptWithDetails: (d) {
        final rest = [
          for (final c in column.cards)
            if (c.id != d.data.card.id) c.id,
        ];
        widget.onMoveCard(
          d.data.card,
          d.data.from,
          column,
          rest.indexOf(card.id),
        );
      },
      builder:
          (context, candidates, _) => Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color:
                      candidates.isEmpty ? Colors.transparent : scheme.primary,
                  width: 2,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
            child: _draggable<_CardDrag>(
              data: _CardDrag(card, column),
              feedback: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: QueryBoardView.columnWidth - 12,
                  child: _CardFace(card: card),
                ),
              ),
              whileDragging: Opacity(opacity: 0.3, child: face),
              child: KeyedSubtree(
                key: ValueKey('board-card-${card.id}'),
                child: face,
              ),
            ),
          ),
    );
  }
}

/// What a card shows: the title or the task's text, where it is, and the
/// properties of `show:`.
class _CardFace extends StatelessWidget {
  const _CardFace({required this.card, this.onTap});

  final BoardCard card;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final hit = card.hit;
    final noteTitle = hit.noteTitle.isEmpty ? l10n.untitled : hit.noteTitle;
    final (String title, String? where, bool done) = switch (hit) {
      TaskHit() => (hit.label, noteTitle, hit.done),
      NoteHit(:final folderTitle) => (
        noteTitle,
        folderTitle == null || folderTitle.isEmpty ? null : folderTitle,
        false,
      ),
      BlockHit() => (hit.text, noteTitle, false),
    };
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style:
                    done
                        ? TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: scheme.outline,
                        )
                        : null,
              ),
              if (where != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      Icon(
                        hit is TaskHit
                            ? Icons.description_outlined
                            : Icons.folder_outlined,
                        size: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          where,
                          style: small,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              for (final (key, value) in card.shown)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '$key: $value',
                    style: small,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
