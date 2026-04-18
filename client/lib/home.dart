import 'dart:async';

import 'package:client/components/block_node_tile.dart';
import 'package:client/editor/editor.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/models/search_result.dart';
import 'package:client/services/database/block_content_database.dart';
import 'package:client/services/database/block_database.dart';
import 'package:client/services/factories/block_content_factory.dart';
import 'package:client/services/factories/block_factory.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_handler/share_handler.dart';

import 'package:client/theme/theme_provider.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<BlockNode> _nodes = [];

  // Search state
  String _searchQuery = '';
  List<SearchResult> _searchResults = [];
  bool _isSearching = false;

  // View mode state
  bool _isGridView = false;

  @override
  void initState() {
    super.initState();
    _loadBlocks();
    _initShareHandler();
  }

  Future<void> _loadBlocks() async {
    final blocks = await BlockDatabase.instance.listHomeBlocks();
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    final nodes = BlockNode.buildRootNodes(blocks, blockContents);
    setState(() => _nodes = nodes);
  }

  SharedMedia? sharedMedia;
  StreamSubscription? _subscription;

  // Platform messages are asynchronous, so we initialize in an async method.
  Future<void> _initShareHandler() async {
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
  // Navigation
  // ---------------------------------------------------------------------------

  Future<void> _navigateToEditor(
    BuildContext context,
    int order, {
    BlockNode? node,
  }) async {
    BlockNode editorNode;

    if (node == null) {
      editorNode = BlockNode.NoteFromScratch(order + 1);
    } else {
      // Load children from the DB before opening the editor.
      final childBlocks = await BlockDatabase.instance.getBlocksByNoteId(
        node.id,
      );
      final childContents = await BlockContentDatabase.instance
          .selectListBlockContent(childBlocks);
      final contentMap = {for (final c in childContents) c.blockId: c};

      node.children =
          childBlocks
              .map((b) => BlockNode.fromBlockAndContent(b, contentMap[b.id]!))
              .toList();

      editorNode = node;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Editor(node: editorNode)),
    );

    // Always reload so the home tree reflects all changes (edits, new notes,
    // notes that moved between folders while the editor was open, etc.).
    await _loadBlocks();
  }

  Future<void> _deleteNode(BlockNode node) async {
    await BlockDatabase.instance.deleteBlockWithChildren(node.id);
    await _loadBlocks();
  }

  Future<void> _onDroppedOntoFolder(BlockNode dropped, BlockNode target) async {
    if (dropped.id == target.id) return;
    await BlockDatabase.instance.updateBlockParent(dropped.id, target.id);
    await _loadBlocks();
  }

  Future<void> _onDroppedToRoot(BlockNode dropped) async {
    await BlockDatabase.instance.updateBlockParent(dropped.id, null);
    await _loadBlocks();
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  final TextEditingController _searchController = TextEditingController();

  Future<void> _onSearchChanged(String query) async {
    setState(() {
      _searchQuery = query;
      _isSearching = query.isNotEmpty;
    });

    if (query.isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    final results = await BlockContentDatabase.instance.searchBlocks(query);

    if (mounted) {
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    }
  }

  void _navigateToNoteFromSearch(BuildContext context, SearchResult result) {
    // Notes may be nested inside folders, so search the whole tree.
    final note = _findNodeById(result.noteId, _nodes);
    if (note == null) return;
    _navigateToEditor(context, 0, node: note);
  }

  BlockNode? _findNodeById(String id, List<BlockNode> nodes) {
    for (final n in nodes) {
      if (n.id == id) return n;
      final found = _findNodeById(id, n.children ?? []);
      if (found != null) return found;
    }
    return null;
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
                  final folder = BlockFactory.create(type: BlockType.folder);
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
                  await _loadBlocks();
                }
              },
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder),
            onPressed: () => _showCreateFolderDialog(context),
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
              _isGridView ? Icons.view_list : Icons.grid_view,
            ),
            onPressed: () => setState(() => _isGridView = !_isGridView),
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
              onChanged: _onSearchChanged,
              trailing: [
                IconButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = "";
                      _isSearching = false;
                    });
                  },
                  icon: Icon(Icons.clear),
                ),
              ],
            ),
          ),
        ),
      ),
      body:
          _searchQuery.isNotEmpty
              ? _buildSearchResults(context)
              : Column(
                children: [
                  // Drop zone to move any nested item back to the root level.
                  DragTarget<BlockNode>(
                    onWillAcceptWithDetails:
                        (details) =>
                            !_nodes.any((n) => n.id == details.data.id),
                    onAcceptWithDetails:
                        (details) => _onDroppedToRoot(details.data),
                    builder: (context, candidateData, _) {
                      final isHovered = candidateData.isNotEmpty;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: isHovered ? 48 : 6,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color:
                              isHovered
                                  ? Theme.of(
                                    context,
                                  ).colorScheme.secondaryContainer
                                  : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child:
                            isHovered
                                ? Text(
                                  'Move to root level',
                                  style: Theme.of(context).textTheme.bodySmall,
                                )
                                : null,
                      );
                    },
                  ),
                  Expanded(
                    child: _isGridView
                        ? GridView.builder(
                            padding: const EdgeInsets.all(8.0),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              childAspectRatio: 1.5,
                              crossAxisSpacing: 8.0,
                              mainAxisSpacing: 8.0,
                            ),
                            itemCount: _nodes.length,
                            itemBuilder: (context, index) {
                              final node = _nodes[index];
                              return BlockNodeTile(
                                node: node,
                                onTap: _navigateToEditor,
                                order: index,
                                onDelete: _deleteNode,
                                onDroppedOntoFolder: _onDroppedOntoFolder,
                                onDroppedToRoot: _onDroppedToRoot,
                              );
                            },
                          )
                        : ListView.builder(
                            itemCount: _nodes.length,
                            itemBuilder: (context, index) {
                              final node = _nodes[index];
                              return BlockNodeTile(
                                node: node,
                                onTap: _navigateToEditor,
                                order: index,
                                onDelete: _deleteNode,
                                onDroppedOntoFolder: _onDroppedOntoFolder,
                                onDroppedToRoot: _onDroppedToRoot,
                              );
                            },
                          ),
                  ),
                ],
              ),
      floatingActionButton:
          _searchQuery.isEmpty
              ? FloatingActionButton(
                onPressed: () => _navigateToEditor(context, _nodes.length),
                tooltip: 'Add Note',
                child: const Icon(Icons.add),
              )
              : null,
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

  Widget _buildSearchResults(BuildContext context) {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchResults.isEmpty) {
      return Center(
        child: Text(
          'No results for "$_searchQuery"',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return ListView.builder(
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final result = _searchResults[index];
        return _SearchResultTile(
          result: result,
          onTap: () => _navigateToNoteFromSearch(context, result),
        );
      },
    );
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
