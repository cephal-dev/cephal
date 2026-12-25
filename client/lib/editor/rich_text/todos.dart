part of '../rich_text_editor.dart';

/// Lists of to-dos (FR-3.32).
///
/// The to-dos that follow each other under the same parent are the children of
/// a `todoList` block, which the editor makes and removes as the to-dos come and
/// go ([_groupTodoLists]). It has no text: it is drawn as a thin bar with the
/// list's filter, and its items are drawn as if it were not there
/// ([EditorBlock.drawDepth]).
mixin _Todos on _EditorBase, _Nesting, _Tables, _Media, _Completion {
  /// How each list shows its ticked to-dos now, and as the database has it.
  final Map<String, TodoView> _todoViews = {};
  Map<String, TodoView> _todoViewsSaved = {};

  /// Hidden ticked to-dos drawn all the same: a search or a link led to them.
  final Set<String> _doneShown = {};

  /// The list under the mouse, and the one holding the caret: their bar
  /// shows its button.
  final ValueNotifier<String?> _hoveredList = ValueNotifier(null);
  final ValueNotifier<String?> _caretList = ValueNotifier(null);

  /// How the list [listId] shows its ticked to-dos.
  TodoView todoViewOf(String listId) => _todoViews[listId] ?? const TodoView();

  /// The ids of the lists made in one pass of [_groupTodoLists].
  final _listIdsTaken = <String>{};

  /// The id of a list made around a run of to-dos that starts with [first]:
  /// the same on every device (`IdFactory.named`), so that two devices that
  /// group the same note on their own make the same list and sync converges
  /// (FR-3.32). The note is part of the name, so that a to-do moved to
  /// another note does not take the id of a list left behind; a random id
  /// when it is already used in the note.
  String _listIdFor(EditorBlock first) {
    final id = IdFactory.named('todo-list:${widget.node.id}:${first.node.id}');
    final taken =
        _listIdsTaken.contains(id) || editorBlocks.any((b) => b.node.id == id);
    final chosen = taken ? IdFactory.generate() : id;
    _listIdsTaken.add(chosen);
    return chosen;
  }

  /// Puts every run of to-dos in a list block, as [arrangeTodoLists] says.
  /// True when that changed the blocks; the caller then runs
  /// [_structureChanged].
  bool _groupTodoLists() {
    if (editorBlocks.isEmpty) return false;
    _computeDepths();
    final title = editorBlocks.first;
    final before = [...editorBlocks];
    final parents = {for (final b in before) b: _parentOf(b)};
    // The block the editor's index points at keeps it.
    final focused =
        focusedBlockIndex >= 0 && focusedBlockIndex < editorBlocks.length
            ? editorBlocks[focusedBlockIndex]
            : null;
    final after = arrangeTodoLists<EditorBlock>(
      editorBlocks,
      root: widget.node.id,
      id: (b) => b.node.id,
      parent: _parentOf,
      type: (b) => b.node.type,
      isTodo: (b) => b.isTodo && !identical(b, title),
      setParent: (b, parent) => b.node.parentId = parent,
      newList: (parent, first, from) {
        final id = _listIdFor(first);
        final now = DateTime.now();
        final list = _makeEditorBlock(
          BlockNode(
            id: id,
            parentId: parent,
            type: BlockType.todoList,
            order: 0,
            blockContent: BlockContentFactory.create(blockId: id, content: ''),
            children: [],
            createdAt: now,
            updatedAt: now,
          ),
        );
        // What is left of a list shows as it did.
        final view = from == null ? null : _todoViews[from.node.id];
        if (view != null) _todoViews[id] = view;
        return list;
      },
    );
    _listIdsTaken.clear();
    final changed =
        !listEquals(after, before) ||
        before.any((b) => _parentOf(b) != parents[b]);
    if (!changed) return false;
    editorBlocks
      ..clear()
      ..addAll(after);
    final at = focused == null ? -1 : editorBlocks.indexOf(focused);
    if (at >= 0) focusedBlockIndex = at;
    return true;
  }

  Future<void> _loadTodoViews() async {
    if (!mounted || !editorBlocks.any(_isTodoList)) return;
    try {
      final db = await BlockDatabase.instance.database;
      final rows = await db.rawQuery(
        '''
        WITH RECURSIVE ${NoteTreeSql.noteBlocks()}
        SELECT p.block_id AS id, p.value AS value FROM note_blocks nb
        CROSS JOIN block_property p ON p.block_id = nb.id
        WHERE p.key = ?
        ''',
        [widget.node.id, BlockPropertyDatabase.keyTodoView],
      );
      if (!mounted || rows.isEmpty) return;
      setState(() {
        for (final r in rows) {
          final id = r['id'] as String;
          final view = TodoView.decode(r['value'] as String?);
          _todoViewsSaved[id] = view;
          // A view chosen while this was read wins.
          _todoViews.putIfAbsent(id, () => view);
        }
      });
    } catch (e) {
      debugPrint('To-do views not read: $e');
    }
  }

  /// The views to write with the next save, by list: only lists still in
  /// the note whose view is not the one the database has.
  Map<String, TodoView> get todoViewChanges => {
    for (final b in editorBlocks)
      if (_isTodoList(b) &&
          todoViewOf(b.node.id) !=
              (_todoViewsSaved[b.node.id] ?? const TodoView()))
        b.node.id: todoViewOf(b.node.id),
  };

  /// The save wrote [views].
  void todoViewsSaved(Map<String, TodoView> views) =>
      _todoViewsSaved = {..._todoViewsSaved, ...views};

  /// Hides or shows the ticked to-dos of [list], or moves them down (which
  /// is a step that can be undone; turning it off moves nothing back).
  void setTodoView(EditorBlock list, TodoView view) {
    final id = list.node.id;
    final old = todoViewOf(id);
    if (view == old) return;
    setState(() {
      if (view.hideDone != old.hideDone) {
        _doneShown.removeAll([for (final b in _itemsOf(list)) b.node.id]);
      }
      _todoViews[id] = view;
    });
    if (view.doneLast && !old.doneLast) _sortList(list);
    _leaveHiddenBlock();
    // Saved with the note, after the usual pause.
    widget.onContentChanged?.call();
  }

  /// The blocks under [list], in order.
  List<EditorBlock> _itemsOf(EditorBlock list) {
    final index = editorBlocks.indexOf(list);
    if (index < 0) return const [];
    return editorBlocks.sublist(index + 1, _subtreeEnd(index));
  }

  /// The list [block] is an item of, or null.
  EditorBlock? _listOf(EditorBlock block) {
    final index = editorBlocks.indexOf(block);
    if (index < 0) return null;
    final parent = _parentIndex(index);
    if (parent < 0 || !_isTodoList(editorBlocks[parent])) return null;
    return editorBlocks[parent];
  }

  void _onToggledDone(EditorBlock block) {
    _doneShown.remove(block.node.id);
    final list = _listOf(block);
    if (list == null) return;
    final view = todoViewOf(list.node.id);
    if (view.doneLast) _sortList(list);
    if (view.hideDone) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _leaveHiddenBlock();
      });
    }
  }

  /// Puts the ticked items of [list] after the others.
  void _sortList(EditorBlock list) {
    _computeDepths();
    final index = editorBlocks.indexOf(list);
    if (index < 0) return;
    final end = _subtreeEnd(index);
    final items = editorBlocks.sublist(index + 1, end);
    final order = withDoneLast(
      items,
      depth: (b) => b.depth,
      type: (b) => b.node.type,
    );
    if (listEquals(order, items)) return;
    final focused = editorBlocks.where((b) => b.focusNode.hasFocus).firstOrNull;
    _restructure(focused ?? list, () {
      editorBlocks.replaceRange(index + 1, end, order);
    });
  }

  /// Adds to [hidden] every ticked item of a list that hides them, with
  /// what is under it, unless an unticked to-do is among that; and tells
  /// each list's bar what it shows.
  void _hideDone(Set<String> hidden) {
    for (var i = 1; i < editorBlocks.length; i++) {
      final list = editorBlocks[i];
      if (!_isTodoList(list)) continue;
      final view = todoViewOf(list.node.id);
      final end = _subtreeEnd(i);
      var done = 0;
      var hiddenHere = 0;
      var j = i + 1;
      while (j < end) {
        final item = editorBlocks[j];
        final itemEnd = _subtreeEnd(j);
        if (item.node.type == BlockType.todoDone) {
          done++;
          final under = editorBlocks.sublist(j, itemEnd);
          if (view.hideDone &&
              !_doneShown.contains(item.node.id) &&
              !under.any((c) => c.node.type == BlockType.todoItem)) {
            hidden.addAll([for (final c in under) c.node.id]);
            hiddenHere++;
          }
        }
        j = itemEnd;
      }
      list.listInfo = TodoListInfo(
        view: view,
        done: done,
        hidden: hiddenHere,
        onChanged: (v) => setTodoView(list, v),
        hovered: _hoveredList,
        caret: _caretList,
      );
    }
  }

  bool _revealDone(int index) {
    final reveal = <String>{
      for (var i = 1; i <= index; i++)
        if (editorBlocks[i].node.type == BlockType.todoDone &&
            _subtreeEnd(i) > index &&
            _hidden.contains(editorBlocks[i].node.id))
          editorBlocks[i].node.id,
    };
    if (reveal.isEmpty) return false;
    setState(() => _doneShown.addAll(reveal));
    return true;
  }

  /// The caret does not stay in a block that has just been hidden.
  void _leaveHiddenBlock() {
    final index = editorBlocks.indexWhere(
      (b) =>
          b.focusNode.hasFocus &&
          _hidden.contains(b.node.id) &&
          // A cell of a table shown is where the caret may be (FR-3.24).
          !(b.isTablePart &&
              !_hidden.contains(tableOf(b)?.node.id ?? b.node.id)),
    );
    if (index < 0) return;
    editorBlocks[index].focusNode.unfocus();
    _closeOverlays();
  }

  /// Gives every numbered item its position in the run of numbered items
  /// among its siblings: 1, 2, 3, then 1 again after anything else; nested
  /// items count apart from their parents (FR-3.28).
  void _numberListItems() {
    final last = <String, (bool, int)>{};
    for (final b in editorBlocks) {
      final parent = _parentOf(b);
      final previous = last[parent];
      if (b.node.type == BlockType.numberedItem) {
        b.listNumber = previous != null && previous.$1 ? previous.$2 + 1 : 1;
        last[parent] = (true, b.listNumber);
      } else {
        last[parent] = (false, 0);
      }
    }
  }
}
