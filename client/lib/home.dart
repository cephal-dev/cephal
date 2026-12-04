import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/components/voice_note_sheet.dart';
import 'package:Cephal/components/move_dialog.dart';
import 'package:Cephal/components/folder_creation_dialog.dart';
import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/home_sidebar.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/components/pinned_section.dart';
import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/components/swipe_back.dart';
import 'package:Cephal/components/search_results.dart';
import 'package:Cephal/components/tag_suggestions.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/quick_note_shortcut.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/share_handler_service.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/utils/one_at_a_time.dart';
import 'package:Cephal/services/app_lock_service.dart';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:share_handler/share_handler.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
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

    // A backup restored from the lock screen (forgotten code, FR-11.11)
    // replaced the notes: show the new ones.
    AppLockService.current?.onDataReplaced = () {
      stateManager.clearSearch();
      stateManager.loadBlocks();
    };

    // Tapping a task reminder opens its note (FR-3.22). A reminder that
    // launched the app is held by the service until this is set.
    final reminders = TaskReminders.current;
    if (reminders != null) {
      reminders.onOpenNote = (noteId) {
        if (mounted) {
          context.read<NavigationService>().openNoteById(context, noteId);
        }
      };
    }

    // The global shortcut opens a quick note from any app (FR-9.9).
    GlobalCapture.current?.onCapture = () {
      if (mounted) _quickNote();
    };

    // Ctrl/Cmd+N works from anywhere on desktop, whatever has the focus.
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      _quickNoteShortcut = QuickNoteShortcut(_quickNote)..attach();
      _dailyNoteShortcut = QuickNoteShortcut(
        _dailyNote,
        key: LogicalKeyboardKey.keyD,
        commandOnlyOnMac: true,
        when: _onHomeRoute,
      )..attach();
      _switcherShortcut = QuickNoteShortcut(
        _switchNote,
        key: LogicalKeyboardKey.keyK,
        commandOnlyOnMac: true,
      )..attach();
      _searchShortcut = QuickNoteShortcut(
        () => _searchFocus.requestFocus(),
        key: LogicalKeyboardKey.keyF,
        when: _onHomeRoute,
      )..attach();
      _leaveShortcut = QuickNoteShortcut(
        _backHome,
        key: LogicalKeyboardKey.keyW,
        commandOnlyOnMac: true,
        when: () => OpenEditors.current != null,
      )..attach();
      _helpShortcut = QuickNoteShortcut(
        () => ShortcutsHelp.show(context),
        key: LogicalKeyboardKey.slash,
        when: _onHomeRouteOrNote,
        allowShift: true,
      )..attach();
    }
  }

  QuickNoteShortcut? _switcherShortcut;
  QuickNoteShortcut? _searchShortcut;
  QuickNoteShortcut? _helpShortcut;
  QuickNoteShortcut? _leaveShortcut;
  final _leaving = OneAtATime();
  final _searchFocus = FocusNode();
  final _switching = OneAtATime();

  /// Ctrl/Cmd+W in a note (FR-3.19): saves what is open and comes back to the
  /// home screen, however many notes were opened on top of each other.
  Future<void> _backHome() => _leaving.run(() async {
    if (!await OpenEditors.saveAllForLeaving() || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await stateManager.refreshCurrentView();
  });

  /// The home screen is showing, nothing over it: an open note keeps its own
  /// Ctrl/Cmd+F, a dialog its keys.
  bool _onHomeRoute() => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  /// Not while a dialog is open (the list itself, the switcher…).
  bool _onHomeRouteOrNote() {
    if (!mounted) return false;
    var dialog = false;
    Navigator.of(context).popUntil((route) {
      dialog = route is PopupRoute;
      return true;
    });
    return !dialog;
  }

  /// Ctrl (Cmd on macOS) is held: a click opens the note beside (FR-4.12).
  static bool get _commandHeld {
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  /// A home tile: a note opens beside the note in use with Ctrl/Cmd.
  Future<void> _openTile(BuildContext context, int order, BlockNode? node) {
    if (node != null && node.type == BlockType.note && _commandHeld) {
      return navigationService.openBeside(context, node.id);
    }
    return navigationService.navigateToEditor(context, order, node: node);
  }

  /// A search result: in a note, beside with Ctrl/Cmd or "Open beside".
  Future<void> _openResult(SearchResult result, {bool beside = false}) {
    const notInNote = {'folder', 'document', 'image', 'file', 'webbookmark'};
    if ((beside || _commandHeld) && !notInNote.contains(result.blockType)) {
      return navigationService.openBeside(
        context,
        result.noteId,
        blockId: result.blockType == 'note' ? null : result.blockId,
      );
    }
    return navigationService.navigateToBlockFromSearch(context, result);
  }

  /// Ctrl/Cmd+K, from the home screen or a note (FR-3.19): pick a note by
  /// its name and open it, over whatever is open.
  Future<void> _switchNote() => _switching.run(() async {
    final picked = await NoteSwitcher.pick(context);
    if (picked == null || !mounted) return;
    if (picked.beside) {
      await navigationService.openBeside(context, picked.id);
    } else {
      await navigationService.openNoteById(context, picked.id);
    }
  });

  // ---------------------------------------------------------------------------
  // Markdown files dropped from the desktop (FR-11.3)
  // ---------------------------------------------------------------------------

  static final bool _canDropFiles =
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// Imports what was dropped: onto a folder or a breadcrumb item it goes in
  /// that folder, anywhere else in the folder being shown.
  Future<void> _onFilesDropped(DropDoneDetails details) async {
    final registry = ImportDropRegistry.instance;
    registry.hover(null);
    final target = registry.resolve(details.globalPosition);
    final parentId =
        target.found ? target.folderId : stateManager.currentFolderId;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final result = await MarkdownImporter().importPaths([
        for (final file in details.files) file.path,
      ], parentId: parentId);
      await stateManager.refreshCurrentView();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.importDone(result.notes, result.folders, result.skipped),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Import failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.importFailed)));
    }
  }

  // ---------------------------------------------------------------------------
  // Quick capture (FR-4.8)
  // ---------------------------------------------------------------------------

  static const _newNoteShortcut = 'new_note';

  QuickNoteShortcut? _quickNoteShortcut;
  QuickNoteShortcut? _dailyNoteShortcut;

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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isAndroid && !Platform.isIOS) return;
    // Titled in the current language; refreshed when the language changes.
    const QuickActions().setShortcutItems([
      ShortcutItem(
        type: _newNoteShortcut,
        localizedTitle: AppLocalizations.of(context).newNote,
      ),
    ]);
  }

  Future<void> _quickNote() => navigationService.quickNote(context);

  /// Records a voice note into the Inbox and opens it (FR-9.7).
  Future<void> _voiceNote() async {
    final id = await VoiceNoteSheet.record(context);
    if (id == null || !mounted) return;
    await stateManager.refreshCurrentView();
    if (!mounted) return;
    await navigationService.openNoteById(context, id);
  }

  /// Ctrl/Cmd+D: the note of today (FR-4.11), only from the home screen's
  /// route so that a dialog or an open note keeps the key.
  Future<void> _dailyNote() => navigationService.openDailyNote(context);

  /// Saves content shared from another app into the Inbox (FR-9.2).
  Future<void> _onShared(SharedMedia media) async {
    final result = await CaptureService().handleShared(media);
    await stateManager.refreshCurrentView();
    if (!mounted) return;

    final l10n = AppLocalizations.of(context);
    final message =
        result.saved == 0
            ? l10n.nothingToSave
            : l10n.savedToInbox(
              result.saved,
              CaptureService.inboxName,
              result.skipped,
            );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Delete (FR-5.14)
  // ---------------------------------------------------------------------------

  /// Deleting a note or folder that holds blocks referenced from elsewhere asks
  /// first and says how many references will break.
  Future<void> _deleteNode(BlockNode node) async {
    final count = await BlockReferenceDatabase.instance.countIntoSubtree(
      node.id,
    );
    if (count > 0) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: Text(
                AppLocalizations.of(context).deleteReferencedContentTitle,
              ),
              content: Text(
                AppLocalizations.of(context).deleteReferencedContentBody(count),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(AppLocalizations.of(context).cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(AppLocalizations.of(context).delete),
                ),
              ],
            ),
      );
      if (ok != true) return;
    }
    final item = await stateManager.deleteNode(node);
    if (!mounted) return;
    // No confirmation: it can be undone here, and later from the trash.
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            l10n.movedToTrash(item.title.isEmpty ? l10n.untitled : item.title),
          ),
          duration: const Duration(seconds: 8),
          // With an action a bar would stay until dismissed, hours later.
          persist: false,
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () async {
              try {
                await TrashService.instance.restore(item.id);
                await stateManager.refreshCurrentView();
              } catch (e) {
                debugPrint('Undo of a deletion failed: $e');
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.trashFailed)),
                );
              }
            },
          ),
        ),
      );
  }

  /// Moves a note, folder or file to the folder picked (FR-4.3), without
  /// dragging it.
  Future<void> _moveNode(BlockNode node) async {
    final target = await MoveDialog.pick(context, node);
    if (target == null || !mounted) return;
    await stateManager.moveNodeToParent(node, target.folderId);
  }

  // ---------------------------------------------------------------------------
  // Pinned items (FR-4.10)
  // ---------------------------------------------------------------------------

  /// Makes a note from a template in the folder showing (FR-6.7), or shows
  /// the Templates folder.
  Future<void> _newFromTemplate() async {
    final choice = await TemplatePicker.pick(context);
    if (!mounted) return;
    switch (choice) {
      case UseTemplate(:final templateId):
        final id = await TemplateService.instance.createNote(
          templateId,
          parentId: stateManager.currentFolderId,
        );
        if (!mounted) return;
        await navigationService.openNoteById(context, id);
      case OpenTemplatesFolder():
        final folder = await TemplateService.instance.ensureFolder();
        await stateManager.openFolderById(folder);
      case null:
        return;
    }
  }

  Future<void> _openPinned(PinnedItem item) async {
    if (item.isFolder) {
      await stateManager.openFolderById(item.id);
    } else {
      await navigationService.openNoteById(context, item.id);
    }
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
          // Wide windows (desktop) have the actions in a sidebar at the left
          // instead of icons in the bar.
          final wide = HomeSidebar.fits(context);
          final page = Scaffold(
            appBar: CephalAppBar(
              stateManager: stateManager,
              onCreateFolder: () => _showCreateFolderDialog(context),
              onOpenToday: () => navigationService.openDailyNote(context),
              onNewFromTemplate: CephalFab.onPhone ? _newFromTemplate : null,
              showActions: !wide,
            ),
            body: Column(
              children: [
                CephalSearchBar(
                  query: stateManager.searchQuery,
                  tags: stateManager.activeTags,
                  onChanged: stateManager.onSearchChanged,
                  onSubmitted: stateManager.submitSearch,
                  onRemoveTag: stateManager.removeTagFilter,
                  properties: stateManager.activeProperties,
                  onRemoveProperty: stateManager.removePropertyFilter,
                  onClear: stateManager.clearSearch,
                  focusNode: _searchFocus,
                ),
                const AutoBackupBanner(),
                TagSuggestions(
                  tags: stateManager.tagSuggestions,
                  onSelected: stateManager.selectTagSuggestion,
                  properties: stateManager.propertySuggestions,
                  onPropertySelected: stateManager.selectPropertySuggestion,
                ),
                Expanded(
                  child:
                      stateManager.isTextSearch
                          ? CephalSearchResults(
                            isSearching: stateManager.isSearching,
                            query: stateManager.searchText,
                            results: stateManager.searchResults,
                            hybridResults: stateManager.hybridResults,
                            isSemanticSearching:
                                stateManager.isSemanticSearching,
                            onTap: (result) => _openResult(result),
                            onOpenBeside:
                                (result) => _openResult(result, beside: true),
                          )
                          : SwipeBack(
                            // Not under a filter: the list then shows notes
                            // of every folder.
                            onBack:
                                stateManager.currentFolderId == null ||
                                        stateManager.hasSearchInput
                                    ? null
                                    : stateManager.navigateBack,
                            child: Column(
                              children: [
                                PinnedSection(
                                  items: stateManager.pinned,
                                  onOpen: _openPinned,
                                  onUnpin:
                                      (item) => stateManager.togglePin(item.id),
                                  onReorder: stateManager.reorderPins,
                                ),
                                Expanded(
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 280),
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
                                      onDelete: _deleteNode,
                                      onTap:
                                          (context, order, {node}) =>
                                              _openTile(context, order, node),
                                      onOpenBeside:
                                          (node) => navigationService
                                              .openBeside(context, node.id),
                                      onDroppedOntoFolder:
                                          stateManager.onDroppedOntoFolder,
                                      onDroppedToRoot:
                                          stateManager.onDroppedToRoot,
                                      onFolderTap:
                                          (folder) => navigationService
                                              .navigateToFolder(folder),
                                      pinnedIds: {
                                        for (final p in stateManager.pinned)
                                          p.id,
                                      },
                                      onMove: _moveNode,
                                      onTogglePin:
                                          (node) =>
                                              stateManager.togglePin(node.id),
                                      onExport:
                                          (node) => ExportActions.exportBlock(
                                            context,
                                            node.id,
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                ),
              ],
            ),
            floatingActionButton: CephalFab(
              isVisible: !stateManager.hasSearchInput,
              onAddNote:
                  () => navigationService.navigateToEditor(
                    context,
                    stateManager.nodes.length,
                  ),
              onQuickNote: _quickNote,
              onVoiceNote: _voiceNote,
              onFromTemplate: _newFromTemplate,
              onPickImage: () async {
                final path = await mediaPickerService.pickImage();
                if (path != null) {
                  await navigationService.addMediaBlock(path, BlockType.image);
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
              onPickFile: () async {
                final path = await mediaPickerService.pickFile();
                if (path == null || !context.mounted) return;
                final kept = await FileAttachment.confirmLarge(context, [path]);
                for (final file in kept) {
                  await navigationService.addMediaBlock(
                    file,
                    FileKinds.blockTypeFor(file),
                  );
                }
              },
            ),
          );
          // The system's back (Android button or gesture) empties the search
          // bar first, then goes up one folder; at the root it is left to the
          // system (FR-4.4).
          final scaffold = PopScope(
            canPop:
                !stateManager.hasSearchInput &&
                stateManager.currentFolderId == null,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (stateManager.hasSearchInput) {
                stateManager.clearSearch();
              } else {
                stateManager.navigateBack();
              }
            },
            child:
                wide
                    ? Row(
                      children: [
                        HomeSidebar(
                          stateManager: stateManager,
                          onNewFromTemplate:
                              CephalFab.onPhone ? _newFromTemplate : null,
                          onCreateFolder:
                              () => _showCreateFolderDialog(context),
                          onOpenToday:
                              () => navigationService.openDailyNote(context),
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(child: page),
                      ],
                    )
                    : page,
          );
          if (!_canDropFiles) return scaffold;
          return DropTarget(
            // A page on top of this one must not take the drops meant for it.
            enable: ModalRoute.of(context)?.isCurrent ?? true,
            onDragEntered:
                (d) => ImportDropRegistry.instance.hover(d.globalPosition),
            onDragUpdated:
                (d) => ImportDropRegistry.instance.hover(d.globalPosition),
            onDragExited: (_) => ImportDropRegistry.instance.hover(null),
            onDragDone: _onFilesDropped,
            child: scaffold,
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
    TaskReminders.current?.onOpenNote = null;
    AppLockService.current?.onDataReplaced = null;
    GlobalCapture.current?.onCapture = null;
    _quickNoteShortcut?.detach();
    _dailyNoteShortcut?.detach();
    _switcherShortcut?.detach();
    _searchShortcut?.detach();
    _helpShortcut?.detach();
    _leaveShortcut?.detach();
    _searchFocus.dispose();
    shareHandlerService.dispose();
    super.dispose();
  }
}
