import 'package:client/services/home_state_manager.dart';
import 'package:client/theme/theme_provider.dart';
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
      title: Text(
        stateManager.currentPath.isEmpty
            ? 'Notes'
            : 'Notes > ${stateManager.currentPath.join(' > ')}',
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
