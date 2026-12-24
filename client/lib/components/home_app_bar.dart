import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/sync_status.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/components/vault/vault_page.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/graph/global_graph_page.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CephalAppBar extends StatelessWidget implements PreferredSizeWidget {
  final HomeStateManager stateManager;

  const CephalAppBar({
    super.key,
    required this.stateManager,
    this.showActions = true,
    this.onDropped,
  });

  /// Moves what is let go on a folder of the path into it (null = root),
  /// named [name].
  final Future<void> Function(BlockNode node, String? folderId, String name)?
  onDropped;

  /// False when the sidebar holds the actions (wide windows): the bar then
  /// shows the breadcrumb only.
  final bool showActions;

  /// Lets the user pick how the title of the next daily notes is written.
  static Future<void> pickDailyFormat(BuildContext context) async {
    final service = DailyNoteService.instance;
    final current = await service.format();
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final example = DateTime.now();
    final picked = await showDialog<DailyTitleFormat>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: Text(l10n.dailyFormatTitle),
            children: [
              for (final format in DailyTitleFormat.values)
                SimpleDialogOption(
                  key: ValueKey('daily-format-${format.name}'),
                  onPressed: () => Navigator.pop(context, format),
                  child: Row(
                    children: [
                      Icon(
                        format == current
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(format.title(example, locale))),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(
                  l10n.dailyFormatHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
    );
    if (picked == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final home = context.read<HomeStateManager?>();
    await service.setFormat(picked);
    // Also when it is the one in use: a note made on a device that writes
    // it another way takes it.
    final count = await service.retitle(picked, locale: locale);
    await home?.refreshCurrentView();
    if (count == 0 && picked == current) return;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dailyFormatDone(count))),
    );
  }

  static void onBackupSelected(
    BuildContext context,
    HomeStateManager stateManager,
    String action,
  ) {
    if (action == 'create') {
      BackupActions.create(context);
    } else if (action == 'auto') {
      AutoBackupSettings.show(context);
    } else if (action == 'import') {
      ExportActions.importMarkdown(context, stateManager);
    } else if (action == 'export') {
      ExportActions.exportEverything(context);
    } else {
      BackupActions.restore(context, stateManager);
    }
  }

  static String sortLabel(AppLocalizations l10n, HomeSort sort) =>
      switch (sort) {
        HomeSort.manual => l10n.sortManual,
        HomeSort.title => l10n.sortTitle,
        HomeSort.created => l10n.sortCreated,
        HomeSort.modified => l10n.sortModified,
      };

  /// The items of the sidebar's sort menu (FR-4.7); the one in use is ticked.
  static List<PopupMenuEntry<String>> sortMenuItems(
    AppLocalizations l10n,
    HomeSort current,
  ) => [
    for (final sort in HomeSort.values)
      PopupMenuItem(
        key: ValueKey('sort-${sort.name}'),
        value: sort.name,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              child: sort == current ? const Icon(Icons.check, size: 18) : null,
            ),
            Text(sortLabel(l10n, sort)),
          ],
        ),
      ),
  ];

  static void onSortSelected(HomeStateManager stateManager, String value) =>
      stateManager.setSort(HomeSort.fromName(value));

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  /// The bar's actions on narrow windows, above the Notes tab (FR-14.5).
  /// How the list shows is in the strip under it (`HomeListBar`).
  List<Widget> _actions(BuildContext context, AppLocalizations l10n) => [
    IconButton(
      key: const ValueKey('open-tags'),
      icon: const Icon(Icons.sell_outlined),
      onPressed:
          () => TagsPage.open(context, context.read<NavigationService>()),
      tooltip: l10n.tags,
    ),
    IconButton(
      key: const ValueKey('open-graph'),
      icon: const Icon(Icons.hub_outlined),
      onPressed:
          () =>
              GlobalGraphPage.open(context, context.read<NavigationService>()),
      tooltip: l10n.globalGraphTitle,
    ),
    IconButton(
      key: const ValueKey('open-trash'),
      icon: const Icon(Icons.delete_outline),
      onPressed: () => TrashPage.open(context, stateManager),
      tooltip: l10n.trashTitle,
    ),
    // At the root only: in a folder its name needs the room.
    if (stateManager.currentFolderId == null)
      IconButton(
        key: const ValueKey('open-vault'),
        icon: const Icon(Icons.lock_outline),
        onPressed: () => VaultPage.open(context),
        tooltip: l10n.vaultTitle,
      ),
    // When a device is paired (FR-12.7).
    const SyncStatusButton(),
    const SizedBox(width: 4),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final path = stateManager.currentPath;
    // While something is dragged inside a folder, the bar gives its whole width
    // to the path: the parent folders are where to drop it (FR-4.3).
    // It keeps it when the drag opens the root.
    final moving =
        stateManager.isDragging &&
        (path.isNotEmpty || stateManager.dragged?.parentId != null);
    return AppBar(
      automaticallyImplyLeading: false,
      titleSpacing:
          moving
              ? 8
              : path.isEmpty
              ? 10
              : 0,
      title: Breadcrumb(
        expanded: moving,
        items: [l10n.notes, ...path],
        // index 0 = Notes (root)
        onTap: (index) => stateManager.navigateUp(path.length - index),
        // Not under a filter: the list shows notes of every folder.
        onHold:
            stateManager.hasSearchInput
                ? null
                : (index) => stateManager.navigateUp(path.length - index),
        folderIdAt:
            (index) =>
                index == 0 ? null : stateManager.currentPathIds[index - 1],
        onDrop: (index, node) {
          // index 0 = Notes (root) → parentId null
          // index N > 0 → folder at currentPathIds[N - 1]
          final targetId =
              index == 0 ? null : stateManager.currentPathIds[index - 1];
          final name = index == 0 ? l10n.notes : path[index - 1];
          return onDropped?.call(node, targetId, name) ??
              stateManager.moveNodeToParent(node, targetId);
        },
      ),
      leading:
          path.isNotEmpty && !moving
              ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: stateManager.navigateBack,
                tooltip: l10n.back,
              )
              : null,
      actions: showActions && !moving ? _actions(context, l10n) : null,
    );
  }
}
