import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/sync_status.dart';
import 'package:Cephal/components/settings_page.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/graph/global_graph_page.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CephalAppBar extends StatelessWidget implements PreferredSizeWidget {
  final HomeStateManager stateManager;

  /// "Create folder" in the menu, when the add button does not offer it
  /// ([AddButtonSettings.makesFolders]).
  final VoidCallback onCreateFolder;

  /// Opens the note of today (FR-4.11).
  final VoidCallback? onOpenToday;

  const CephalAppBar({
    super.key,
    required this.stateManager,
    required this.onCreateFolder,
    this.onOpenToday,
    this.onOpenCalendar,
    this.onNewFromTemplate,
    this.showActions = true,
    this.tabs = false,
  });

  /// Opens the calendar (FR-8.7); null when it is turned off.
  final VoidCallback? onOpenCalendar;

  /// "New note from a template" in the menu, where the add button does not
  /// offer it (phones); null leaves it out.
  final VoidCallback? onNewFromTemplate;

  /// False when the sidebar holds the actions (wide windows): the bar then
  /// shows the breadcrumb only.
  final bool showActions;

  /// Above the Notes tab (FR-14.5): today, the tasks and the settings are
  /// tabs, so the tags, the graph and the trash take their place as icons.
  final bool tabs;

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
    if (picked != null && picked != current) await service.setFormat(picked);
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

  /// The items of the sort menu (FR-4.7), shared with the sidebar; the one in
  /// use is ticked.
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

  /// The bar's actions on narrow windows: the note of today and the tasks
  /// stay in sight, the rest goes in a "More" menu.
  List<Widget> _actions(BuildContext context, AppLocalizations l10n) {
    MenuItemButton entry(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      Key? key,
    }) => MenuItemButton(
      key: key,
      leadingIcon: Icon(icon, size: 20),
      onPressed: onPressed,
      child: Text(label),
    );
    Widget submenu(
      IconData icon,
      String label,
      List<PopupMenuEntry<String>> items,
      void Function(String) onSelected, {
      Key? key,
    }) => SubmenuButton(
      key: key,
      leadingIcon: Icon(icon, size: 20),
      menuChildren: [
        for (final item in items)
          if (item is PopupMenuItem<String>)
            MenuItemButton(
              key: item.key,
              onPressed:
                  item.enabled && item.value != null
                      ? () => onSelected(item.value!)
                      : null,
              child: item.child,
            )
          else
            const Divider(height: 8),
      ],
      child: Text(label),
    );

    final tagsAction =
        () => TagsPage.open(context, context.read<NavigationService>());
    final graphAction =
        () => GlobalGraphPage.open(context, context.read<NavigationService>());
    final trashAction = () => TrashPage.open(context, stateManager);
    return [
      if (tabs) ...[
        IconButton(
          key: const ValueKey('open-tags'),
          icon: const Icon(Icons.sell_outlined),
          onPressed: tagsAction,
          tooltip: l10n.tags,
        ),
        IconButton(
          key: const ValueKey('open-graph'),
          icon: const Icon(Icons.hub_outlined),
          onPressed: graphAction,
          tooltip: l10n.globalGraphTitle,
        ),
        IconButton(
          key: const ValueKey('open-trash'),
          icon: const Icon(Icons.delete_outline),
          onPressed: trashAction,
          tooltip: l10n.trashTitle,
        ),
      ],
      if (!tabs && onOpenToday != null)
        IconButton(
          key: const ValueKey('open-today'),
          icon: const Icon(Icons.today),
          onPressed: onOpenToday,
          tooltip: l10n.todayNote,
        ),
      if (!tabs && onOpenCalendar != null)
        IconButton(
          key: const ValueKey('open-calendar'),
          icon: const Icon(Icons.calendar_month_outlined),
          onPressed: onOpenCalendar,
          tooltip: l10n.calendarTitle,
        ),
      if (!tabs)
        IconButton(
          key: const ValueKey('open-tasks'),
          icon: const Icon(Icons.checklist),
          onPressed:
              () => TasksPage.open(context, context.read<NavigationService>()),
          tooltip: l10n.tasksTitle,
        ),
      // When a device is paired (FR-12.7).
      const SyncStatusButton(),
      ListenableBuilder(
        listenable: AddButtonSettings.instance,
        builder:
            (context, _) => MenuAnchor(
              alignmentOffset: const Offset(-180, 0),
              menuChildren: [
                if (!tabs) ...[
                  entry(Icons.sell_outlined, l10n.tags, tagsAction),
                  entry(
                    Icons.hub_outlined,
                    l10n.globalGraphTitle,
                    graphAction,
                    key: const ValueKey('open-graph'),
                  ),
                  entry(
                    Icons.delete_outline,
                    l10n.trashTitle,
                    trashAction,
                    key: const ValueKey('open-trash'),
                  ),
                ],
                if (!AddButtonSettings.instance.makesFolders)
                  entry(
                    Icons.create_new_folder_outlined,
                    l10n.createFolder,
                    onCreateFolder,
                    key: const ValueKey('menu-folder'),
                  ),
                if (onNewFromTemplate != null)
                  entry(
                    Icons.description_outlined,
                    l10n.newFromTemplate,
                    onNewFromTemplate!,
                    key: const ValueKey('menu-template'),
                  ),
                const Divider(height: 8),
                entry(
                  stateManager.isGridView ? Icons.view_list : Icons.grid_view,
                  stateManager.isGridView ? l10n.viewAsList : l10n.viewAsGrid,
                  stateManager.toggleViewMode,
                ),
                submenu(
                  Icons.sort,
                  l10n.sortMenu,
                  sortMenuItems(l10n, stateManager.sort),
                  (value) => onSortSelected(stateManager, value),
                  key: const ValueKey('sort-menu'),
                ),
                // The theme, the backups and the settings are on the settings
                // page (FR-14.6), a tab of its own on a phone.
                if (!tabs)
                  entry(
                    Icons.settings_outlined,
                    l10n.settingsMenu,
                    () => SettingsPage.open(context),
                    key: const ValueKey('settings-menu'),
                  ),
              ],
              builder:
                  (context, controller, _) => IconButton(
                    key: const ValueKey('more-actions'),
                    icon: const Icon(Icons.more_vert),
                    tooltip: l10n.moreActions,
                    onPressed:
                        () =>
                            controller.isOpen
                                ? controller.close()
                                : controller.open(),
                  ),
            ),
      ),
      const SizedBox(width: 4),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final path = stateManager.currentPath;
    // While something is dragged inside a folder, the bar gives its whole width
    // to the path: the parent folders are where to drop it (FR-4.3).
    final moving = stateManager.isDragging && path.isNotEmpty;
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
        onTap: (index) {
          // index 0 = Notes (root)
          final stepsToGoBack = path.length - index;
          for (int i = 0; i < stepsToGoBack; i++) {
            stateManager.navigateBack();
          }
        },
        folderIdAt:
            (index) =>
                index == 0 ? null : stateManager.currentPathIds[index - 1],
        onDrop: (index, node) {
          // index 0 = Notes (root) → parentId null
          // index N > 0 → folder at currentPathIds[N - 1]
          final targetId =
              index == 0 ? null : stateManager.currentPathIds[index - 1];
          return stateManager.moveNodeToParent(node, targetId);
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
