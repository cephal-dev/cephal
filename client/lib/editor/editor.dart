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
import 'package:Cephal/editor/widgets/file_drop_area.dart';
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

/// A block as the database had it when the editor last loaded or saved it:
/// a save writes only the blocks that differ from it (sync design §5.7).
class _Saved {
  const _Saved(this.parentId, this.order, this.type, this.text);

  _Saved.of(BlockNode node)
    : this(
        node.parentId,
        node.order,
        node.type,
        node.blockContent.content ?? '',
      );

  /// The note for a top-level block, the block above for a nested one
  /// (FR-3.28): an indent alone is a change.
  final String? parentId;
  final double order;
  final BlockType type;
  final String text;

  bool same(BlockNode node) =>
      node.parentId == parentId &&
      node.order == order &&
      node.type == type &&
      (node.blockContent.content ?? '') == text;
}

class _EditorState extends State<Editor> implements OpenEditor {
  /// The children as last loaded or saved, by id. A child not in it is new
  /// in this session; one in it but no longer in the note was deleted.
  late Map<String, _Saved> _baseline;

  /// The note's own content (its title) as last loaded or saved.
  String? _savedNoteContent;

  GlobalKey<RichTextEditorState> _editorKey = GlobalKey<RichTextEditorState>();

  /// Idle delay after the last keystroke before the note is saved (FR-3.18).
  static const _autosaveDelay = Duration(seconds: 2);

  Timer? _autosaveTimer;

  /// Title as last saved; a change from a non-empty value is a rename (FR-5.5).
  late String _savedTitle;

  StreamSubscription<NoteRenamed>? _renameSubscription;
  StreamSubscription<NotesRefactored>? _refactorSubscription;
  StreamSubscription<RemoteChanges>? _syncSubscription;

  /// The note was deleted by a refactoring (a merge): never save it again.
  bool _deleted = false;

  /// A version of the note was kept at the first save of this session.
  bool _versionedThisSession = false;

  /// The backlinks and related notes under the note, and their height, that
  /// the microphone button keeps above, open or closed, with the keyboard up
  /// or down (#184, #224).
  final _panelsKey = GlobalKey();
  double _panelsHeight = 0;

  void _measurePanels(Duration _) {
    if (!mounted) return;
    final box = _panelsKey.currentContext?.findRenderObject();
    final height = box is RenderBox && box.hasSize ? box.size.height : 0.0;
    if ((height - _panelsHeight).abs() > 0.5) {
      setState(() => _panelsHeight = height);
    }
  }

  /// Bumped to rebuild the backlinks panel when coming back from another note.
  int _backlinksVersion = 0;

  /// The find and replace bar is open (FR-3.23).
  bool _findOpen = false;
  final _findKey = GlobalKey<FindReplaceBarState>();

  /// Undo and redo of the note (FR-3.6), shown by the buttons of the bar.
  final NoteHistory _history = NoteHistory();
  final BlockDragController _drag = BlockDragController();

  /// Serialises saves so autosave and navigation never write concurrently.
  Future<void> _saveQueue = Future.value();

  /// The headings of the note (FR-4.13).
  final NoteOutline _outline = NoteOutline();

  /// Focus mode (FR-3.27): nothing but the text, full screen on desktop.
  bool _focusMode = false;

  /// The counts of the note and of the selection, shown in focus mode.
  final ValueNotifier<(TextStats, TextStats?)> _stats = ValueNotifier((
    TextStats.empty,
    null,
  ));
  Timer? _statsTimer;

  @override
  void initState() {
    super.initState();
    _baseline = _baselineOf(widget.node.children ?? const []);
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

  // ---------------------------------------------------------------------------
  // The calendar (FR-8.7)
  // ---------------------------------------------------------------------------

  /// The day of a daily note (FR-4.11), null for another note: its bar opens
  /// that day in the calendar.
  DateTime? _dailyDay;

  Future<void> _loadDailyDay() async {
    try {
      final db = await BlockDatabase.instance.database;
      final value =
          DailyNoteService.instance.draftOf(widget.node.id)?.key ??
          await BlockPropertyDatabase.getValue(
            db,
            widget.node.id,
            BlockPropertyDatabase.keyDaily,
          );
      final day = value == null ? null : QueryDay.tryParse(value)?.start;
      if (mounted && day != null) setState(() => _dailyDay = day);
    } catch (e) {
      debugPrint('Reading the day of the note failed: $e');
    }
  }

  void _onCalendarSettings() {
    if (mounted && _dailyDay != null) setState(() {});
  }

  bool get _showCalendar =>
      _dailyDay != null && CalendarSettings.instance.enabled;

  Future<void> _openCalendar() async {
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    await CalendarPage.open(
      context,
      day: _dailyDay,
      onOpenNote: (id) async {
        if (id == widget.node.id || !mounted) return;
        await _onNavigateToNote(id);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Open editors and two notes side by side (FR-4.12)
  // ---------------------------------------------------------------------------

  @override
  String get noteId => widget.node.id;

  @override
  bool get isVisible => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  Future<void> saveNow() => _save();

  @override
  Future<bool> saveForLeaving() async {
    if (!await _ensureUniqueTitle()) return false;
    await _save();
    return true;
  }

  @override
  Future<void> reveal({String? heading, String? blockId}) async {
    final editor = _editorKey.currentState;
    if (editor == null) return;
    var id = blockId;
    if (id == null && heading != null) {
      id = NoteOutline.find(editor.headings, heading)?.blockId;
    }
    if (id != null) await editor.scrollToBlock(id);
  }

  @override
  Future<bool> addTranscript(String blockId, List<String> paragraphs) async {
    if (!mounted || _deleted || _newer) return false;
    final editor = _editorKey.currentState;
    if (editor == null || !editor.addTranscript(blockId, paragraphs)) {
      return false;
    }
    await _save();
    return true;
  }

  /// Ctrl (Cmd on macOS) is held: a click on a link opens it beside.
  static bool get _commandHeld {
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  @override
  Future<void> openBeside(
    String noteId, {
    String? heading,
    String? blockId,
  }) async {
    if (noteId == widget.node.id) {
      return reveal(heading: heading, blockId: blockId);
    }
    final pane = widget.pane;
    if (pane != null) {
      return pane.openBeside(this, noteId, heading: heading, blockId: blockId);
    }
    // A narrow window has one pane: the note opens over this one.
    if (!NotePanes.fits(context)) {
      return _onNavigateToNote(
        noteId,
        heading: heading,
        blockId: blockId,
        beside: false,
      );
    }
    if (!await saveForLeaving()) return;
    final self = await NotePanes.load(widget.node.id);
    final target = await NotePanes.load(noteId);
    if (target == null || !mounted) return;
    if (self == null) {
      // This note was never saved (nothing typed): only the other one.
      return _onNavigateToNote(noteId, heading: heading, blockId: blockId);
    }
    _setFocusMode(false);
    await Navigator.of(context).pushReplacement(
      NotePanes.route(
        left: self,
        right: target,
        rightHeading: heading,
        rightBlockId: blockId,
      ),
    );
  }

  /// This note left the screen without a save: deleted by a refactoring or
  /// on another device.
  void _closeGone() {
    final pane = widget.pane;
    if (pane != null) {
      pane.gone(this);
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null) Navigator.of(context).removeRoute(route);
  }

  /// Brings the block or heading the note was opened for into view. On a
  /// phone the caret goes to its end, to write there, as it goes to the
  /// note's end when the note is opened for itself (FR-3.31).
  Future<void> _scrollToTarget() async {
    final editor = _editorKey.currentState;
    if (editor == null) return;
    var id = widget.scrollToBlockId;
    final heading = widget.scrollToHeading;
    if (id == null && heading != null) {
      id = NoteOutline.find(editor.headings, heading)?.blockId;
    }
    if (id != null) {
      await editor.scrollToBlock(id, focus: _isPhone && widget.pane == null);
    }
  }

  /// A heading of the outline was chosen (FR-4.13).
  void _goToHeading(String blockId) {
    _editorKey.currentState?.scrollToBlock(blockId);
  }

  // ---------------------------------------------------------------------------
  // Focus mode and counts (FR-3.27)
  // ---------------------------------------------------------------------------

  void _toggleFocusMode() => _setFocusMode(!_focusMode);

  void _setFocusMode(bool on) {
    if (on == _focusMode) return;
    setState(() => _focusMode = on);
    FullScreen.set(on);
    if (on) _updateStats();
  }

  void _onEdited() {
    if (!_focusMode) return;
    _statsTimer?.cancel();
    _statsTimer = Timer(const Duration(milliseconds: 150), _updateStats);
  }

  void _updateStats() {
    final editor = _editorKey.currentState;
    if (editor == null || !mounted) return;
    final selected = editor.selectionText;
    _stats.value = (
      TextStats.of(editor.bodyTexts),
      selected == null ? null : TextStats.of([selected]),
    );
  }

  /// The parent each block is saved with (FR-3.28): the block it is nested
  /// under when that block is still in this note, the note otherwise. The
  /// title is always a top-level block (nesting design I3).
  void _settleParents(List<BlockNode> children) {
    final noteId = widget.node.id;
    final ids = {for (final c in children) c.id};
    for (final child in children) {
      final parent = child.parentId;
      if (parent == null || parent == child.id || !ids.contains(parent)) {
        child.parentId = noteId;
      }
    }
    if (children.isNotEmpty) children.first.parentId = noteId;
  }

  /// Persists the note and all its children in a single transaction.
  /// Blocks that were deleted during this session are removed from the DB.
  Future<void> _persistNote() async {
    // Never rewrite a non-note block: its content is not a title.
    if (widget.node.type != BlockType.note) return;
    if (_deleted) return;
    // Read-only: it holds a block of a newer version (sync design §7.7).
    if (_newer) return;

    // A note nobody typed in is not worth keeping (an abandoned quick note
    // would only clutter the Inbox), nor a daily note that holds only the
    // title it was given (#219). A saved note that is emptied is still
    // saved: the user did that on purpose.
    final draft = DailyNoteService.instance.draftOf(widget.node.id);
    final worthKeeping =
        draft?.worthKeeping(widget.node) ?? !widget.node.hasNoText;
    if (!worthKeeping &&
        await BlockDatabase.instance.getBlockById(widget.node.id) == null) {
      return;
    }

    final children = widget.node.children ?? [];
    _settleParents(children);
    // `order` places a block among its siblings (FR-3.28): each group of
    // siblings is kept increasing in list order on its own.
    final siblings = <String, List<BlockNode>>{};
    for (final child in children) {
      (siblings[child.parentId!] ??= []).add(child);
    }
    siblings.values.forEach(BlockOrders.normalize);
    widget.node.blockContent.content =
        children.isNotEmpty ? children.first.blockContent.content : null;

    final db = await BlockDatabase.instance.database;
    // A note not saved yet has nothing in the database to compare with.
    final stored = await BlockDatabase.instance.getBlockById(widget.node.id);
    final baseline = stored == null ? const <String, _Saved>{} : _baseline;

    // A title change is a rename (FR-5.5): links are rewritten in the same
    // transaction as the note itself, so a crash cannot leave them stale.
    final newTitle = _title;
    final oldTitle = _savedTitle;
    final renamedFrom =
        oldTitle.isNotEmpty && newTitle.isNotEmpty && oldTitle != newTitle
            ? oldTitle
            : null;

    final removedFiles = <String>[];
    var tookVersion = false;
    var todoViews = const <String, TodoView>{};
    await db.transaction((txn) async {
      // 0. Keep the note as it is in the database before this save changes it
      // (FR-2.14): always at the first save of this editing session, then at
      // most every few minutes. A note not saved before has nothing to keep.
      await NoteVersions.instance.snapshotIfDue(
        txn,
        widget.node.id,
        force: !_versionedThisSession,
      );
      tookVersion = true;

      // 1. The note block: made by the first save, then only its content
      // (the title) when it changed. Its place is the home screen's: it is
      // not written from here, so a move made elsewhere stays.
      // A daily note's first save also makes its Journal and its day (#219).
      if (stored == null && draft != null) {
        await DailyNoteService.instance.place(txn, widget.node);
      }
      final noteBlock = widget.node.toBlock(parentId: widget.node.parentId);
      if (stored == null) {
        await BlockDatabase.instance.upsertBlock(noteBlock, txn: txn);
        if (draft != null) await DailyNoteService.instance.markDay(txn, draft);
        // Deleted elsewhere while open with edits here: it comes back
        // (sync design §5.2), and leaves this device's trash.
        await TrashService.instance.forgetBlockIn(txn, widget.node.id);
      }
      if (stored == null ||
          widget.node.blockContent.content != _savedNoteContent) {
        await BlockContentDatabase.instance.upsertBlockContent(
          widget.node.blockContent,
          noteBlock,
          txn: txn,
        );
      }

      // 2. The children this session changed or added; the others are left
      // as the database has them (sync design §5.7).
      final currentChildren = widget.node.children ?? [];
      final written = [
        for (final child in currentChildren)
          if (!(baseline[child.id]?.same(child) ?? false)) child,
      ];
      for (final childNode in written) {
        // An image or PDF a save put in the trash, brought back by an undo
        // (FR-3.6): it leaves the trash, its file stays with it.
        if (!baseline.containsKey(childNode.id) &&
            childNode.type.isAttachment) {
          await TrashService.instance.forgetBlockIn(txn, childNode.id);
        }
        final childBlock = childNode.toBlock(parentId: childNode.parentId);
        await BlockDatabase.instance.upsertBlock(childBlock, txn: txn);
        await BlockContentDatabase.instance.upsertBlockContent(
          childNode.blockContent,
          childBlock,
          txn: txn,
        );
      }

      // 3. Delete blocks that were removed during this editing session.
      final currentIds = currentChildren.map((n) => n.id).toSet();
      final deletedIds = baseline.keys.toSet().difference(currentIds);
      for (final id in deletedIds) {
        // An image or PDF taken out of the note goes to the trash, with its
        // file (FR-2.13). Anything else that disappeared is a block whose text
        // was merged into another or that was empty: nothing to keep.
        final type = await txn.query(
          'block',
          columns: ['type'],
          where: 'id = ?',
          whereArgs: [id],
        );
        final name = type.isEmpty ? null : type.first['type'];
        if (attachmentTypes.any((t) => t.name == name)) {
          await TrashService.instance.moveToTrashIn(txn, id);
          continue;
        }
        // Remember the files of removed rows before they go.
        removedFiles.addAll(await AttachmentStore.referencesInSubtree(txn, id));
        await BlockDatabase.instance.deleteBlock(id, txn: txn);
      }

      // 3b. Folded blocks (FR-3.29): a property, so it syncs.
      final folds = _editorKey.currentState?.foldChanges;
      todoViews = _editorKey.currentState?.todoViewChanges ?? const {};
      if (folds != null) {
        for (final id in folds.fold) {
          await BlockPropertyDatabase.setValue(
            txn,
            id,
            BlockPropertyDatabase.keyCollapsed,
            '1',
          );
        }
        for (final id in folds.unfold) {
          await BlockPropertyDatabase.deleteValue(
            txn,
            id,
            BlockPropertyDatabase.keyCollapsed,
          );
        }
      }

      // 3c. How each list of to-dos shows its ticked ones (FR-3.32).
      for (final MapEntry(key: id, value: view) in todoViews.entries) {
        final value = view.encode();
        if (value == null) {
          await BlockPropertyDatabase.deleteValue(
            txn,
            id,
            BlockPropertyDatabase.keyTodoView,
          );
        } else {
          await BlockPropertyDatabase.setValue(
            txn,
            id,
            BlockPropertyDatabase.keyTodoView,
            value,
          );
        }
      }

      // 4. Index the tags of the blocks written (FR-6.2).
      await TagDatabase.syncTags(txn, {
        for (final child in written)
          child.id: BlockParser.extractTags(_indexedText(child)),
      });

      // 5. Index the block references (FR-5.10).
      await BlockReferenceDatabase.syncRefs(txn, {
        for (final child in written)
          child.id: BlockParser.extractBlockRefIds(_indexedText(child)),
      });

      if (renamedFrom != null) {
        await LinkDatabase.rewriteLinkText(txn, renamedFrom, newTitle);
      }

      // What a second save in this session compares with.
      _baseline = _baselineOf(currentChildren);
      _savedNoteContent = widget.node.blockContent.content;
    });

    if (tookVersion) _versionedThisSession = true;
    if (draft != null) DailyNoteService.instance.saved(widget.node.id);
    _editorKey.currentState?.foldsSaved();
    _editorKey.currentState?.todoViewsSaved(todoViews);

    // FR-2.12: a file nobody uses any more is deleted with its last block.
    for (final reference in removedFiles) {
      await AttachmentStore.instance.deleteIfUnreferenced(db, reference);
    }

    // An emptied title is not a rename target: keep the last real title so
    // retyping one still rewrites the links to the old name.
    if (newTitle.isNotEmpty) _savedTitle = newTitle;

    // Sync the links table for every child block outside the transaction
    // (link_database uses its own DB handle).
    final currentChildren = widget.node.children ?? [];

    // Collect all unique link titles across all blocks, resolve in one query.
    final allTitles = <String>{
      for (final child in currentChildren)
        ...BlockParser.extractLinkTitles(_indexedText(child)),
    };
    final titleToId = await LinkDatabase.instance.getNoteIdsByTitles(
      allTitles.toList(),
    );

    await LinkDatabase.instance.syncLinksForBlocks({
      for (final child in currentChildren)
        child.id:
            BlockParser.extractLinkTitles(
              _indexedText(child),
            ).map((t) => titleToId[t]).whereType<String>().toList(),
    });

    if (renamedFrom != null) {
      NoteRenameEvents.emit(NoteRenamed(renamedFrom, newTitle));
    }

    // A due date added, changed or lost, an item checked: plan the reminders
    // again (FR-3.22).
    TaskReminders.requestResync();

    // The changed blocks get their vector again, in the background (FR-7.14).
    SemanticIndex.instance.requestUpdate(noteId: widget.node.id);

    // Query blocks of open notes compute their list again (FR-8.6).
    NoteSavedEvents.emit(NoteSaved(widget.node.id));
  }

  /// The text of [child] that links, tags and references are read from. Code
  /// is not: `#include` or `[[1, 2]]` in it are not a tag or a link.
  String _indexedText(BlockNode child) =>
      child.type.isVerbatim ||
              child.type == BlockType.table ||
              child.type == BlockType.tableColumn ||
              child.type == BlockType.tableRow
          ? ''
          : child.blockContent.content ?? '';

  Future<void> _save() {
    _autosaveTimer?.cancel();
    // A failed save must not block the ones after it.
    final run = _saveQueue.catchError((_) {}).then((_) => _persistNote()).then((
      _,
    ) {
      final editor = _editorKey.currentState;
      editor?.refreshReferenceCounts();
      editor?.indexPendingMedia();
    });
    _saveQueue = run;
    return run;
  }

  /// Restarts the idle timer; called on every text change.
  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(_autosaveDelay, _autosave);
  }

  /// The text of a block changed.
  void _onContentChanged() {
    _scheduleAutosave();
    _findKey.currentState?.refresh();
  }

  /// Whether the title was changed to one another note has. Only a changed
  /// title can newly collide.
  Future<bool> _titleNewlyTaken() async {
    final title = _title;
    if (title.isEmpty || title == _savedTitle) return false;
    final db = await BlockDatabase.instance.database;
    final conflict = await NoteTitles.findNoteByTitle(
      db,
      title,
      excludeId: widget.node.id,
    );
    return conflict != null;
  }

  /// Saves silently. A title that duplicates another note is not saved here:
  /// the user is asked about it when leaving the note.
  Future<void> _autosave() async {
    if (!mounted) return;
    if (await _titleNewlyTaken()) return;
    try {
      await _save();
    } catch (e) {
      debugPrint('Autosave failed: $e');
    }
  }

  /// The note title as it will be saved: the first block's text, trimmed.
  String get _title {
    final children = widget.node.children ?? [];
    return (children.isNotEmpty ? children.first.blockContent.content : null)
            ?.trim() ??
        '';
  }

  /// Note titles are unique (FR-2.6). If another note already has this title,
  /// asks the user to change it or accept a suggested free title.
  /// Returns false when the user chose to keep editing.
  Future<bool> _ensureUniqueTitle() async {
    final title = _title;
    if (title.isEmpty) return true;

    final db = await BlockDatabase.instance.database;
    final conflict = await NoteTitles.findNoteByTitle(
      db,
      title,
      excludeId: widget.node.id,
    );
    if (conflict == null) return true;

    final suggestion = await NoteTitles.uniqueTitle(
      db,
      title,
      excludeId: widget.node.id,
    );
    if (!mounted) return false;

    final useSuggestion = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(AppLocalizations.of(context).titleAlreadyUsed),
            content: Text(
              AppLocalizations.of(context).titleAlreadyUsedBody(title),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).editTitle),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).renameTo(suggestion)),
              ),
            ],
          ),
    );

    if (useSuggestion == true) {
      _editorKey.currentState?.setFirstBlockText(suggestion);
      return true;
    }
    _editorKey.currentState?.focusFirstBlock();
    return false;
  }

  /// Reads a note and its blocks from the database; null if it is gone.
  Future<BlockNode?> _loadNote(String noteId) async {
    final block = await BlockDatabase.instance.getBlockById(noteId);
    // A daily note not written yet (#219).
    if (block == null) return DailyNoteService.instance.draftNode(noteId);

    final noteContent = await BlockContentDatabase.instance.selectBlockContent(
      noteId,
    );
    final noteNode = BlockNode.fromBlockAndContent(block, noteContent);

    final childBlocks = await BlockDatabase.instance.getBlocksByNoteId(noteId);
    final childContents = await BlockContentDatabase.instance
        .selectListBlockContent(childBlocks);
    final contentMap = {for (final c in childContents) c.blockId: c};
    noteNode.children =
        childBlocks
            .map((b) => BlockNode.fromBlockAndContent(b, contentMap[b.id]!))
            .toList();
    return noteNode;
  }

  /// Saves the current note and opens [noteId] in a new Editor page, scrolled
  /// to [heading] (FR-5.15) or to [blockId] (FR-5.13) when given.
  Future<void> _onNavigateToNote(
    String noteId, {
    String? heading,
    String? blockId,
    bool? beside,
  }) async {
    // Ctrl/Cmd+click, or "Open beside" (FR-4.12).
    if (beside ?? _commandHeld) {
      return openBeside(noteId, heading: heading, blockId: blockId);
    }
    final pane = widget.pane;
    if (pane != null) {
      return pane.openHere(this, noteId, heading: heading, blockId: blockId);
    }
    if (!await _ensureUniqueTitle()) return;
    await _save();

    final noteNode = await _loadNote(noteId);
    if (noteNode == null || !mounted) return;

    if (mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => Editor(
                node: noteNode,
                scrollToHeading: heading,
                scrollToBlockId: blockId,
              ),
        ),
      );
      if (mounted) setState(() => _backlinksVersion++);
    }
  }

  void _onNodesUpdated(List<BlockNode> updatedNodes) {}

  // ---------------------------------------------------------------------------
  // Refactoring (FR-10.1 to FR-10.4, FR-10.6)
  // ---------------------------------------------------------------------------

  /// A refactoring changed this note in the database: show what is there now.
  /// Also reached by an editor lower in the navigation stack, which must not
  /// save its stale blocks over the change.
  Future<void> _onRefactored(NotesRefactored event) async {
    final id = widget.node.id;
    if (event.deleted.contains(id)) {
      _deleted = true;
      _autosaveTimer?.cancel();
      if (!mounted) return;
      _closeGone();
      return;
    }
    if (!event.changed.contains(id)) return;

    _autosaveTimer?.cancel();
    await _saveQueue.catchError((_) {});
    final fresh = await _loadNote(id);
    if (fresh == null || !mounted) return;
    _adopt(fresh);
  }

  /// Takes [fresh], the note as the database has it, in place of what the
  /// editor holds, and builds the editor again from it.
  void _adopt(BlockNode fresh) {
    if (!mounted) return;
    widget.node.children = fresh.children;
    widget.node.blockContent.content = fresh.blockContent.content;
    _baseline = _baselineOf(fresh.children ?? const []);
    _savedNoteContent = fresh.blockContent.content;
    _savedTitle = fresh.blockContent.content?.trim() ?? '';
    setState(() {
      // A new key builds the editor again from the blocks just loaded.
      _editorKey = GlobalKey<RichTextEditorState>();
      _backlinksVersion++;
    });
  }

  // ---------------------------------------------------------------------------
  // Sync (design §5.7)
  // ---------------------------------------------------------------------------

  static Map<String, _Saved> _baselineOf(List<BlockNode> children) => {
    for (final c in children) c.id: _Saved.of(c),
  };

  /// Whether the editor holds changes not saved yet.
  bool get _unsaved {
    final children = widget.node.children ?? const <BlockNode>[];
    if (children.length != _baseline.length) return true;
    final folds = _editorKey.currentState?.foldChanges;
    if (folds != null && (folds.fold.isNotEmpty || folds.unfold.isNotEmpty)) {
      return true;
    }
    if (_editorKey.currentState?.todoViewChanges.isNotEmpty ?? false) {
      return true;
    }
    return children.any((c) => !(_baseline[c.id]?.same(c) ?? false));
  }

  /// Another device changed the database: the open note takes the changes
  /// in, and keeps the ones typed here (sync design §5.7). Serialised with
  /// the saves.
  void _onRemoteChanges(RemoteChanges event) {
    final id = widget.node.id;
    if (!event.changed.contains(id) && !event.deleted.contains(id)) return;
    _autosaveTimer?.cancel();
    _saveQueue = _saveQueue.catchError((_) {}).then((_) => _rebase());
  }

  Future<void> _rebase() async {
    if (_deleted || !mounted) return;
    final fresh = await _loadNote(widget.node.id);
    if (!mounted) return;
    if (fresh == null) {
      // Deleted on another device. Edits made here meanwhile win (§5.2):
      // the next save writes the note again. Without any, it closes.
      if (_unsaved) {
        _baseline = const {};
        _scheduleAutosave();
        return;
      }
      _deleted = true;
      _closeGone();
      return;
    }

    // A block of a newer version came in (sync design §7.7): what was typed
    // here is saved, then the note is read-only.
    if (_newer || NewerNoteView.holdsNewer(fresh)) {
      if (!_newer && _unsaved) await _persistNote();
      if (!mounted) return;
      _adopt(await _loadNote(widget.node.id) ?? fresh);
      return;
    }

    // From here on synchronous: nothing typed meanwhile is lost.
    final local = widget.node.children ?? <BlockNode>[];
    BlockOrders.normalize(local);
    final localById = {for (final n in local) n.id: n};
    final freshIds = {for (final n in fresh.children ?? <BlockNode>[]) n.id};
    final merged = <BlockNode>[];
    final baseline = <String, _Saved>{};
    for (final theirs in fresh.children ?? <BlockNode>[]) {
      final base = _baseline[theirs.id];
      final mine = localById[theirs.id];
      final saved = _Saved.of(theirs);
      if (mine == null) {
        // Deleted here and not changed there: stays deleted (the next save
        // deletes it). Else new there, or changed there after a delete
        // here, which brings it back.
        baseline[theirs.id] = saved;
        if (base != null && base.same(theirs)) continue;
        merged.add(theirs);
        continue;
      }
      baseline[theirs.id] = saved;
      final mineText = mine.blockContent.content ?? '';
      final theirText = theirs.blockContent.content ?? '';
      if (base == null) {
        // The same block made on both sides (fixed ids): keep this side.
        merged.add(mine);
        continue;
      }
      final text =
          mineText == base.text
              ? theirText
              : theirText == base.text
              ? mineText
              : ContentKind.of(mine.type.name) == ContentKind.text &&
                  ContentKind.of(theirs.type.name) == ContentKind.text
              ? TextMerge.threeWay(base.text, mineText, theirText)
              : mineText;
      mine.blockContent.content = text;
      if (mine.type == base.type) mine.type = theirs.type;
      if (mine.order == base.order) mine.order = theirs.order;
      merged.add(mine);
    }
    for (final mine in local) {
      if (freshIds.contains(mine.id)) continue;
      final base = _baseline[mine.id];
      // Deleted there and not changed here: it goes. Changed here, or new
      // here: it stays, and the next save writes it.
      if (base != null && base.same(mine)) continue;
      merged.add(mine);
    }
    merged.sort((a, b) {
      final c = a.order.compareTo(b.order);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    // Each block after its parent (FR-3.28): `order` is among siblings.
    final ordered = NoteTree.documentOrder(
      widget.node.id,
      merged,
      id: (n) => n.id,
      parent: (n) => n.parentId,
    );
    merged
      ..clear()
      ..addAll(ordered);

    _baseline = baseline;
    _savedNoteContent = fresh.blockContent.content;
    _savedTitle = fresh.blockContent.content?.trim() ?? '';
    widget.node.children = merged;
    widget.node.blockContent.content =
        merged.isEmpty ? null : merged.first.blockContent.content;
    _editorKey.currentState?.applyRemote(merged);
    setState(() => _backlinksVersion++);
    if (_unsaved) _scheduleAutosave();
  }

  /// Saves the note, runs [run], and offers to undo it. The editor itself is
  /// refreshed by the event the service sends.
  Future<void> _refactor(
    Future<RefactoringResult> Function() run,
    String Function(AppLocalizations l10n, RefactoringResult result) message,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await _ensureUniqueTitle()) return;
    await _save();
    // A note this changes may be open elsewhere (the pane beside, a page
    // under this one): what was typed there is saved before it reloads.
    await OpenEditors.saveOthers(this);

    final RefactoringResult result;
    try {
      result = await run();
    } on RefactoringException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_problemText(l10n, e.problem))),
      );
      return;
    } catch (e) {
      debugPrint('Refactoring failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.refactorFailed)));
      return;
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message(l10n, result)),
          duration: const Duration(seconds: 10),
          // With an action a bar would stay until dismissed, hours later.
          persist: false,
          action: SnackBarAction(
            label: l10n.refactorUndo,
            onPressed: () async {
              try {
                await result.undo();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.refactorUndone)),
                );
              } catch (e) {
                debugPrint('Undo failed: $e');
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.refactorFailed)),
                );
              }
            },
          ),
        ),
      );
  }

  String _problemText(AppLocalizations l10n, RefactoringProblem problem) =>
      switch (problem) {
        RefactoringProblem.titleBlock => l10n.refactorTitleBlock,
        RefactoringProblem.titleTaken => l10n.refactorTitleTaken,
        RefactoringProblem.emptyTitle => l10n.refactorEmptyTitle,
        _ => l10n.refactorNothing,
      };

  /// The block the caret was in, or null (with a message) when it cannot move:
  /// the first block is the title of the note.
  BlockNode? _blockToRefactor() {
    final editor = _editorKey.currentState;
    final node = editor?.focusedNode;
    if (node == null) return null;
    if (editor!.isTitleBlock(node)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).refactorTitleBlock),
        ),
      );
      return null;
    }
    return node;
  }

  /// A free title to suggest, starting from [text].
  Future<String> _suggestTitle(String text) async {
    final db = await BlockDatabase.instance.database;
    final line = text.trim().split('\n').first.trim();
    final base = line.length > 60 ? line.substring(0, 60).trim() : line;
    return NoteTitles.uniqueTitle(db, base.isEmpty ? _title : base);
  }

  Future<void> _moveBlock([BlockNode? block]) async {
    final node = block ?? _blockToRefactor();
    if (node == null) return;
    final l10n = AppLocalizations.of(context);
    final target = await RefactoringDialogs.pickNote(
      context,
      heading: l10n.pickNoteMoveTitle,
      excludeNoteId: widget.node.id,
    );
    if (target == null || !mounted) return;
    await _refactor(
      () => RefactoringService.instance.moveBlocks([node.id], target.noteId),
      (l10n, r) => l10n.refactorMoved(r.blockCount, target.noteTitle),
    );
  }

  /// Where a dragged block can go (FR-3.4): the notes linked to or from this
  /// one, then the ones changed last.
  Future<List<BlockDropTarget>> _dropTargets() async {
    final db = await BlockDatabase.instance.database;
    final id = widget.node.id;
    final linked = await db.rawQuery(
      '''
      WITH RECURSIVE ${NoteTreeSql.noteBlocks()},
      ${NoteTreeSql.blockNote('SELECT source_block_id FROM links WHERE target_note_id = ?')}
      SELECT n.id AS id, bc.content AS title FROM (
        SELECT l.target_note_id AS id FROM note_blocks b
        JOIN links l ON l.source_block_id = b.id
        UNION
        SELECT note_id FROM block_note
      ) x
      JOIN block n ON n.id = x.id AND n.type = 'note'
      JOIN block_content bc ON bc.block_id = n.id
      WHERE n.id != ?
      ORDER BY bc.content COLLATE NOCASE
      LIMIT 6
      ''',
      [id, id, id],
    );
    final targets = [
      for (final r in linked)
        BlockDropTarget(
          noteId: r['id'] as String,
          title: (r['title'] as String?) ?? '',
          linked: true,
        ),
    ];
    // The note of the pane beside comes first (FR-4.12).
    final beside = widget.pane?.otherNoteId(this);
    if (beside != null) {
      targets.removeWhere((t) => t.noteId == beside);
      final rows = await db.query(
        'block_content',
        columns: ['content'],
        where: 'block_id = ?',
        whereArgs: [beside],
      );
      targets.insert(
        0,
        BlockDropTarget(
          noteId: beside,
          title: rows.isEmpty ? '' : (rows.first['content'] as String?) ?? '',
          beside: true,
        ),
      );
    }
    final seen = {id, for (final t in targets) t.noteId};
    for (final n in await NoteSwitcherSearch.find(db, '')) {
      if (targets.length >= 8) break;
      if (seen.add(n.id)) {
        targets.add(BlockDropTarget(noteId: n.id, title: n.title));
      }
    }
    // A link or an attachment can also leave the note, first in the list.
    final dragged = _drag.dragging;
    if (dragged != null && RefactoringService.canLeaveNote(dragged.type)) {
      targets.insert(0, const BlockDropTarget.outOfNote());
    }
    return targets;
  }

  /// A link or an attachment taken out of this note, to its folder
  /// (derived text design §4), with undo.
  Future<void> _takeOutOfNote(BlockNode block) => _refactor(
    () => RefactoringService.instance.takeOutOfNote(block.id),
    (l10n, r) => l10n.takeOutOfNoteDone,
  );

  /// A block dropped on another note (FR-3.4): moved there, with undo; on
  /// "Another note…", the picker; on "Take out of the note", to the folder.
  void _onBlockDropped(BlockNode block, BlockDropTarget target) {
    // After the list has ended its drag.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (target.out) {
        _takeOutOfNote(block);
        return;
      }
      if (target.isOther) {
        _moveBlock(block);
        return;
      }
      _refactor(
        () =>
            RefactoringService.instance.moveBlocks([block.id], target.noteId!),
        (l10n, r) => l10n.refactorMoved(
          r.blockCount,
          target.title.trim().isEmpty ? l10n.untitled : target.title,
        ),
      );
    });
  }

  Future<void> _promoteBlock([BlockNode? block]) async {
    final node = block ?? _blockToRefactor();
    if (node == null) return;
    final title = await RefactoringDialogs.askTitle(
      context,
      heading: AppLocalizations.of(context).promoteDialogTitle,
      initial: await _suggestTitle(node.blockContent.content ?? ''),
    );
    if (title == null || !mounted) return;
    await _refactor(
      () => RefactoringService.instance.promoteBlocks([node.id], title),
      (l10n, r) => l10n.refactorCreated(r.blockCount, title),
    );
  }

  Future<void> _splitNote([BlockNode? block]) async {
    final node = block ?? _blockToRefactor();
    if (node == null) return;
    final title = await RefactoringDialogs.askTitle(
      context,
      heading: AppLocalizations.of(context).splitDialogTitle,
      initial: await _suggestTitle('$_title (2)'),
    );
    if (title == null || !mounted) return;
    await _refactor(
      () =>
          RefactoringService.instance.splitNote(widget.node.id, node.id, title),
      (l10n, r) => l10n.refactorCreated(r.blockCount, title),
    );
  }

  Future<void> _mergeNote() async {
    final l10n = AppLocalizations.of(context);
    final source = await RefactoringDialogs.pickNote(
      context,
      heading: l10n.pickNoteMergeTitle,
      excludeNoteId: widget.node.id,
    );
    if (source == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.mergeConfirmTitle(source.noteTitle)),
            content: Text(l10n.mergeConfirmBody(source.noteTitle)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.mergeAction),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;
    await _refactor(
      () =>
          RefactoringService.instance.mergeNotes(source.noteId, widget.node.id),
      (l10n, r) => l10n.refactorMerged(source.noteTitle),
    );
  }

  void _onRefactorRequested(BlockNode node, RefactorAction action) {
    switch (action) {
      case RefactorAction.moveBlock:
        _moveBlock(node);
      case RefactorAction.promoteBlock:
        _promoteBlock(node);
      case RefactorAction.splitNote:
        _splitNote(node);
      case RefactorAction.takeOutOfNote:
        _takeOutOfNote(node);
    }
  }

  /// Saves the note, so that the history compares with what is on screen, and
  /// shows its earlier versions (FR-2.14). A restore reloads this editor
  /// through the event of the service.
  Future<void> _openHistory() async {
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    await VersionHistoryPage.open(context, widget.node.id);
  }

  // ---------------------------------------------------------------------------
  // Find and replace (FR-3.23)
  // ---------------------------------------------------------------------------

  /// Opens the find bar, or puts the focus back in it, with the text selected
  /// in the note as what to search.
  void _openFind() {
    final selected = _editorKey.currentState?.selectedText;
    if (_findOpen) {
      _findKey.currentState?.focusQuery(text: selected);
      return;
    }
    setState(() => _findOpen = true);
    if (selected != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _findKey.currentState?.focusQuery(text: selected);
      });
    }
  }

  /// Saves the note and keeps it as a version, so that a replace all can be
  /// undone from the history too (FR-2.14).
  Future<void> _versionBeforeReplace() async {
    _autosaveTimer?.cancel();
    try {
      if (!await _titleNewlyTaken()) await _save();
      if (await BlockDatabase.instance.getBlockById(widget.node.id) == null) {
        return;
      }
      final db = await BlockDatabase.instance.database;
      final kept = await NoteVersions.instance.snapshotIfDue(
        db,
        widget.node.id,
        force: true,
        reason: NoteVersions.reasonBeforeReplace,
      );
      if (kept) _versionedThisSession = true;
    } catch (e) {
      // The replace can still be undone from the bar's message.
      debugPrint('Version before replace failed: $e');
    }
  }

  /// Saves the note and shows its aliases and properties (FR-2.9, FR-6.8).
  /// A note never saved (nothing typed yet) has nowhere to keep them.
  Future<void> _openProperties() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    if (await BlockDatabase.instance.getBlockById(widget.node.id) == null) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.propertiesNeedText)));
      return;
    }
    if (!mounted) return;
    final editor = _editorKey.currentState;
    await NotePropertiesSheet.show(
      context,
      widget.node.id,
      stats: editor == null ? null : TextStats.of(editor.bodyTexts),
    );
    if (!mounted) return;
    // An alias added or removed changes which links resolve and the mentions.
    _editorKey.currentState?.refreshLinkStatus();
    setState(() => _backlinksVersion++);
  }

  /// Saves the note, so that the file holds what is on screen, and exports it
  /// as Markdown (FR-11.2). A note never saved has nothing to export yet.
  /// The local graph of this note (FR-8.1), saved first so that the links
  /// just typed are in it. Opening a note there opens it over this one.
  Future<void> _openGraph() async {
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    await LocalGraphPage.open(
      context,
      noteId: widget.node.id,
      onOpenNote: (id) async {
        if (id == widget.node.id || !mounted) return;
        await _onNavigateToNote(id);
      },
    );
  }

  Future<void> _export() async {
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    if (await BlockDatabase.instance.getBlockById(widget.node.id) == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).propertiesNeedText),
        ),
      );
      return;
    }
    if (!mounted) return;
    await ExportActions.exportBlock(context, widget.node.id);
  }

  Widget _refactorMenu() {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<VoidCallback>(
      key: const ValueKey('refactor-menu'),
      tooltip: l10n.refactorMenu,
      icon: const Icon(Icons.account_tree_outlined),
      onSelected: (action) => action(),
      itemBuilder: (context) => _refactorItems(),
    );
  }

  /// The refactorings (FR-10.x), in their own menu or in "More".
  List<PopupMenuEntry<VoidCallback>> _refactorItems() {
    final l10n = AppLocalizations.of(context);
    return [
      PopupMenuItem(value: _moveBlock, child: Text(l10n.moveBlockAction)),
      PopupMenuItem(value: _promoteBlock, child: Text(l10n.promoteBlockAction)),
      PopupMenuItem(value: _splitNote, child: Text(l10n.splitNoteAction)),
      PopupMenuItem(value: _mergeNote, child: Text(l10n.mergeNoteAction)),
    ];
  }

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

  /// Whether the note holds a block made by a newer version of the app: it
  /// is then shown read-only (FR-12.9, sync design §7.7).
  bool get _newer => NewerNoteView.holdsNewer(widget.node);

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
    WidgetsBinding.instance.addPostFrameCallback(_measurePanels);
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
        outline: _outline,
        onEdited: _onEdited,
        autofocus: widget.node.blockContent.content == null,
        focusBody: widget.focusBody,
        // On a phone, a note opens to go on writing (FR-3.31): not when it
        // was opened for a block or a heading, not in a pane. Desktop keeps
        // the caret out of the note: a right click there moves no caret into
        // a field that has the focus, so the spelling menu would miss words.
        focusEnd:
            _isPhone &&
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
        // Dictation into this note, at the caret (FR-9.7); hidden in focus
        // mode, like the bar. It stands above the backlinks and related
        // notes, whose chevrons and buttons it would hide, with the keyboard
        // up or down (#152, #184, #224).
        floatingActionButtonLocation: _LiftedFabLocation(_panelsHeight),
        floatingActionButton:
            _focusMode
                ? null
                : FloatingActionButton.small(
                  key: const ValueKey('editor-voice'),
                  heroTag: null,
                  tooltip: AppLocalizations.of(context).dictate,
                  onPressed: () => _editorKey.currentState?.recordVoiceHere(),
                  child: const Icon(Icons.mic_none),
                ),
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
                  _FocusBar(stats: _stats, onExit: () => _setFocusMode(false))
                else
                  // Measured again when a panel opens or closes.
                  NotificationListener<SizeChangedLayoutNotification>(
                    onNotification: (_) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        _measurePanels,
                      );
                      return true;
                    },
                    child: SizeChangedLayoutNotifier(
                      child: Column(
                        key: _panelsKey,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BacklinksPanel(
                            key: ValueKey(
                              'backlinks-${widget.node.id}-$_backlinksVersion',
                            ),
                            noteId: widget.node.id,
                            noteTitle: _savedTitle,
                            onOpenNote: _onNavigateToNote,
                            onOpenBeside:
                                (id, {blockId}) => _onNavigateToNote(
                                  id,
                                  blockId: blockId,
                                  beside: true,
                                ),
                          ),
                          RelatedNotesPanel(
                            key: ValueKey(
                              'related-${widget.node.id}-$_backlinksVersion',
                            ),
                            noteId: widget.node.id,
                            onOpenNote: _onNavigateToNote,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return _pageAround(page);
  }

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

  static bool get _isPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Below this width the bar of a page cannot hold every action (ten
  /// buttons of 48 px and the back button): the less used ones go in a
  /// "More" menu.
  static const compactBarWidth = 600.0;

  /// The bar of a page: every action as a button on a large window; on a
  /// phone, the less used ones and the refactorings in a "More" menu.
  List<Widget> _pageActions(bool wide) {
    final l10n = AppLocalizations.of(context);
    final compact = MediaQuery.sizeOf(context).width < compactBarWidth;
    return [
      _undoRedo(),
      if (!wide) _outlineButton(),
      _findButton(),
      if (compact)
        PopupMenuButton<VoidCallback>(
          key: const ValueKey('editor-more'),
          tooltip: l10n.moreActions,
          icon: const Icon(Icons.more_vert),
          onSelected: (action) => action(),
          itemBuilder:
              (_) => [
                PopupMenuItem(
                  key: const ValueKey('more-focus-mode'),
                  value: _toggleFocusMode,
                  child: Text(l10n.focusModeTooltip),
                ),
                PopupMenuItem(
                  key: const ValueKey('more-properties'),
                  value: _openProperties,
                  child: Text(l10n.propertiesTooltip),
                ),
                PopupMenuItem(
                  key: const ValueKey('more-history'),
                  value: _openHistory,
                  child: Text(l10n.historyTooltip),
                ),
                PopupMenuItem(
                  key: const ValueKey('more-graph'),
                  value: _openGraph,
                  child: Text(l10n.localGraphTooltip),
                ),
                PopupMenuItem(
                  key: const ValueKey('more-export'),
                  value: _export,
                  child: Text(l10n.exportTooltip),
                ),
                if (_showCalendar)
                  PopupMenuItem(
                    key: const ValueKey('more-calendar'),
                    value: _openCalendar,
                    child: Text(l10n.calendarOpenDay),
                  ),
                const PopupMenuDivider(),
                ..._refactorItems(),
              ],
        )
      else ...[
        IconButton(
          key: const ValueKey('focus-mode'),
          icon: const Icon(Icons.center_focus_strong_outlined),
          tooltip: l10n.focusModeTooltip,
          onPressed: _toggleFocusMode,
        ),
        IconButton(
          key: const ValueKey('open-properties'),
          icon: const Icon(Icons.tune),
          tooltip: l10n.propertiesTooltip,
          onPressed: _openProperties,
        ),
        IconButton(
          key: const ValueKey('open-history'),
          icon: const Icon(Icons.history),
          tooltip: l10n.historyTooltip,
          onPressed: _openHistory,
        ),
        IconButton(
          key: const ValueKey('open-graph'),
          icon: const Icon(Icons.hub_outlined),
          tooltip: l10n.localGraphTooltip,
          onPressed: _openGraph,
        ),
        IconButton(
          key: const ValueKey('export-note'),
          icon: const Icon(Icons.file_download_outlined),
          tooltip: l10n.exportTooltip,
          onPressed: _export,
        ),
        if (_showCalendar)
          IconButton(
            key: const ValueKey('open-calendar-day'),
            icon: const Icon(Icons.calendar_month_outlined),
            tooltip: l10n.calendarOpenDay,
            onPressed: _openCalendar,
          ),
        _refactorMenu(),
      ],
    ];
  }

  Widget _undoRedo() {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _history,
      builder:
          (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const ValueKey('undo'),
                icon: const Icon(Icons.undo),
                tooltip: l10n.undoTooltip,
                onPressed:
                    _history.canUndo
                        ? () => _editorKey.currentState?.undo()
                        : null,
              ),
              IconButton(
                key: const ValueKey('redo'),
                icon: const Icon(Icons.redo),
                tooltip: l10n.redoTooltip,
                onPressed:
                    _history.canRedo
                        ? () => _editorKey.currentState?.redo()
                        : null,
              ),
            ],
          ),
    );
  }

  /// The outline as a sheet, when the window has no room for its panel.
  Widget _outlineButton() {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _outline,
      builder:
          (context, _) =>
              _outline.shown
                  ? IconButton(
                    key: const ValueKey('open-outline'),
                    icon: const Icon(Icons.toc),
                    tooltip: l10n.outlineTooltip,
                    onPressed:
                        () => NoteOutlinePanel.showSheet(
                          context,
                          outline: _outline,
                          onSelect: _goToHeading,
                        ),
                  )
                  : const SizedBox.shrink(),
    );
  }

  Widget _findButton() => IconButton(
    key: const ValueKey('open-find'),
    icon: const Icon(Icons.search),
    tooltip: AppLocalizations.of(context).findTooltip,
    onPressed: _openFind,
  );

  /// The bar of a pane (FR-4.12): half a window, so the less used actions
  /// go in a menu; a close button when two notes are shown.
  List<Widget> _paneActions(PaneHost pane, bool wide) {
    final l10n = AppLocalizations.of(context);
    return [
      _undoRedo(),
      if (!wide) _outlineButton(),
      _findButton(),
      PopupMenuButton<VoidCallback>(
        key: const ValueKey('pane-more'),
        tooltip: l10n.moreActions,
        icon: const Icon(Icons.more_vert),
        onSelected: (action) => action(),
        itemBuilder:
            (_) => [
              PopupMenuItem(
                value: _openProperties,
                child: Text(l10n.propertiesTooltip),
              ),
              PopupMenuItem(
                value: _openHistory,
                child: Text(l10n.historyTooltip),
              ),
              PopupMenuItem(
                value: _openGraph,
                child: Text(l10n.localGraphTooltip),
              ),
              PopupMenuItem(value: _export, child: Text(l10n.exportTooltip)),
            ],
      ),
      // The note of the Today tab (FR-14.5) is a daily note.
      if (_showCalendar)
        IconButton(
          key: const ValueKey('open-calendar-day'),
          icon: const Icon(Icons.calendar_month_outlined),
          tooltip: l10n.calendarOpenDay,
          onPressed: _openCalendar,
        ),
      _refactorMenu(),
      if (pane.split)
        IconButton(
          key: const ValueKey('close-pane'),
          icon: const Icon(Icons.close),
          tooltip: l10n.closePane,
          onPressed: () => pane.close(this),
        ),
      const SizedBox(width: 4),
    ];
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

/// Where the microphone button goes: where a button usually floats, [lift]
/// higher, above the panels under the note (#184, #224).
class _LiftedFabLocation extends FloatingActionButtonLocation {
  const _LiftedFabLocation(this.lift);

  final double lift;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry geometry) =>
      FloatingActionButtonLocation.endFloat
          .getOffset(geometry)
          .translate(0, -lift);

  @override
  bool operator ==(Object other) =>
      other is _LiftedFabLocation && other.lift == lift;

  @override
  int get hashCode => lift.hashCode;
}
