import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';

import 'package:flutter/material.dart';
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
    this.showActions = true,
  });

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
    } else {
      BackupActions.restore(context, stateManager);
    }
  }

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
  ];

  static void onSettingsSelected(BuildContext context, String value) {
    if (value == 'daily-format') {
      pickDailyFormat(context);
      return;
    }
    if (value == 'daily-template') {
      TemplatePicker.pickDaily(context);
      return;
    }
    context.read<LocaleProvider>().setLocale(
      value.isEmpty ? null : Locale(value),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppBar(
      title:
          stateManager.currentPath.isEmpty
              ? Text(l10n.notes)
              : Breadcrumb(
                items: [l10n.notes, ...stateManager.currentPath],
                onTap: (index) {
                  // index 0 = Notes (root)
                  if (index == 0) {
                    while (stateManager.currentPath.isNotEmpty) {
                      stateManager.navigateBack();
                    }
                  } else {
                    final stepsToGoBack =
                        stateManager.currentPath.length - index;

                    for (int i = 0; i < stepsToGoBack; i++) {
                      stateManager.navigateBack();
                    }
                  }
                },
                folderIdAt:
                    (index) =>
                        index == 0
                            ? null
                            : stateManager.currentPathIds[index - 1],
                onDrop: (index, node) {
                  // index 0 = Notes (root) → parentId null
                  // index N > 0 → folder at currentPathIds[N - 1]
                  final targetId =
                      index == 0
                          ? null
                          : stateManager.currentPathIds[index - 1];
                  return stateManager.moveNodeToParent(node, targetId);
                },
              ),
      leading:
          stateManager.currentPath.isNotEmpty
              ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: stateManager.navigateBack,
                tooltip: l10n.back,
              )
              : null,
      actions:
          showActions
              ? [
                if (onOpenToday != null)
                  IconButton(
                    key: const ValueKey('open-today'),
                    icon: const Icon(Icons.today),
                    onPressed: onOpenToday,
                    tooltip: l10n.todayNote,
                  ),
                IconButton(
                  key: const ValueKey('open-tasks'),
                  icon: const Icon(Icons.checklist),
                  onPressed:
                      () => TasksPage.open(
                        context,
                        context.read<NavigationService>(),
                      ),
                  tooltip: l10n.tasksTitle,
                ),
                IconButton(
                  icon: const Icon(Icons.sell_outlined),
                  onPressed:
                      () => TagsPage.open(
                        context,
                        context.read<NavigationService>(),
                      ),
                  tooltip: l10n.tags,
                ),
                IconButton(
                  key: const ValueKey('open-trash'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => TrashPage.open(context, stateManager),
                  tooltip: l10n.trashTitle,
                ),
                IconButton(
                  icon: const Icon(Icons.create_new_folder),
                  onPressed: onCreateFolder,
                  tooltip: l10n.createFolder,
                ),
                Consumer<ThemeProvider>(
                  builder: (context, themeProvider, child) {
                    return IconButton(
                      icon: Icon(
                        themeProvider.isDarkMode
                            ? Icons.brightness_7
                            : Icons.brightness_4,
                      ),
                      onPressed: themeProvider.toggleTheme,
                      tooltip: l10n.toggleTheme,
                    );
                  },
                ),
                IconButton(
                  icon: Icon(
                    stateManager.isGridView ? Icons.view_list : Icons.grid_view,
                  ),
                  onPressed: stateManager.toggleViewMode,
                  tooltip: l10n.toggleView,
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.backup_outlined),
                  tooltip: l10n.backupMenu,
                  onSelected:
                      (action) =>
                          onBackupSelected(context, stateManager, action),
                  itemBuilder: (_) => backupMenuItems(l10n),
                ),
                PopupMenuButton<String>(
                  key: const ValueKey('settings-menu'),
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: l10n.settingsMenu,
                  onSelected: (value) => onSettingsSelected(context, value),
                  itemBuilder: (_) => settingsMenuItems(l10n),
                ),
              ]
              : null,
    );
  }
}
