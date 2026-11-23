import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class CephalAppBar extends StatelessWidget implements PreferredSizeWidget {
  final HomeStateManager stateManager;
  final VoidCallback onCreateFolder;

  const CephalAppBar({
    super.key,
    required this.stateManager,
    required this.onCreateFolder,
  });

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
      actions: [
        IconButton(
          key: const ValueKey('open-tasks'),
          icon: const Icon(Icons.checklist),
          onPressed:
              () => TasksPage.open(context, context.read<NavigationService>()),
          tooltip: l10n.tasksTitle,
        ),
        IconButton(
          icon: const Icon(Icons.sell_outlined),
          onPressed:
              () => TagsPage.open(context, context.read<NavigationService>()),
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
          onSelected: (action) {
            if (action == 'create') {
              BackupActions.create(context);
            } else if (action == 'auto') {
              AutoBackupSettings.show(context);
            } else {
              BackupActions.restore(context, stateManager);
            }
          },
          itemBuilder:
              (_) => [
                PopupMenuItem(value: 'create', child: Text(l10n.backupCreate)),
                PopupMenuItem(value: 'auto', child: Text(l10n.autoBackupMenu)),
                PopupMenuItem(
                  value: 'restore',
                  child: Text(l10n.backupRestore),
                ),
              ],
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.language),
          tooltip: l10n.language,
          onSelected:
              (code) => context.read<LocaleProvider>().setLocale(
                code.isEmpty ? null : Locale(code),
              ),
          itemBuilder:
              (_) => [
                PopupMenuItem(value: '', child: Text(l10n.languageSystem)),
                const PopupMenuItem(value: 'en', child: Text('English')),
                const PopupMenuItem(value: 'fr', child: Text('Français')),
              ],
        ),
      ],
    );
  }
}
