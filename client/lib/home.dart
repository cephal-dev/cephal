import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/drop_zone.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/components/folder_creation_dialog.dart';
import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/components/search_results.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/share_handler_service.dart';

import 'package:share_handler/share_handler.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:quick_actions/quick_actions.dart';

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late HomeStateManager stateManager;
  late NavigationService navigationService;
  late MediaPickerService mediaPickerService;
  late ShareHandlerService shareHandlerService;

  @override
  void initState() {
    super.initState();
    shareHandlerService = context.read<ShareHandlerService>();
    shareHandlerService.initAndListen(_onShared);
    _initQuickActions();
  }

  // ---------------------------------------------------------------------------
  // Quick capture (FR-4.8)
  // ---------------------------------------------------------------------------

  static const _newNoteShortcut = 'new_note';

  /// Long-press on the app icon offers "New note", which opens an empty note
  /// in the Inbox (Android and iOS).
  void _initQuickActions() {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    const quickActions = QuickActions();
    quickActions.initialize((type) {
      if (type != _newNoteShortcut) return;
      // On a cold start this fires before the first frame is built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _quickNote();
      });
    });
    quickActions.setShortcutItems(const [
      ShortcutItem(type: _newNoteShortcut, localizedTitle: 'New note'),
    ]);
  }

  Future<void> _quickNote() => navigationService.quickNote(context);

  /// Saves content shared from another app into the Inbox (FR-9.2).
  Future<void> _onShared(SharedMedia media) async {
    final result = await CaptureService().handleShared(media);
    await stateManager.refreshCurrentView();
    if (!mounted) return;

    final message =
        result.saved == 0
            ? 'Nothing to save from this share'
            : 'Saved ${result.saved} ${result.saved == 1 ? 'item' : 'items'} '
                'to ${CaptureService.inboxName}'
                '${result.skipped > 0 ? ' (${result.skipped} unsupported skipped)' : ''}';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
          return CallbackShortcuts(
            // Ctrl+N (Cmd+N on macOS): quick note into the Inbox.
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                  _quickNote,
              const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
                  _quickNote,
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                appBar: CephalAppBar(
                  stateManager: stateManager,
                  onCreateFolder: () => _showCreateFolderDialog(context),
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
                                        .navigateToBlockFromSearch(
                                          context,
                                          result,
                                        ),
                              )
                              : Column(
                                children: [
                                  DropZone(
                                    nodes: stateManager.nodes,
                                    onDroppedToRoot:
                                        stateManager.onDroppedToRoot,
                                  ),
                                  Expanded(
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 280,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder:
                                          (child, animation) => FadeTransition(
                                            opacity: animation,
                                            child: SlideTransition(
                                              position: Tween<Offset>(
                                                begin: const Offset(0.04, 0),
                                                end: Offset.zero,
                                              ).animate(animation),
                                              child: child,
                                            ),
                                          ),
                                      child: BlockListView(
                                        key: ValueKey(
                                          stateManager.currentFolderId,
                                        ),
                                        nodes: stateManager.nodes,
                                        isGridView: stateManager.isGridView,
                                        onDelete: stateManager.deleteNode,
                                        onTap:
                                            (context, order, {node}) =>
                                                navigationService
                                                    .navigateToEditor(
                                                      context,
                                                      order,
                                                      node: node,
                                                    ),
                                        onDroppedOntoFolder:
                                            stateManager.onDroppedOntoFolder,
                                        onDroppedToRoot:
                                            stateManager.onDroppedToRoot,
                                        onFolderTap:
                                            (folder) => navigationService
                                                .navigateToFolder(folder),
                                      ),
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
                  onQuickNote: _quickNote,
                  onPickImage: () async {
                    final path = await mediaPickerService.pickImage();
                    if (path != null) {
                      await navigationService.addMediaBlock(
                        path,
                        BlockType.image,
                      );
                    }
                  },
                  onPickPdf: () async {
                    final path = await mediaPickerService.pickPdf();
                    if (path != null) {
                      await navigationService.addMediaBlock(
                        path,
                        BlockType.document,
                      );
                    }
                  },
                ),
              ),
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
    shareHandlerService.dispose();
    super.dispose();
  }
}
