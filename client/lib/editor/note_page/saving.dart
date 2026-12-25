part of '../editor.dart';

/// Saving the note: by itself while typing (FR-3.18), and before leaving it; only
/// what changed is written (sync design §5.7).
mixin _Saving on _NoteBase {
  /// Idle delay after the last keystroke before the note is saved (FR-3.18).
  static const _autosaveDelay = Duration(seconds: 2);

  Timer? _autosaveTimer;

  /// Serialises saves so autosave and navigation never write concurrently.
  Future<void> _saveQueue = Future.value();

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
    var imageWidths = const <String, int?>{};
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

      // 3d. The size of the images (FR-3.33).
      imageWidths = _editorKey.currentState?.imageWidthChanges ?? const {};
      for (final MapEntry(key: id, value: percent) in imageWidths.entries) {
        const key = BlockPropertyDatabase.keyImageWidth;
        percent == null
            ? await BlockPropertyDatabase.deleteValue(txn, id, key)
            : await BlockPropertyDatabase.setValue(txn, id, key, '$percent');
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
    _editorKey.currentState?.imageWidthsSaved(imageWidths);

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
              child.type.isSecret ||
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
    if (_editorKey.currentState?.imageWidthChanges.isNotEmpty ?? false) {
      return true;
    }
    return children.any((c) => !(_baseline[c.id]?.same(c) ?? false));
  }
}
