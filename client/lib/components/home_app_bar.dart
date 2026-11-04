import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/tag_filter_bar.dart';
import 'package:Cephal/components/tags_page.dart';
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
    return AppBar(
      title:
          stateManager.currentPath.isEmpty
              ? const Text('Notes')
              : Breadcrumb(
                items: ['Notes', ...stateManager.currentPath],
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
                tooltip: 'Back',
              )
              : null,
      actions: [
        IconButton(
          icon: Icon(
            stateManager.isTagFiltering
                ? Icons.filter_alt
                : Icons.filter_alt_outlined,
          ),
          onPressed: () => showTagFilterSheet(context, stateManager),
          tooltip: 'Filter by tag',
        ),
        IconButton(
          icon: const Icon(Icons.sell_outlined),
          onPressed:
              () => TagsPage.open(context, context.read<NavigationService>()),
          tooltip: 'Tags',
        ),
        IconButton(
          icon: const Icon(Icons.create_new_folder),
          onPressed: onCreateFolder,
          tooltip: 'Create Folder',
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
              tooltip: 'Toggle Theme',
            );
          },
        ),
        IconButton(
          icon: Icon(
            stateManager.isGridView ? Icons.view_list : Icons.grid_view,
          ),
          onPressed: stateManager.toggleViewMode,
          tooltip: 'Toggle View',
        ),
      ],
    );
  }
}
