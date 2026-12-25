part of '../editor.dart';

/// Blocks moved to another note or made one, the note split or merged (FR-10.x).
mixin _Refactoring on _NoteBase, _Saving {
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
}
