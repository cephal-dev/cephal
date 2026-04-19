import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:client/components/block_list_view.dart';
import 'package:client/components/drop_zone.dart';
import 'package:client/components/expendablefab.dart';
import 'package:client/components/folder_creation_dialog.dart';
import 'package:client/components/search_result_tile.dart';
import 'package:client/theme/theme_provider.dart';
import 'package:client/models/block.dart';
import 'package:client/services/home_state_manager.dart';
import 'package:client/services/media_picker_service.dart';
import 'package:client/services/navigation_service.dart';
import 'package:client/services/share_handler_service.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late HomeStateManager _stateManager;
  late NavigationService _navigationService;
  late MediaPickerService _mediaPickerService;
  late ShareHandlerService _shareHandlerService;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _stateManager = HomeStateManager();
    _navigationService = NavigationService(_stateManager);
    _mediaPickerService = MediaPickerService();
    _shareHandlerService = ShareHandlerService();
    _searchController = TextEditingController();
    
    _stateManager.loadBlocks();
    _initShareHandler();
  }

  // Platform messages are asynchronous, so we initialize in an async method.
  Future<void> _initShareHandler() async {
    await _shareHandlerService.init();
    
    // Listen for shared media changes
    _shareHandlerService.sharedMediaNotifier.addListener(() {
      final media = _shareHandlerService.sharedMediaNotifier.value;
      if (media != null) {
        _shareHandlerService.handleSharedMedia(media);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Folder creation
  // ---------------------------------------------------------------------------

  void _showCreateFolderDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return FolderCreationDialog(
          parentFolderId: _stateManager.currentFolderId,
          onFolderCreated: _stateManager.refreshCurrentView,
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Media pickers
  // ---------------------------------------------------------------------------

  Future<void> _pickImage() async {
    final path = await _mediaPickerService.pickImage();
    if (path == null) return;
    await _navigationService.addMediaBlock(path, BlockType.image);
  }

  Future<void> _pickPdf() async {
    final path = await _mediaPickerService.pickPdf();
    if (path == null) return;
    await _navigationService.addMediaBlock(path, BlockType.document);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<HomeStateManager>(
      create: (_) => _stateManager,
      child: Consumer<HomeStateManager>(
        builder: (context, stateManager, child) {
          return Scaffold(
            appBar: AppBar(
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
                  onPressed: () => _showCreateFolderDialog(context),
                  tooltip: 'Create Folder',
                ),
                Consumer<ThemeProvider>(
                  builder:
                      (ctx, ThemeProvider themeProvider, _) => IconButton(
                        icon: Icon(
                          themeProvider.isDarkMode
                              ? Icons.brightness_7
                              : Icons.brightness_4,
                        ),
                        onPressed: themeProvider.toggleTheme,
                        tooltip: 'Toggle Theme',
                      ),
                ),
                IconButton(
                  icon: Icon(
                    stateManager.isGridView ? Icons.view_list : Icons.grid_view,
                  ),
                  onPressed: stateManager.toggleViewMode,
                  tooltip: 'Toggle View',
                ),
              ],
            ),
            body: Column(
              children: [
                _buildSearchBar(context, stateManager),
                Expanded(
                  child:
                      stateManager.searchQuery.isNotEmpty
                          ? _buildSearchResults(context, stateManager)
                          : Column(
                            children: [
                              DropZone(
                                nodes: stateManager.nodes,
                                onDroppedToRoot: stateManager.onDroppedToRoot,
                              ),
                              Expanded(
                                child: BlockListView(
                                  nodes: stateManager.nodes,
                                  isGridView: stateManager.isGridView,
                                  onDelete: stateManager.deleteNode,
                                  onTap:
                                      (context, order, {node}) =>
                                          _navigationService.navigateToEditor(
                                            context,
                                            order,
                                            node: node,
                                          ),
                                  onDroppedOntoFolder:
                                      stateManager.onDroppedOntoFolder,
                                  onDroppedToRoot: stateManager.onDroppedToRoot,
                                  onFolderTap:
                                      (folder) => _navigationService
                                          .navigateToFolder(folder),
                                ),
                              ),
                            ],
                          ),
                ),
              ],
            ),
            floatingActionButton:
                stateManager.searchQuery.isEmpty
                    ? ExpandableFab(
                      distance: 100,
                      children: [
                        ActionButton(
                          icon: const Icon(Icons.note_add_outlined),
                          onPressed:
                              () => _navigationService.navigateToEditor(
                                context,
                                stateManager.nodes.length,
                              ),
                        ),
                        ActionButton(
                          icon: const Icon(Icons.image_outlined),
                          onPressed: _pickImage,
                        ),
                        ActionButton(
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          onPressed: _pickPdf,
                        ),
                      ],
                    )
                    : null,
          );
        },
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context, HomeStateManager stateManager) {
    // Sync controller if the query was cleared externally.
    if (stateManager.searchQuery.isEmpty && _searchController.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchController.clear(),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        controller: _searchController,
        onChanged: stateManager.onSearchChanged,
        decoration: InputDecoration(
          hintText: 'Search notes...',
          prefixIcon: const Icon(Icons.search),
          suffixIcon:
              stateManager.searchQuery.isNotEmpty
                  ? IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      stateManager.clearSearch();
                      _searchController.clear();
                    },
                  )
                  : null,
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          filled: true,
        ),
      ),
    );
  }

  Widget _buildSearchResults(
    BuildContext context,
    HomeStateManager stateManager,
  ) {
    if (stateManager.isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (stateManager.searchResults.isEmpty) {
      return Center(
        child: Text(
          'No results for "${stateManager.searchQuery}"',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return ListView.builder(
      itemCount: stateManager.searchResults.length,
      itemBuilder: (context, index) {
        final result = stateManager.searchResults[index];
        return SearchResultTile(
          result: result,
          onTap: () => _navigationService.navigateToNoteFromSearch(context, result),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // DISPOSE
  // ---------------------------------------------------------------------------

  @override
  void dispose() {
    _searchController.dispose();
    _shareHandlerService.dispose();
    super.dispose();
  }
}
