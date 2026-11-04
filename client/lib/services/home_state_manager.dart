import 'dart:async';

import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/utils/search_tokens.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

class _FolderEntry {
  final String id;
  final String name;
  const _FolderEntry(this.id, this.name);
}

class HomeStateManager with ChangeNotifier {
  List<BlockNode> _nodes = [];
  final List<_FolderEntry> _folderStack = [];
  String _searchQuery = '';
  List<SearchResult> _searchResults = [];
  bool _isSearching = false;
  bool _isGridView = true;
  bool _isDragging = false;
  Timer? _searchDebounce;
  final List<String> _activeTags = [];
  List<String> _tagSuggestions = [];

  // GETTERS
  List<BlockNode> get nodes => _nodes;
  List<String> get currentPath => _folderStack.map((e) => e.name).toList();
  List<String> get currentPathIds => _folderStack.map((e) => e.id).toList();
  String? get currentFolderId =>
      _folderStack.isNotEmpty ? _folderStack.last.id : null;
  String get searchQuery => _searchQuery;
  List<SearchResult> get searchResults => _searchResults;
  bool get isSearching => _isSearching;
  bool get isGridView => _isGridView;
  bool get isDragging => _isDragging;
  List<String> get activeTags => List.unmodifiable(_activeTags);
  List<String> get tagSuggestions => _tagSuggestions;

  /// Words to search for, once the `#tag` words are left out.
  String get searchText => SearchTokens.text(_searchQuery);

  /// Anything typed or filtered in the search bar (text and/or tags).
  bool get hasSearchInput => _searchQuery.isNotEmpty || _activeTags.isNotEmpty;

  /// Full-text results are shown (otherwise the home list, tag-filtered or not).
  bool get isTextSearch => searchText.isNotEmpty;

  void setDragging(bool value) {
    if (_isDragging == value) return;
    _isDragging = value;
    notifyListeners();
  }

  HomeStateManager() {
    loadBlocks();
  }

  Future<void> loadBlocks() async {
    _folderStack.clear();
    final blocks = await BlockDatabase.instance.listHomeBlocks();
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    _nodes = BlockNode.buildRootNodes(blocks, blockContents);
    notifyListeners();
  }

  Future<void> loadFolderContents(String folderId, String folderName) async {
    _folderStack.add(_FolderEntry(folderId, folderName));
    await _refreshFolder(folderId);
  }

  Future<void> loadFolderWithChain(List<BlockNode> chain) async {
    _folderStack.clear();
    for (final node in chain) {
      _folderStack.add(
        _FolderEntry(node.id, node.blockContent.content ?? 'Untitled'),
      );
    }
    await _refreshFolder(chain.last.id);
  }

  Future<void> _refreshFolder(String folderId) async {
    final blocks = await BlockDatabase.instance.listFolderHomeBlocks(folderId);
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    _nodes = BlockNode.buildRootNodes(
      blocks,
      blockContents,
      rootParentId: folderId,
    );
    notifyListeners();
  }

  /// Adds [tag] to the search filters (FR-6.5). With several tags a note must
  /// carry all of them. Without text the home list shows the matching notes
  /// from every folder; with text, the search is limited to them.
  Future<void> addTagFilter(String tag) async {
    if (_activeTags.contains(tag)) return;
    _activeTags.add(tag);
    await _filtersChanged();
  }

  Future<void> removeTagFilter(String tag) async {
    if (!_activeTags.remove(tag)) return;
    await _filtersChanged();
  }

  Future<void> _filtersChanged() async {
    _tagSuggestions = [];
    if (isTextSearch) {
      _runSearch(immediately: true);
    } else {
      _searchResults = [];
      _isSearching = false;
      notifyListeners();
      await refreshCurrentView();
    }
  }

  /// A suggestion was picked: the `#word` being typed becomes a tag filter.
  Future<void> selectTagSuggestion(String tag) async {
    _searchQuery = SearchTokens.dropLastWord(_searchQuery);
    await addTagFilter(tag);
  }

  /// Enter in the search bar accepts the first tag suggestion, if any.
  Future<void> submitSearch() async {
    if (_tagSuggestions.isNotEmpty) {
      await selectTagSuggestion(_tagSuggestions.first);
    }
  }

  Future<void> _loadTagFiltered() async {
    final ids = await TagDatabase.instance.getNoteIdsForTags(_activeTags);
    final blocks = [
      for (final block in await BlockDatabase.instance.listHomeBlocks())
        if (ids.contains(block.id)) block,
    ];
    final contents = await BlockContentDatabase.instance.selectListBlockContent(
      blocks,
    );
    final byBlock = {for (final c in contents) c.blockId: c};
    _nodes = [
      for (final block in blocks)
        BlockNode.fromBlockAndContent(block, byBlock[block.id]!),
    ];
    notifyListeners();
  }

  Future<void> refreshCurrentView() async {
    if (_activeTags.isNotEmpty) return _loadTagFiltered();
    debugPrint(
      'Refreshing current view - folder stack empty: ${_folderStack.isEmpty}',
    );

    if (_folderStack.isEmpty) {
      final blocks = await BlockDatabase.instance.listHomeBlocks();
      debugPrint('Loaded ${blocks.length} blocks from home');
      final blockContents = await BlockContentDatabase.instance
          .selectListBlockContent(blocks);
      _nodes = BlockNode.buildRootNodes(blocks, blockContents);
      debugPrint('Built ${_nodes.length} root nodes');
      notifyListeners();
    } else {
      await _refreshFolder(_folderStack.last.id);
    }
  }

  Future<void> deleteNode(BlockNode node) async {
    final db = await BlockDatabase.instance.database;
    final references = await AttachmentStore.referencesInSubtree(db, node.id);
    await BlockDatabase.instance.deleteBlockWithChildren(node.id);
    for (final reference in references) {
      await AttachmentStore.instance.deleteIfUnreferenced(db, reference);
    }
    await refreshCurrentView();
  }

  Future<void> onDroppedOntoFolder(BlockNode dropped, BlockNode target) async {
    if (dropped.id == target.id) return;
    await BlockDatabase.instance.updateBlockParent(dropped.id, target.id);
    await refreshCurrentView();
  }

  Future<void> onDroppedToRoot(BlockNode dropped) async {
    await BlockDatabase.instance.updateBlockParent(dropped.id, null);
    await refreshCurrentView();
  }

  Future<void> moveNodeToParent(BlockNode node, String? parentId) async {
    await BlockDatabase.instance.updateBlockParent(node.id, parentId);
    await refreshCurrentView();
  }

  void onSearchChanged(String query) {
    _searchQuery = query;
    _searchDebounce?.cancel();
    _updateTagSuggestions(query);

    if (!isTextSearch) {
      _searchResults = [];
      _isSearching = false;
      notifyListeners();
      return;
    }
    _runSearch();
  }

  void _runSearch({bool immediately = false}) {
    _searchDebounce?.cancel();
    _isSearching = true;
    notifyListeners();

    Future<void> search() async {
      final text = searchText;
      final tags = List<String>.of(_activeTags);
      final noteIds =
          tags.isEmpty
              ? null
              : await TagDatabase.instance.getNoteIdsForTags(tags);
      final results = await BlockContentDatabase.instance.searchBlocks(
        text,
        noteIds: noteIds,
      );
      // The input moved on while the query ran: a newer search owns the state.
      if (text != searchText || tags.length != _activeTags.length) return;
      _searchResults =
          results
              .map(
                (r) => SearchResult(
                  blockId: r.blockId,
                  blockType: r.blockType,
                  content: r.content,
                  noteId: r.noteId,
                  noteTitle: r.noteTitle,
                ),
              )
              .toList();
      _isSearching = false;
      notifyListeners();
    }

    if (immediately) {
      search();
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 300), search);
    }
  }

  /// Autocompletes the `#word` being typed, and turns a finished `#tag ` that
  /// exists into a filter.
  Future<void> _updateTagSuggestions(String query) async {
    final typing = SearchTokens.typingTag(query);
    final finished = SearchTokens.finishedTag(query);
    if (typing == null && finished == null) {
      if (_tagSuggestions.isNotEmpty) {
        _tagSuggestions = [];
        notifyListeners();
      }
      return;
    }

    final all = await TagDatabase.instance.getAllTags();
    if (query != _searchQuery) return; // stale

    if (finished != null && all.any((u) => u.tag == finished)) {
      _searchQuery = SearchTokens.dropLastWord(query);
      await addTagFilter(finished);
      return;
    }

    _tagSuggestions =
        [
          if (typing != null)
            for (final usage in all)
              if (usage.tag.startsWith(typing) &&
                  !_activeTags.contains(usage.tag))
                usage.tag,
        ].take(8).toList();
    notifyListeners();
  }

  /// Empties the search bar: text and tag filters.
  void clearSearch() {
    _searchDebounce?.cancel();
    final hadTags = _activeTags.isNotEmpty;
    _activeTags.clear();
    _searchQuery = "";
    _tagSuggestions = [];
    _isSearching = false;
    _searchResults = [];
    notifyListeners();
    if (hadTags) refreshCurrentView();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  void toggleViewMode() {
    _isGridView = !_isGridView;
    notifyListeners();
  }

  void navigateBack() {
    if (_folderStack.isNotEmpty) {
      _folderStack.removeLast();
      refreshCurrentView();
    }
  }

  BlockNode? findNodeById(String id, List<BlockNode> nodes) {
    for (final n in nodes) {
      if (n.id == id) return n;
      final found = findNodeById(id, n.children ?? []);
      if (found != null) return found;
    }
    return null;
  }
}
