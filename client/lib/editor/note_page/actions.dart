part of '../editor.dart';

/// The buttons of the bar, and what they open.
mixin _Actions on _NoteBase, _Saving, _Refactoring, _Reading, _Opening {
  /// The find and replace bar is open (FR-3.23).
  bool _findOpen = false;
  final _findKey = GlobalKey<FindReplaceBarState>();

  /// Undo and redo of the note (FR-3.6), shown by the buttons of the bar.
  final NoteHistory _history = NoteHistory();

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

  /// Saves the note, so that the history compares with what is on screen, and
  /// shows its earlier versions (FR-2.14). A restore reloads this editor
  /// through the event of the service.
  Future<void> _openHistory() async {
    if (!await _ensureUniqueTitle()) return;
    await _save();
    if (!mounted) return;
    await VersionHistoryPage.open(context, widget.node.id);
  }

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
