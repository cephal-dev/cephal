import 'dart:async';

import 'package:client/components/fab.dart';
import 'package:client/components/search_bar.dart';
import 'package:client/components/search_results.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:client/components/block_list_view.dart';
import 'package:client/components/drop_zone.dart';
import 'package:client/components/folder_creation_dialog.dart';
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
  late HomeStateManager stateManager;
  late NavigationService navigationService;
  late MediaPickerService mediaPickerService;
  late ShareHandlerService _shareHandlerService;
  late ShareHandlerService shareHandlerService;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    shareHandlerService = context.read<ShareHandlerService>();
    shareHandlerService.initAndListen((media) {
      shareHandlerService.handleSharedMedia(media);
    });
    _searchController = TextEditingController();
  }

  // ---------------------------------------------------------------------------
  // Folder creation
  // ---------------------------------------------------------------------------

  void _showCreateFolderDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return FolderCreationDialog(
          parentFolderId: stateManager.currentFolderId,
          onFolderCreated: stateManager.refreshCurrentView,
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    stateManager = context.watch<HomeStateManager>();
    navigationService = context.read<NavigationService>();
    mediaPickerService = context.read<MediaPickerService>();

    return ChangeNotifierProvider<HomeStateManager>(
      create: (_) => stateManager,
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
                CephalSearchBar(
                  query: stateManager.searchQuery,
                  onChanged: stateManager.onSearchChanged,
                  onClear: stateManager.clearSearch,
                ),
                Expanded(
                  child:
                      stateManager.searchQuery.isNotEmpty
                          ? CephalSearchResults(
                            isSearching: stateManager.isSearching,
                            query: stateManager.searchQuery,
                            results: stateManager.searchResults,
                            onTap:
                                (result) => navigationService
                                    .navigateToNoteFromSearch(context, result),
                          )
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
                                          navigationService.navigateToEditor(
                                            context,
                                            order,
                                            node: node,
                                          ),
                                  onDroppedOntoFolder:
                                      stateManager.onDroppedOntoFolder,
                                  onDroppedToRoot: stateManager.onDroppedToRoot,
                                  onFolderTap:
                                      (folder) => navigationService
                                          .navigateToFolder(folder),
                                ),
                              ),
                            ],
                          ),
                ),
              ],
            ),
            floatingActionButton: CephalFab(
              isVisible: stateManager.searchQuery.isEmpty,
              onAddNote:
                  () => navigationService.navigateToEditor(
                    context,
                    stateManager.nodes.length,
                  ),
              onPickImage: () async {
                final path = await mediaPickerService.pickImage();
                if (path != null) {
                  await navigationService.addMediaBlock(path, BlockType.image);
                }
              },
              onPickPdf: () async {
                final path = await mediaPickerService.pickPdf();
                if (path != null) {
                  await navigationService.addMediaBlock(path, BlockType.document);
                }
              },
            ),
          );
        },
      ),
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
