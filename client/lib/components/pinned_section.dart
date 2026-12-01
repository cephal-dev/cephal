import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:material_ui/material_ui.dart';

/// The pinned notes and folders (FR-4.10): a row at the top of the home
/// screen, whatever folder is shown. Dragging an item changes its place; its
/// pin button takes it out of the row.
class PinnedSection extends StatelessWidget {
  const PinnedSection({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onUnpin,
    required this.onReorder,
  });

  final List<PinnedItem> items;
  final void Function(PinnedItem item) onOpen;
  final void Function(PinnedItem item) onUnpin;
  final void Function(int oldIndex, int newIndex) onReorder;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(
        children: [
          Tooltip(
            message: l10n.pinnedSection,
            child: Icon(
              Icons.push_pin,
              size: 18,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: SizedBox(
              height: 44,
              child: ReorderableListView.builder(
                key: const ValueKey('pinned-section'),
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorderItem: onReorder,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final title =
                      item.title.trim().isEmpty ? l10n.untitled : item.title;
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey('pinned-${item.id}'),
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 4,
                      ),
                      child: InputChip(
                        avatar: Icon(
                          item.isFolder ? Icons.folder : Icons.article_outlined,
                          size: 18,
                        ),
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: Text(title, overflow: TextOverflow.ellipsis),
                        ),
                        onPressed: () => onOpen(item),
                        deleteIcon: const Icon(Icons.push_pin, size: 16),
                        deleteButtonTooltipMessage: l10n.unpin,
                        onDeleted: () => onUnpin(item),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
