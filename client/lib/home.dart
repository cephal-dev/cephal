import 'dart:io';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_handler/share_handler.dart';

import 'package:client/components/block_list_view.dart';
import 'package:client/components/drop_zone.dart';
import 'package:client/components/expendablefab.dart';
import 'package:client/theme/theme_provider.dart';
import 'package:client/models/block.dart';
import 'package:client/models/search_result.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:client/services/database/block_database.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:client/services/home_state_manager.dart';
import 'package:client/services/navigation_service.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late HomeStateManager _stateManager;
  late NavigationService _navigationService;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _stateManager = HomeStateManager();
    _navigationService = NavigationService(_stateManager);
    _searchController = TextEditingController();
    _stateManager.loadBlocks();
    _initShareHandler();
  }

  SharedMedia? sharedMedia;
  StreamSubscription? _subscription;

  // Platform messages are asynchronous, so we initialize in an async method.
  Future<void> _initShareHandler() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return;
    }
    final handler = ShareHandlerPlatform.instance;

    // Handle media shared while app was closed
    sharedMedia = await handler.getInitialSharedMedia();
    if (sharedMedia != null) {
      _handleSharedMedia(sharedMedia!);
    }

    _subscription = handler.sharedMediaStream.listen((SharedMedia media) {
      _handleSharedMedia(media);
    });
    if (!mounted) return;

    setState(() {
      // _platformVersion = platformVersion;
    });
  }

  void _handleSharedMedia(SharedMedia media) {
    // Shared text
    if (media.content != null) {
      print('Shared text: ${media.content}');
    }

    // Shared files (images, videos, etc.)
    if (media.attachments != null) {
      for (final attachment in media.attachments!) {
        print('Shared file: ${attachment?.path}');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Folder creation
  // ---------------------------------------------------------------------------

  void _showCreateFolderDialog(BuildContext context) {
    final TextEditingController controller = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Create Folder'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: 'Enter folder name'),
          ),
          actions: [
            TextButton(
              child: const Text('Cancel'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            TextButton(
              child: const Text('Create'),
              onPressed: () async {
                if (controller.text.isNotEmpty) {
                  final folder = BlockFactory.create(
                    type: BlockType.folder,
                    parent: _stateManager.currentFolderId,
                  );
                  final folderContent = BlockContentFactory.create(
                    content: controller.text,
                    blockId: folder.id,
                  );
                  await BlockDatabase.instance.insertBlock(folder);
                  await BlockContentDatabase.instance.insertBlockContent(
                    folderContent,
                    folder,
                  );
                  Navigator.of(context).pop();
                  await _stateManager.refreshCurrentView();
                }
              },
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Media pickers
  // ---------------------------------------------------------------------------

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    if (result == null || result.files.single.path == null) return;
    await _navigationService.addMediaBlock(
      result.files.single.path!,
      BlockType.image,
    );
  }

  Future<void> _pickPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (result == null || result.files.single.path == null) return;
    await _navigationService.addMediaBlock(
      result.files.single.path!,
      BlockType.document,
    );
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
        return _SearchResultTile(
          result: result,
          onTap:
              () =>
                  _navigationService.navigateToNoteFromSearch(context, result),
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
    _subscription?.cancel();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Search result tile
// ---------------------------------------------------------------------------

class _SearchResultTile extends StatelessWidget {
  final SearchResult result;
  final VoidCallback onTap;

  const _SearchResultTile({required this.result, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final icon = _iconForType(result.blockType);
    final isNoteTitle = result.blockType == 'note';

    return ListTile(
      leading: Icon(icon, size: 20),
      title: Text(result.content, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle:
          isNoteTitle
              ? null
              : Text(
                result.noteTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
      onTap: onTap,
    );
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'note':
        return Icons.article_outlined;
      case 'heading1':
      case 'heading2':
      case 'heading3':
        return Icons.title;
      case 'listItem':
        return Icons.format_list_bulleted;
      case 'quote':
        return Icons.format_quote;
      case 'code':
        return Icons.code;
      default:
        return Icons.notes;
    }
  }
}
