import 'package:Cephal/components/breadcrumb_item.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:material_ui/material_ui.dart';

/// The path of the folder being shown, from the root (home icon) to the
/// folder itself. A long path keeps the root and the last two folders and
/// folds the others into a `…` menu; a narrow bar (phone) folds all but
/// the last. When it is still too wide, it scrolls and keeps its end in view.
class Breadcrumb extends StatelessWidget {
  final List<String> items;
  final void Function(int index) onTap;
  final Future<void> Function(int index, BlockNode node)? onDrop;

  /// While something is dragged: what is held over an item opens its folder,
  /// and the drag goes on in it (FR-4.15).
  final void Function(int index)? onHold;

  /// The folder an item stands for (null = the root), when Markdown files can
  /// be dropped on the items (FR-11.3).
  final String? Function(int index)? folderIdAt;

  /// While something is dragged: every folder of the path shows at once, in
  /// the width there is, so that each can take the drop (FR-4.3). Only a very
  /// deep path leaves out folders after the root.
  final bool expanded;

  /// The least width of a folder of the expanded path.
  static const minExpandedItemWidth = 64.0;

  /// Paths longer than this fold their middle into a menu.
  static const maxVisible = 4;

  /// Below this width, only the folder being shown stays in sight.
  static const narrowWidth = 320.0;

  const Breadcrumb({
    super.key,
    required this.items,
    required this.onTap,
    this.onDrop,
    this.onHold,
    this.folderIdAt,
    this.expanded = false,
  });

  Widget _item(int index) {
    final isLast = index == items.length - 1;
    final item = BreadcrumbItem(
      label: items[index],
      isLast: isLast,
      icon: index == 0 ? Icons.home_outlined : null,
      onTap: isLast ? null : () => onTap(index),
      // The folder shown takes a tile too, when it was opened by the drag.
      onDrop:
          onDrop == null || (isLast && !expanded)
              ? null
              : (node) => onDrop!(index, node),
      onHold: isLast || onHold == null ? null : () => onHold!(index),
    );
    // The last item is the folder being shown: it needs no region. During a
    // drag it has one all the same: a folder opened by the drag becomes the
    // last under the pointer, and must stay the same widget.
    return (isLast && !expanded) || folderIdAt == null
        ? item
        : ImportDropRegion(folderId: folderIdAt!(index), child: item);
  }

  Widget _folded(BuildContext context, List<int> hidden) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<int>(
      key: const ValueKey('breadcrumb-more'),
      tooltip: AppLocalizations.of(context).breadcrumbMore,
      position: PopupMenuPosition.under,
      onSelected: onTap,
      itemBuilder:
          (_) => [
            for (final i in hidden)
              PopupMenuItem(
                value: i,
                child: Row(
                  children: [
                    Icon(
                      i == 0 ? Icons.home_outlined : Icons.folder_outlined,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(items[i], overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
          ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Icon(Icons.more_horiz, size: 20, color: scheme.onSurfaceVariant),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final separator = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Icon(
        Icons.chevron_right,
        size: 18,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (expanded) {
          final fitting = (constraints.maxWidth / minExpandedItemWidth).floor();
          final count = fitting < 3 ? 3 : fitting;
          final shown = [
            for (var i = 0; i < items.length; i++)
              if (i == 0 || i > items.length - count) i,
          ];
          return Row(
            children: [
              for (final i in shown) ...[
                if (i != 0) separator,
                Flexible(key: ValueKey('crumb-$i'), child: _item(i)),
              ],
            ],
          );
        }
        // Narrow bars (phones) keep only the folder being shown in sight.
        final narrow = constraints.maxWidth < narrowWidth;
        final hidden = <int>[
          if (narrow && items.length > 1)
            for (var i = 0; i < items.length - 1; i++) i
          else if (items.length > maxVisible)
            for (var i = 1; i < items.length - 2; i++) i,
        ];
        final parts = <Widget>[];
        for (var i = 0; i < items.length; i++) {
          if (hidden.contains(i)) {
            if (i == hidden.first) {
              if (parts.isNotEmpty) parts.add(separator);
              parts.add(_folded(context, hidden));
            }
            continue;
          }
          if (parts.isNotEmpty) parts.add(separator);
          parts.add(_item(i));
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(mainAxisSize: MainAxisSize.min, children: parts),
        );
      },
    );
  }
}
