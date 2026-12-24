import 'package:Cephal/components/vault/vault_page.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/services/media_picker_service.dart';
import 'package:Cephal/services/photo_capture.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/create_note_drop_zone.dart';
import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/web/web_capture.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/fab.dart';
import 'package:Cephal/components/file_rename.dart';
import 'package:Cephal/components/voice_note_sheet.dart';
import 'package:Cephal/components/move_dialog.dart';
import 'package:Cephal/components/folder_creation_dialog.dart';
import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/home_list_bar.dart';
import 'package:Cephal/components/home_sidebar.dart';
import 'package:Cephal/components/home_tabs.dart';
import 'package:Cephal/components/settings_page.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/components/parent_edge_zone.dart';
import 'package:Cephal/components/pinned_section.dart';
import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/components/swipe_back.dart';
import 'package:Cephal/components/search_results.dart';
import 'package:Cephal/components/tag_suggestions.dart';
import 'package:Cephal/components/whats_new.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/markdown_importer.dart';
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
  /// The add button (FR-4.5): its size and its distance to the edges.
  static const double _addSize = 56;
  static const double _addMargin = 16;

  late HomeStateManager stateManager;
  late NavigationService navigationService;
  late ShareHandlerService shareHandlerService;

  @override
  void initState() {
    super.initState();
    shareHandlerService = context.read<ShareHandlerService>();
    _searchFocus.addListener(_onSearchFocus);
    _settingsFocus.addListener(_onSearchFocus);
    // Back empties the settings search first: the page follows its text.
    _settingsSearch.addListener(_onSearchFocus);
    // The calendar's buttons come and go with its setting (FR-8.7).
    CalendarSettings.instance.addListener(_onCalendarSettings);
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
    // What changed in this version, once after an update (FR-14.8).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) WhatsNew.showIfDue(context);
      _recoverPhoto();
    });

    // A voice note recorded from the tray appears in the list shown.
    GlobalCapture.current?.voice?.onSaved = (_) {
      if (mounted) stateManager.refreshCurrentView();
    };
    // "Open the note" in the recorder of that voice note.
    GlobalCapture.current?.onOpenNote = (id) {
      if (mounted) navigationService.openNoteById(context, id);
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

  /// Opens the calendar (FR-8.7); null while the user turned it off.
  VoidCallback? get _calendarAction =>
      CalendarSettings.instance.enabled ? _openCalendar : null;

  Future<void> _openCalendar() async {
    await CalendarPage.open(
      context,
      onOpenNote: (id) => navigationService.openNoteById(context, id),
    );
    if (mounted) await stateManager.refreshCurrentView();
  }

  void _onCalendarSettings() {
    if (!mounted) return;
    setState(() {
      // Its tab goes with the calendar.
      if (_tab == HomeTab.calendar && !CalendarSettings.instance.enabled) {
        _tab = HomeTab.notes;
      }
    });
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
    // The note of the Today tab is left too: back to the Notes tab.
    if (_tab == HomeTab.today) setState(() => _tab = HomeTab.notes);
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
    // Today's note is saved before a note opens over the tabs, and read
    // again when the home screen shows again (FR-14.5).
    context.read<NavigationService>().beforeNoteOpens = _saveToday;
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (_wasCurrent == false && current && _tab == HomeTab.today) {
      _todayKey.currentState?.reload();
    }
    _wasCurrent = current;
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

  /// An action of the add button's list (FR-4.5), for the folder shown.
  Future<void> _addAction(AddButtonAction action) => _adding.run(
    () => switch (action) {
      AddButtonAction.photo => _addPhoto(PhotoCapture.take),
      AddButtonAction.choosePhoto => _addPhoto(PhotoCapture.choose),
      AddButtonAction.voiceNote => _voiceNoteHere(),
      AddButtonAction.file => _addFile(),
      AddButtonAction.template => _newFromTemplate(),
      AddButtonAction.folder => _showCreateFolderDialog(context),
      // The two notes are the button's own.
      AddButtonAction.inboxNote ||
      AddButtonAction.folderNote => Future<void>.value(),
    },
  );

  final _adding = OneAtATime();

  Future<void> _voiceNoteHere() async {
    final id = await VoiceNoteSheet.record(
      context,
      parentId: stateManager.currentFolderId,
      inbox: false,
    );
    if (id == null || !mounted) return;
    await stateManager.refreshCurrentView();
    if (!mounted) return;
    await navigationService.openNoteById(context, id);
  }

  /// Adds the photos [from] gives (the camera or the library) to the folder
  /// shown.
  Future<void> _addPhoto(Future<PhotosAdded> Function(String?) from) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    String message;
    try {
      final photos = await from(stateManager.currentFolderId);
      if (photos.added + photos.failed == 0) return;
      await stateManager.refreshCurrentView();
      message =
          photos.failed == 0
              ? l10n.photoAdded(photos.added)
              : photos.added == 0
              ? l10n.photoFailed
              : l10n.photosPartly(photos.added, photos.failed);
    } on PlatformException catch (e) {
      debugPrint('The camera or the photo library did not open: $e');
      message =
          e.code.startsWith('camera_access')
              ? l10n.photoRefused
              : l10n.photoFailed;
    } catch (e) {
      debugPrint('Adding a photo failed: $e');
      message = l10n.photoFailed;
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// The photo taken or chosen while Android had closed the app (FR-4.5).
  Future<void> _recoverPhoto() async {
    if (!Platform.isAndroid) return;
    try {
      final photos = await PhotoCapture.recover();
      if (photos.added == 0 || !mounted) return;
      await stateManager.refreshCurrentView();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).photoRecovered(photos.added),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Recovering a photo failed: $e');
    }
  }

  Future<void> _addFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final folder = stateManager.currentFolderId;
    final path = await context.read<MediaPickerService>().pickFile();
    if (path == null || !mounted) return;
    if ((await FileAttachment.confirmLarge(context, [path])).isEmpty) return;
    var message = l10n.fileAdded;
    try {
      await CaptureService().addMedia(
        path,
        FileKinds.blockTypeFor(path),
        parentId: folder,
      );
      await stateManager.refreshCurrentView();
    } catch (e) {
      debugPrint('Adding a file failed: $e');
      message = l10n.fileAddFailed;
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Ctrl/Cmd+D: the note of today (FR-4.11), only from the home screen's
  /// route so that a dialog or an open note keeps the key. On a phone it is
  /// the Today tab (FR-14.5).
  Future<void> _dailyNote() async {
    if (HomeSidebar.fits(context)) {
      return navigationService.openDailyNote(context);
    }
    if (_tab == HomeTab.today) {
      return _todayKey.currentState?.reload(focus: true);
    }
    _todayFocus = true;
    await _selectTab(HomeTab.today);
  }

  /// The Today tab opens with the caret in its note (Ctrl/Cmd+D), not
  /// when its tab is tapped.
  var _todayFocus = false;

  // ---------------------------------------------------------------------------
  // Tabs (FR-14.5): on windows narrower than HomeSidebar.minWidth
  // ---------------------------------------------------------------------------

  HomeTab _tab = HomeTab.notes;
  final _todayKey = GlobalKey<TodayTabState>();
  var _tasksVersion = 0;
  var _calendarVersion = 0;
  final _settingsSearch = TextEditingController();
  final _settingsFocus = FocusNode();

  /// Whether the home route was the top one at the last look.
  bool? _wasCurrent;

  Future<void> _saveToday() async => _todayKey.currentState?.save();

  /// Shows [tab]; the tab shown again goes back to its start (the root
  /// folder, today, the calendar on today, the tasks read again, no
  /// settings search).
  Future<void> _selectTab(HomeTab tab) async {
    if (tab == _tab) {
      switch (tab) {
        case HomeTab.notes:
          stateManager.navigateToRoot();
        case HomeTab.today:
          await _todayKey.currentState?.reload();
        case HomeTab.calendar:
          setState(() => _calendarVersion++);
        case HomeTab.tasks:
          setState(() => _tasksVersion++);
        case HomeTab.settings:
          _settingsSearch.clear();
      }
      return;
    }
    if (_tab == HomeTab.today) await _saveToday();
    // Read once, when the tab is built (Ctrl/Cmd+D).
    if (tab != HomeTab.today) _todayFocus = false;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted) return;
    setState(() {
      _tab = tab;
      // Notes changed on another tab change the tasks.
      if (tab == HomeTab.tasks) _tasksVersion++;
    });
  }

  void _onSearchFocus() {
    if (mounted) setState(() {});
  }

  /// The search finds nothing of the vault (FR-11.17): a line opens it on
  /// the same words, where there is one.
  List<Widget> _vaultHit(HomeStateManager stateManager) {
    final query = stateManager.searchText.trim();
    if (query.isEmpty || !(Vault.current?.exists ?? false)) return const [];
    return [
      ListTile(
        key: const ValueKey('search-vault'),
        leading: const Icon(Icons.lock_outline),
        title: Text(AppLocalizations.of(context).vaultSearchFor(query)),
        onTap: () => VaultPage.open(context, search: query),
      ),
    ];
  }

  /// The settings named like the words searched (FR-14.6), after the notes.
  List<Widget> _settingsHits(HomeStateManager stateManager) {
    final query = stateManager.searchText;
    if (query.trim().isEmpty) return const [];
    final l10n = AppLocalizations.of(context);
    final hits = searchSettings(query, l10n, namesOnly: true).take(3);
    if (hits.isEmpty) return const [];
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(
          l10n.settingsMenu,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
      for (final hit in hits)
        ListTile(
          key: ValueKey('search-setting-${hit.section.name}-${hit.name}'),
          leading: Icon(hit.section.icon),
          title: Text(hit.name),
          subtitle: Text(hit.section.title(l10n)),
          onTap: () => SettingsPage.openSection(context, hit.section),
        ),
    ];
  }

  /// Saves content shared from another app into the Inbox (FR-9.2).
  Future<void> _onShared(SharedMedia media) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    // Reading a shared page takes a few seconds (FR-9.8).
    final page = CaptureService.sharedPage(media.content?.trim() ?? '');
    if (page != null && await WebCapture.capturesShared()) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.webCaptureReading),
          duration: const Duration(minutes: 1),
        ),
      );
    }
    final result = await CaptureService().handleShared(media);
    await stateManager.refreshCurrentView();
    if (!mounted) return;

    var message =
        result.saved == 0
            ? l10n.nothingToSave
            : l10n.savedToInbox(
              result.saved,
              CaptureService.inboxName,
              result.skipped,
            );
    if (result.unreadPages > 0) {
      final why = WebCaptureActions.reason(l10n, result.pageError!);
      message = '$message\n${l10n.webCaptureKeptAsLink(why)}';
    }
    messenger.hideCurrentSnackBar();
    // A file shared alone: its name is often known right then (#251).
    final file = result.fileIds.length == 1 ? result.fileIds.single : null;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration:
            file == null
                ? const Duration(seconds: 4)
                : const Duration(seconds: 10),
        // With an action a bar would stay until dismissed, hours later.
        persist: false,
        action:
            file == null
                ? null
                : SnackBarAction(
                  key: const ValueKey('shared-rename'),
                  label: l10n.rename,
                  onPressed: () => _renameShared(file),
                ),
      ),
    );
  }

  Future<void> _renameShared(String blockId) async {
    final content = await BlockContentDatabase.instance.selectBlockContent(
      blockId,
    );
    final reference = content.content;
    if (reference == null || reference.isEmpty || !mounted) return;
    await FileRename.ask(context, blockId: blockId, reference: reference);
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
          // Two lines at most, however long the title.
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title.isEmpty ? l10n.untitled : item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(l10n.movedToTrash),
            ],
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
    if (identical(target, MoveTarget.intoNote)) {
      await MoveDialog.pickNote(context, node);
      return;
    }
    await stateManager.moveNodeToParent(node, target.folderId);
  }

  /// A tile let go on the folder above, on a folder of the path, or in one
  /// opened during the drag (FR-4.15).
  Future<void> _moveDragged(
    BlockNode node,
    String? folderId,
    String name,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final undo = await stateManager.moveWithUndo(node, folderId);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.movedToFolder(name)),
          duration: const Duration(seconds: 8),
          // With an action a bar would stay until dismissed, hours later.
          persist: false,
          action: SnackBarAction(label: l10n.undo, onPressed: undo),
        ),
      );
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

  Future<void> _showCreateFolderDialog(BuildContext context) {
    return showDialog<void>(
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

  /// The search bar of the notes: at the top on a wide window, at the bottom
  /// above the tabs on a phone (FR-14.5). A tap on its chips and buttons
  /// keeps the keyboard; anywhere else hides it (FR-3.30).
  Widget _searchBar(
    HomeStateManager stateManager, {
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 12, 16, 4),
  }) => TextFieldTapRegion(
    child: CephalSearchBar(
      query: stateManager.searchQuery,
      tags: stateManager.activeTags,
      excludedTags: stateManager.excludedTags,
      onRemoveExcludedTag: stateManager.removeExcludedTag,
      onChanged: stateManager.onSearchChanged,
      onSubmitted: stateManager.submitSearch,
      onRemoveTag: stateManager.removeTagFilter,
      properties: stateManager.activeProperties,
      onRemoveProperty: stateManager.removePropertyFilter,
      onClear: stateManager.clearSearch,
      focusNode: _searchFocus,
      padding: padding,
    ),
  );

  Widget _suggestions(HomeStateManager stateManager) => TextFieldTapRegion(
    child: TagSuggestions(
      tags: stateManager.tagSuggestions,
      onSelected: stateManager.selectTagSuggestion,
      properties: stateManager.propertySuggestions,
      onPropertySelected: stateManager.selectPropertySuggestion,
    ),
  );

  /// The notes found, or the folder shown.
  Widget _notesContent(HomeStateManager stateManager) =>
      stateManager.isTextSearch
          ? CephalSearchResults(
            isSearching: stateManager.isSearching,
            query: stateManager.searchText,
            results: stateManager.searchResults,
            hybridResults: stateManager.hybridResults,
            isSemanticSearching: stateManager.isSemanticSearching,
            onTap: (result) => _openResult(result),
            onOpenBeside: (result) => _openResult(result, beside: true),
            footer: [
              ..._vaultHit(stateManager),
              ..._settingsHits(stateManager),
            ],
          )
          : SwipeBack(
            // Not under a filter: the list then shows notes
            // of every folder.
            onBack:
                stateManager.currentFolderId == null ||
                        stateManager.hasSearchInput
                    ? null
                    : stateManager.navigateBack,
            child: Stack(
              children: [
                Column(
                  children: [
                    PinnedSection(
                      items: stateManager.pinned,
                      onOpen: _openPinned,
                      onUnpin: (item) => stateManager.togglePin(item.id),
                      onReorder: stateManager.reorderPins,
                    ),
                    Expanded(
                      child: ParentEdgeZone(
                        manager: stateManager,
                        onMoved: _moveDragged,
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
                            key: ValueKey(stateManager.currentFolderId),
                            nodes: stateManager.nodes,
                            isGridView: stateManager.isGridView,
                            onDelete: _deleteNode,
                            onTap:
                                (context, order, {node}) =>
                                    _openTile(context, order, node),
                            onOpenBeside:
                                (node) => navigationService.openBeside(
                                  context,
                                  node.id,
                                ),
                            onDroppedOntoFolder:
                                stateManager.onDroppedOntoFolder,
                            onDroppedToRoot: stateManager.onDroppedToRoot,
                            onFolderTap:
                                (folder) =>
                                    navigationService.navigateToFolder(folder),
                            pinnedIds: {
                              for (final p in stateManager.pinned) p.id,
                            },
                            onMove: _moveNode,
                            onCreateNote:
                                (item) => CreateNoteDropZone.create(
                                  context,
                                  item,
                                  onCreated:
                                      (id) => navigationService.openNoteById(
                                        context,
                                        id,
                                      ),
                                ),
                            onTogglePin:
                                (node) => stateManager.togglePin(node.id),
                            onExport:
                                (node) =>
                                    ExportActions.exportBlock(context, node.id),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // A PDF, an image or a link being dragged can become a note.
                if (stateManager.dragged case final dragged?
                    when RefactoringService.canBecomeNote(dragged.type))
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: CreateNoteDropZone(
                      onCreated:
                          (id) => navigationService.openNoteById(context, id),
                    ),
                  ),
              ],
            ),
          );

  /// A phone's home (FR-14.5): the tab chosen, the search bar always in
  /// sight at the bottom, and the tabs under it. The keyboard lifts both;
  /// the tabs hide while it is up, the search bar too when the keyboard is
  /// for writing in the note of the Today tab.
  Widget _tabs(
    BuildContext context,
    HomeStateManager stateManager,
    Widget notes,
  ) {
    final l10n = AppLocalizations.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final searching = _searchFocus.hasFocus || _settingsFocus.hasFocus;
    final showSearch = keyboard == 0 || searching;
    final other = switch (_tab) {
      HomeTab.notes => const SizedBox.shrink(),
      HomeTab.today => TodayTab(key: _todayKey, focusBody: _todayFocus),
      HomeTab.calendar => CalendarPage(
        key: ValueKey('calendar-$_calendarVersion'),
        onOpenNote: (id) => navigationService.openNoteById(context, id),
      ),
      HomeTab.tasks => TasksPage(
        key: ValueKey('tasks-$_tasksVersion'),
        navigationService: navigationService,
      ),
      HomeTab.settings => Scaffold(
        appBar: AppBar(title: Text(l10n.settingsMenu)),
        body: SettingsPage(search: _settingsSearch),
      ),
    };
    // Typed on the Today, Calendar or Tasks tab, the search shows its notes
    // over it; back closes them.
    final resultsOver =
        _tab != HomeTab.notes &&
        _tab != HomeTab.settings &&
        stateManager.hasSearchInput;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    IndexedStack(
                      index: _tab == HomeTab.notes ? 0 : 1,
                      children: [
                        // The tabs under them already leave the phone's home
                        // bar its room: not twice, under the add buttons.
                        // The builder: this page's own context still counts
                        // the keyboard, left out above.
                        for (final tab in [notes, other])
                          Builder(
                            builder:
                                (context) => MediaQuery.removePadding(
                                  context: context,
                                  removeBottom: true,
                                  child: tab,
                                ),
                          ),
                      ],
                    ),
                    if (resultsOver)
                      Positioned.fill(
                        child: Material(
                          key: const ValueKey('results-over-tab'),
                          color: scheme.surface,
                          child: SafeArea(
                            bottom: false,
                            child: _notesContent(stateManager),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (showSearch)
                if (_tab == HomeTab.settings)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: SettingsSearchField(
                      controller: _settingsSearch,
                      focusNode: _settingsFocus,
                    ),
                  )
                else ...[
                  _suggestions(stateManager),
                  _searchBar(
                    stateManager,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  ),
                ],
              if (keyboard == 0)
                HomeTabBar(
                  tab: _tab,
                  onSelected: _selectTab,
                  calendar: CalendarSettings.instance.enabled,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    stateManager = context.watch<HomeStateManager>();
    navigationService = context.read<NavigationService>();

    return ChangeNotifierProvider<HomeStateManager>(
      create: (_) => stateManager,
      child: Consumer<HomeStateManager>(
        builder: (context, stateManager, child) {
          // Wide windows (desktop) have the actions in a sidebar at the left
          // instead of icons in the bar.
          final wide = HomeSidebar.fits(context);
          // Out of the way of the drop zones while something is dragged.
          final showAdd =
              !stateManager.hasSearchInput && !stateManager.isDragging;
          final notesPage = Scaffold(
            appBar: CephalAppBar(
              stateManager: stateManager,
              showActions: !wide,
              onDropped: _moveDragged,
            ),
            // The add buttons are in the body, not the scaffold's own: it would
            // put the message bars (undo a deletion) above them.
            body: Stack(
              children: [
                Column(
                  children: [
                    if (wide)
                      _searchBar(stateManager)
                    else if (!stateManager.isTextSearch)
                      HomeListBar(
                        stateManager: stateManager,
                        onCreateFolder: () => _showCreateFolderDialog(context),
                        onNewFromTemplate: _newFromTemplate,
                      ),
                    const AutoBackupBanner(),
                    if (wide) _suggestions(stateManager),
                    Expanded(child: _notesContent(stateManager)),
                  ],
                ),
                if (showAdd)
                  Positioned(
                    right: _addMargin,
                    bottom: _addMargin,
                    child: SafeArea(
                      child: CephalFab(
                        isVisible: true,
                        onAddNote:
                            () => navigationService.noteHere(
                              context,
                              stateManager.nodes.length,
                            ),
                        onQuickNote: _quickNote,
                        onVoiceNote: _voiceNote,
                        onAction: _addAction,
                      ),
                    ),
                  ),
              ],
            ),
          );
          final theme = Theme.of(context);
          final page = Theme(
            data: theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                // Beside the add button, on the same line.
                insetPadding: EdgeInsets.fromLTRB(
                  _addMargin,
                  5,
                  showAdd ? _addMargin + _addSize + 12 : _addMargin,
                  _addMargin,
                ),
                // The bar being narrower, "Undo" would go on a line of its own.
                actionOverflowThreshold: 0.5,
              ),
            ),
            child: notesPage,
          );
          // The system's back (Android button or gesture) empties the search
          // bar first, then shows the Notes tab, then goes up one folder; at
          // the root it is left to the system (FR-4.4, FR-14.5).
          final tab = wide ? HomeTab.notes : _tab;
          final searchShown =
              tab == HomeTab.settings
                  ? _settingsSearch.text.isNotEmpty
                  : stateManager.hasSearchInput;
          final scaffold = PopScope(
            canPop:
                !searchShown &&
                tab == HomeTab.notes &&
                stateManager.currentFolderId == null,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (searchShown && tab == HomeTab.settings) {
                _settingsSearch.clear();
              } else if (searchShown) {
                stateManager.clearSearch();
              } else if (tab != HomeTab.notes) {
                _selectTab(HomeTab.notes);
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
                          onNewFromTemplate: _newFromTemplate,
                          onCreateFolder:
                              () => _showCreateFolderDialog(context),
                          onOpenToday:
                              () => navigationService.openDailyNote(context),
                          onOpenCalendar: _calendarAction,
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(child: page),
                      ],
                    )
                    : _tabs(context, stateManager, page),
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
    CalendarSettings.instance.removeListener(_onCalendarSettings);
    TaskReminders.current?.onOpenNote = null;
    AppLockService.current?.onDataReplaced = null;
    GlobalCapture.current?.onCapture = null;
    GlobalCapture.current?.voice?.onSaved = null;
    GlobalCapture.current?.onOpenNote = null;
    _quickNoteShortcut?.detach();
    _dailyNoteShortcut?.detach();
    _switcherShortcut?.detach();
    _searchShortcut?.detach();
    _helpShortcut?.detach();
    _leaveShortcut?.detach();
    _searchFocus.dispose();
    _settingsFocus.dispose();
    _settingsSearch.dispose();
    shareHandlerService.dispose();
    super.dispose();
  }
}
