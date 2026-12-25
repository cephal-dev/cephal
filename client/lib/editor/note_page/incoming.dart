part of '../editor.dart';

/// What changes the note from elsewhere while it is open: another device (sync
/// design §5.7), a refactoring, a rename.
mixin _Incoming on _NoteBase, _Saving {
  StreamSubscription<NoteRenamed>? _renameSubscription;
  StreamSubscription<NotesRefactored>? _refactorSubscription;
  StreamSubscription<RemoteChanges>? _syncSubscription;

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
    _baseline = _Saving._baselineOf(fresh.children ?? const []);
    _savedNoteContent = fresh.blockContent.content;
    _savedTitle = fresh.blockContent.content?.trim() ?? '';
    setState(() {
      // A new key builds the editor again from the blocks just loaded.
      _editorKey = GlobalKey<RichTextEditorState>();
      _backlinksVersion++;
    });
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
}
