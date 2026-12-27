import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/components/backlinks_panel.dart';
import 'package:Cephal/components/swipe_back.dart';
import 'package:Cephal/components/export_actions.dart';
import 'package:Cephal/components/note_properties_sheet.dart';
import 'package:Cephal/components/related_notes_panel.dart';
import 'package:Cephal/components/version_history_page.dart';
import 'package:Cephal/editor/newer_note_view.dart';
import 'package:Cephal/editor/note_history.dart';
import 'package:Cephal/editor/refactor_action.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/editor/widgets/range_bar.dart';
import 'package:Cephal/editor/widgets/file_drop_area.dart';
import 'package:Cephal/editor/widgets/hidden_by_keyboard.dart';
import 'package:Cephal/editor/widgets/note_add_bar.dart';
import 'package:Cephal/editor/widgets/find_replace_bar.dart';
import 'package:Cephal/editor/widgets/refactoring_dialogs.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/note_titles.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/note_rename_events.dart';
import 'package:Cephal/services/note_saved_events.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:Cephal/sync/text_merge.dart';
import 'package:Cephal/utils/block_orders.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/graph/local_graph_page.dart';
import 'package:Cephal/components/note_switcher.dart';
import 'package:Cephal/components/note_outline_panel.dart';
import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/editor/todo_view.dart';
import 'package:Cephal/services/full_screen.dart';
import 'package:Cephal/utils/text_stats.dart';
import 'package:Cephal/editor/widgets/block_drop_targets.dart';
import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/editor/open_editors.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

part 'note_page/actions.dart';
part 'note_page/base.dart';
part 'note_page/incoming.dart';
part 'note_page/opening.dart';
part 'note_page/reading.dart';
part 'note_page/refactoring.dart';
part 'note_page/saving.dart';

class Editor extends StatefulWidget {
  final BlockNode node;

  /// A block to scroll to once the note is open (FR-5.13).
  final String? scrollToBlockId;

  /// The heading of a `[[Note#Heading]]` link to scroll to once the note is
  /// open (FR-5.15). A heading that is gone leaves the note at its top.
  final String? scrollToHeading;

  /// Opens with the caret in the first line under the title (FR-4.11).
  final bool focusBody;

  /// The two-note page holding this editor (FR-4.12), or null for a note
  /// on its own page.
  final PaneHost? pane;

  const Editor({
    super.key,
    required this.node,
    this.scrollToBlockId,
    this.scrollToHeading,
    this.focusBody = false,
    this.pane,
  });

  @override
  State<Editor> createState() => _EditorState();
}

/// The page of a note, in parts by what they are about (`note_page/`).
class _EditorState extends _NoteBase with _Saving, _Incoming, _Refactoring, _Reading, _Opening, _Actions {
  @override
  void initState() {
    super.initState();
    _baseline = _Saving._baselineOf(widget.node.children ?? const []);
    _savedNoteContent = widget.node.blockContent.content;
    _savedTitle = widget.node.blockContent.content?.trim() ?? '';
    _renameSubscription = NoteRenameEvents.stream.listen(
      (e) =>
          _editorKey.currentState?.renameLinkInBlocks(e.oldTitle, e.newTitle),
    );
    _refactorSubscription = RefactoringEvents.stream.listen(_onRefactored);
    _syncSubscription = SyncEvents.stream.listen(_onRemoteChanges);
    OpenEditors.add(this);
    _loadDailyDay();
    CalendarSettings.instance.addListener(_onCalendarSettings);
    if (widget.scrollToBlockId != null || widget.scrollToHeading != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToTarget());
    }
  }

  /// The text of a block changed.
  void _onContentChanged() {
    _scheduleAutosave();
    _findKey.currentState?.refresh();
  }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {}

  @override
  void dispose() {
    CalendarSettings.instance.removeListener(_onCalendarSettings);
    OpenEditors.remove(this);
    _autosaveTimer?.cancel();
    _renameSubscription?.cancel();
    _refactorSubscription?.cancel();
    _syncSubscription?.cancel();
    _history.dispose();
    _drag.dispose();
    _outline.dispose();
    _statsTimer?.cancel();
    _stats.dispose();
    if (_focusMode) FullScreen.set(false);
    super.dispose();
  }

  /// The note read-only, with the bar's way back (and out of a pane).
  Widget _newerPage() {
    final pane = widget.pane;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: pane == null,
        actions: [
          if (pane != null && pane.split)
            IconButton(
              key: const ValueKey('close-pane'),
              icon: const Icon(Icons.close),
              tooltip: AppLocalizations.of(context).closePane,
              onPressed: () => pane.close(this),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: NewerNoteView(node: widget.node),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_newer) return _pageAround(_newerPage());
    final wide =
        MediaQuery.sizeOf(context).width >= NoteOutlinePanel.sideMinWidth;
    Widget editorArea = Padding(
      padding: const EdgeInsets.all(12),
      child: RichTextEditor(
        key: _editorKey,
        node: widget.node,
        onNodesUpdated: _onNodesUpdated,
        onContentChanged: _onContentChanged,
        onNavigateToNote: _onNavigateToNote,
        onRefactor: _onRefactorRequested,
        history: _history,
        drag: _drag,
        touchRange: _touchRange,
        outline: _outline,
        onEdited: _onEdited,
        autofocus: widget.node.blockContent.content == null,
        focusBody: widget.focusBody,
        // On a phone, a note opens to go on writing (FR-3.31): not when it
        // was opened for a block or a heading, not in a pane. Desktop keeps
        // the caret out of the note: a right click there moves no caret into
        // a field that has the focus, so the spelling menu would miss words.
        focusEnd:
            _NoteBase._isPhone &&
            widget.scrollToBlockId == null &&
            widget.scrollToHeading == null &&
            widget.pane == null,
      ),
    );
    // Files dropped from the desktop are attached to the note (FR-9.12).
    editorArea = FileDropArea(
      onFiles: (paths) => _editorKey.currentState?.insertFiles(paths),
      child: editorArea,
    );
    if (_focusMode) {
      // A comfortable line length, in the middle of the screen.
      editorArea = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: editorArea,
        ),
      );
    } else if (wide) {
      editorArea = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: editorArea),
          ListenableBuilder(
            listenable: _outline,
            builder:
                (context, _) =>
                    _outline.shown
                        ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const VerticalDivider(width: 1),
                            SizedBox(
                              width: NoteOutlinePanel.width,
                              child: NoteOutlinePanel(
                                outline: _outline,
                                onSelect: _goToHeading,
                              ),
                            ),
                          ],
                        )
                        : const SizedBox.shrink(),
          ),
        ],
      );
    }

    final pane = widget.pane;
    final page = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _openFind,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openFind,
        // Focus mode takes the whole screen: not from a pane.
        if (pane == null) ...{
          const SingleActivator(LogicalKeyboardKey.f11): _toggleFocusMode,
          const SingleActivator(
                LogicalKeyboardKey.enter,
                control: true,
                shift: true,
              ):
              _toggleFocusMode,
          const SingleActivator(
                LogicalKeyboardKey.enter,
                meta: true,
                shift: true,
              ):
              _toggleFocusMode,
        },
        if (_focusMode)
          const SingleActivator(LogicalKeyboardKey.escape):
              () => _setFocusMode(false),
      },
      child: Scaffold(
        appBar:
            _focusMode
                ? null
                : AppBar(
                  automaticallyImplyLeading: pane == null,
                  actions:
                      pane != null
                          ? _paneActions(pane, wide)
                          : _pageActions(wide),
                ),
        body: SafeArea(
          // The bar is gone in focus mode: keep clear of the status bar.
          top: _focusMode,
          bottom: _focusMode,
          left: false,
          right: false,
          child: BlockDropOverlay(
            drag: _drag,
            loadTargets: _dropTargets,
            onDrop: _onBlockDropped,
            child: Column(
              children: [
                if (_findOpen)
                  FindReplaceBar(
                    key: _findKey,
                    editor: () => _editorKey.currentState,
                    onClose: () => setState(() => _findOpen = false),
                    beforeReplaceAll: _versionBeforeReplace,
                  ),
                Expanded(child: editorArea),
                if (_focusMode)
                  _orRangeBar(
                    _FocusBar(
                      stats: _stats,
                      onExit: () => _setFocusMode(false),
                    ),
                  )
                else
                  _underNote(),
              ],
            ),
          ),
        ),
      ),
    );

    return _pageAround(page);
  }

  /// What is under the text, hidden in focus mode: what is added to the note,
  /// then the notes linked and close to it. The buttons stay right above the
  /// keyboard, nothing over them nor the panels (#152, #184, #224): the panels
  /// are for reading, and hide while it is up (#283).
  Widget _underNote() => SafeArea(
    top: false,
    left: false,
    right: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _orRangeBar(
          NoteAddBar(
            noteId: widget.node.id,
            onPhoto:
                (path, previous) async => _editorKey.currentState?.insertPhoto(
                  path,
                  previous: previous,
                ),
            onDictate: () => _editorKey.currentState?.recordVoiceHere(),
          ),
        ),
        HiddenByKeyboard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BacklinksPanel(
                key: ValueKey('backlinks-${widget.node.id}-$_backlinksVersion'),
                noteId: widget.node.id,
                noteTitle: _savedTitle,
                onOpenNote: _onNavigateToNote,
                onOpenBeside:
                    (id, {blockId}) =>
                        _onNavigateToNote(id, blockId: blockId, beside: true),
              ),
              RelatedNotesPanel(
                key: ValueKey('related-${widget.node.id}-$_backlinksVersion'),
                noteId: widget.node.id,
                onOpenNote: _onNavigateToNote,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// [bar], or what can be done with a selection over several blocks while a
  /// finger made one (FR-3.34).
  Widget _orRangeBar(Widget bar) => ValueListenableBuilder(
    valueListenable: _touchRange,
    child: bar,
    builder:
        (context, touched, bar) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Kept: a photo may be on its way to the note.
            Visibility(visible: !touched, maintainState: true, child: bar!),
            if (touched) RangeBar(editor: () => _editorKey.currentState),
          ],
        ),
  );

  /// [page] as the note in use when tapped (FR-4.12), saved on the way back
  /// unless it is in a pane.
  Widget _pageAround(Widget page) {
    final pane = widget.pane;
    // A tap in the note makes it the one in use (FR-4.12).
    final used = Listener(
      onPointerDown: (_) {
        OpenEditors.used(this);
        pane?.makeActive(this);
      },
      child: page,
    );
    // In a pane, the page holding the panes saves both on back.
    if (pane != null) return used;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) {
          if (!await _ensureUniqueTitle()) return;
          await _save();
          if (!context.mounted) return;
          _setFocusMode(false);
          Navigator.pop(context, widget.node);
        }
      },
      // A swipe to the right closes the note, like the back button (FR-4.4):
      // the system's edge swipe of iOS is off while the pop waits for the save.
      child: SwipeBack(onBack: () => Navigator.maybePop(context), child: used),
    );
  }
}

/// The counts of the note, and of the selection when there is one, under
/// the text in focus mode (FR-3.27), with the way out.
class _FocusBar extends StatelessWidget {
  const _FocusBar({required this.stats, required this.onExit});

  final ValueNotifier<(TextStats, TextStats?)> stats;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: stats,
              builder: (context, value, _) {
                final (note, selection) = value;
                return Text(
                  selection == null
                      ? statsLine(l10n, note)
                      : l10n.statsSelection(statsLine(l10n, selection)),
                  key: const ValueKey('focus-stats'),
                  style: style,
                  textAlign: TextAlign.center,
                );
              },
            ),
          ),
          IconButton(
            key: const ValueKey('leave-focus-mode'),
            icon: const Icon(Icons.close_fullscreen),
            tooltip: l10n.focusModeExit,
            onPressed: onExit,
          ),
        ],
      ),
    );
  }
}
