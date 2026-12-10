import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/global_capture_settings.dart';
import 'package:Cephal/components/app_lock_settings.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/sync_status.dart';
import 'package:Cephal/components/semantic_settings.dart';
import 'package:Cephal/components/voice_settings.dart';
import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/components/spell_settings.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/graph/global_graph_page.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CephalAppBar extends StatelessWidget implements PreferredSizeWidget {
  final HomeStateManager stateManager;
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
  });

  /// Opens the calendar (FR-8.7); null when it is turned off.
  final VoidCallback? onOpenCalendar;

  /// "New note from a template" in the menu, where the add button does not
  /// offer it (phones); null leaves it out.
  final VoidCallback? onNewFromTemplate;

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
    if (picked != null && picked != current) await service.setFormat(picked);
  }

  /// The items of the backup menu, shared with the sidebar.
  static List<PopupMenuEntry<String>> backupMenuItems(AppLocalizations l10n) =>
      [
        PopupMenuItem(value: 'create', child: Text(l10n.backupCreate)),
        PopupMenuItem(value: 'auto', child: Text(l10n.autoBackupMenu)),
        PopupMenuItem(value: 'restore', child: Text(l10n.backupRestore)),
        PopupMenuItem(
          key: const ValueKey('import-markdown'),
          value: 'import',
          child: Text(l10n.importMarkdown),
        ),
        PopupMenuItem(
          key: const ValueKey('export-everything'),
          value: 'export',
          child: Text(l10n.exportEverything),
        ),
      ];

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

  /// The items of the settings menu, shared with the sidebar.
  static List<PopupMenuEntry<String>> settingsMenuItems(
    AppLocalizations l10n,
  ) => [
    PopupMenuItem(enabled: false, height: 32, child: Text(l10n.language)),
    PopupMenuItem(value: '', child: Text(l10n.languageSystem)),
    const PopupMenuItem(value: 'en', child: Text('English')),
    const PopupMenuItem(value: 'fr', child: Text('Français')),
    const PopupMenuDivider(),
    PopupMenuItem(value: 'daily-format', child: Text(l10n.dailyFormatMenu)),
    PopupMenuItem(value: 'daily-template', child: Text(l10n.dailyTemplateMenu)),
    PopupMenuItem(
      key: const ValueKey('calendar-settings'),
      value: 'calendar',
      child: Text(l10n.calendarTitle),
    ),
    const PopupMenuDivider(),
    PopupMenuItem(
      key: const ValueKey('semantic-settings'),
      value: 'semantic',
      child: Text(l10n.semanticMenu),
    ),
    PopupMenuItem(
      key: const ValueKey('voice-settings'),
      value: 'voice',
      child: Text(l10n.voiceModelMenu),
    ),
    PopupMenuItem(
      key: const ValueKey('spell-settings'),
      value: 'spell',
      child: Text(l10n.spellCheckTitle),
    ),
    PopupMenuItem(
      key: const ValueKey('sync-settings'),
      value: 'sync',
      child: Text(l10n.syncMenu),
    ),
    if (GlobalCapture.current?.desktop ?? false)
      PopupMenuItem(
        key: const ValueKey('capture-settings'),
        value: 'capture',
        child: Text(l10n.captureMenu),
      ),
    PopupMenuItem(
      key: const ValueKey('lock-settings'),
      value: 'app-lock',
      child: Text(l10n.lockMenu),
    ),
    const PopupMenuDivider(),
    PopupMenuItem(
      key: const ValueKey('shortcuts-help'),
      value: 'shortcuts',
      child: Text(l10n.shortcutsMenu),
    ),
  ];

  static void onSettingsSelected(BuildContext context, String value) {
    if (value == 'daily-format') {
      pickDailyFormat(context);
      return;
    }
    if (value == 'calendar') {
      CalendarSettingsDialog.show(context);
      return;
    }
    if (value == 'app-lock') {
      AppLockSettingsPage.open(context);
      return;
    }
    if (value == 'daily-template') {
      TemplatePicker.pickDaily(context);
      return;
    }
    if (value == 'semantic') {
      SemanticSettings.show(context);
      return;
    }
    if (value == 'voice') {
      VoiceSettings.show(context);
      return;
    }
    if (value == 'spell') {
      SpellSettings.show(context);
      return;
    }
    if (value == 'capture') {
      GlobalCaptureSettings.show(context);
      return;
    }
    if (value == 'sync') {
      SyncDevicesPage.show(context);
      return;
    }
    if (value == 'shortcuts') {
      ShortcutsHelp.show(context);
      return;
    }
    context.read<LocaleProvider>().setLocale(
      value.isEmpty ? null : Locale(value),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  /// The bar's actions on narrow windows: the note of today and the tasks
  /// stay in sight, the rest goes in a "More" menu.
  List<Widget> _actions(BuildContext context, AppLocalizations l10n) {
    final themeProvider = context.watch<ThemeProvider>();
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

    return [
      if (onOpenToday != null)
        IconButton(
          key: const ValueKey('open-today'),
          icon: const Icon(Icons.today),
          onPressed: onOpenToday,
          tooltip: l10n.todayNote,
        ),
      if (onOpenCalendar != null)
        IconButton(
          key: const ValueKey('open-calendar'),
          icon: const Icon(Icons.calendar_month_outlined),
          onPressed: onOpenCalendar,
          tooltip: l10n.calendarTitle,
        ),
      IconButton(
        key: const ValueKey('open-tasks'),
        icon: const Icon(Icons.checklist),
        onPressed:
            () => TasksPage.open(context, context.read<NavigationService>()),
        tooltip: l10n.tasksTitle,
      ),
      // When a device is paired (FR-12.7).
      const SyncStatusButton(),
      MenuAnchor(
        alignmentOffset: const Offset(-180, 0),
        menuChildren: [
          entry(
            Icons.sell_outlined,
            l10n.tags,
            () => TagsPage.open(context, context.read<NavigationService>()),
          ),
          entry(
            Icons.hub_outlined,
            l10n.globalGraphTitle,
            () => GlobalGraphPage.open(
              context,
              context.read<NavigationService>(),
            ),
            key: const ValueKey('open-graph'),
          ),
          entry(
            Icons.delete_outline,
            l10n.trashTitle,
            () => TrashPage.open(context, stateManager),
            key: const ValueKey('open-trash'),
          ),
          entry(
            Icons.create_new_folder_outlined,
            l10n.createFolder,
            onCreateFolder,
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
          entry(
            themeProvider.isDarkMode
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            themeProvider.isDarkMode ? l10n.themeLight : l10n.themeDark,
            themeProvider.toggleTheme,
          ),
          submenu(
            Icons.backup_outlined,
            l10n.backupMenu,
            backupMenuItems(l10n),
            (action) => onBackupSelected(context, stateManager, action),
          ),
          submenu(
            Icons.settings_outlined,
            l10n.settingsMenu,
            settingsMenuItems(l10n),
            (value) => onSettingsSelected(context, value),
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
