import 'package:client/services/home_state_manager.dart';
import 'package:client/theme/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class HomeAppBar extends StatefulWidget implements PreferredSizeWidget {
  final HomeStateManager stateManager;
  final VoidCallback onCreateFolder;

  const HomeAppBar({
    super.key,
    required this.stateManager,
    required this.onCreateFolder,
  });

  @override
  State<HomeAppBar> createState() => _HomeAppBarState();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 72.0);
}

class _HomeAppBarState extends State<HomeAppBar> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: widget.stateManager.searchQuery,
    );
  }

  @override
  void didUpdateWidget(HomeAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync the controller if the query was cleared externally (e.g. clear button).
    if (widget.stateManager.searchQuery != _searchController.text) {
      _searchController.text = widget.stateManager.searchQuery;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stateManager = widget.stateManager;

    return AppBar(
      title: Text(
        stateManager.currentPath.isEmpty
            ? 'Notes'
            : 'Notes > ${stateManager.currentPath.join(' > ')}',
      ),
      leading: stateManager.currentPath.isNotEmpty
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: stateManager.navigateBack,
              tooltip: 'Back',
            )
          : null,
      actions: [
        IconButton(
          icon: const Icon(Icons.create_new_folder),
          onPressed: widget.onCreateFolder,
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
              onPressed: () => themeProvider.toggleTheme(),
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
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(72.0),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: SearchBar(
            controller: _searchController,
            hintText: 'Search notes...',
            leading: const Icon(Icons.search),
            onChanged: stateManager.onSearchChanged,
            trailing: [
              if (stateManager.searchQuery.isNotEmpty)
                IconButton(
                  onPressed: () {
                    stateManager.clearSearch();
                    _searchController.clear();
                  },
                  icon: const Icon(Icons.clear),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
