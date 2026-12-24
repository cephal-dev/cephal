import 'dart:async';

import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/models/property_filter.dart';
import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/hybrid_search.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/property_search.dart';
import 'package:Cephal/services/pin_service.dart';
import 'package:Cephal/services/trash_service.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/utils/search_syntax.dart';
import 'package:Cephal/utils/search_tokens.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// With semantic search on: the keyword and the semantic results merged,
  /// one per note (FR-7.9). Null when it is off: [searchResults] alone.
  List<HybridResult>? _hybridResults;

  /// The semantic part of the search is still running.
  bool _semanticSearching = false;

  bool _isSearching = false;

  /// Null until it is chosen, or read from the last launch.
  bool? _grid;
  bool _isDragging = false;
  Timer? _searchDebounce;
  final List<String> _activeTags = [];
  final List<String> _excludedTags = [];
  List<String> _tagSuggestions = [];

  /// The chip made last from what was typed, and how to take it away: an
  /// `OR` typed after it brings it back into the text (FR-8.6).
  ({String text, VoidCallback remove})? _lastChip;

  /// The property keys in use, lower case, while the text uses the query
  /// syntax (a `key:value` of another key is plain text); null until read.
  Set<String>? _keys;
  final List<PropertyFilter> _activeProperties = [];
  List<PropertyFilter> _propertySuggestions = [];
  List<PinnedItem> _pinned = [];
  HomeSort _sort = HomeSort.manual;

  static const _sortKey = 'home.sort';
  static const _gridKey = 'home.grid';

  // GETTERS
  List<BlockNode> get nodes => _nodes;
  List<String> get currentPath => _folderStack.map((e) => e.name).toList();
  List<String> get currentPathIds => _folderStack.map((e) => e.id).toList();
  String? get currentFolderId =>
      _folderStack.isNotEmpty ? _folderStack.last.id : null;
  String get searchQuery => _searchQuery;
  List<SearchResult> get searchResults => _searchResults;
  List<HybridResult>? get hybridResults => _hybridResults;
  bool get isSemanticSearching => _semanticSearching;
  bool get isSearching => _isSearching;

  /// The home list is shown as a grid, else as a list (FR-4.7); kept between
  /// launches.
  bool get isGridView => _grid ?? true;
  bool get isDragging => _isDragging;
  List<String> get activeTags => List.unmodifiable(_activeTags);

  /// The tags typed `-#tag`: notes carrying them are left out (FR-8.6).
  List<String> get excludedTags => List.unmodifiable(_excludedTags);
  List<String> get tagSuggestions => _tagSuggestions;

  /// The `key:value` filters of the search bar (FR-2.9).
  List<PropertyFilter> get activeProperties =>
      List.unmodifiable(_activeProperties);

  /// Filters offered for the `key:` word being typed.
  List<PropertyFilter> get propertySuggestions => _propertySuggestions;

  bool get _hasFilters => _hasChips || _textQuery != null;

  bool get _hasChips =>
      _activeTags.isNotEmpty ||
      _excludedTags.isNotEmpty ||
      _activeProperties.isNotEmpty;

  /// The text read as a query (`-word`, `OR`, parentheses, `created:`,
  /// FR-8.6), or null when it is plain words.
  ParsedQuery? get _textQuery =>
      SearchSyntax.parse(_searchQuery, keys: _keys ?? const {});

  /// What the filters are, to tell a stale search from the current one.
  String get _filterKey =>
      '$_activeTags|$_excludedTags|$_activeProperties|'
      '${_textQuery == null ? '' : _searchQuery.trim()}';

  /// The pinned notes and folders, in the order of their section (FR-4.10).
  List<PinnedItem> get pinned => _pinned;

  /// How the home list is ordered (FR-4.7), kept between launches.
  HomeSort get sort => _sort;
  bool isPinned(String id) => _pinned.any((p) => p.id == id);

  /// Words to search for, once the `#tag` words are left out; with the
  /// query syntax, the words it looks for and does not exclude.
  String get searchText {
    final query = _textQuery;
    if (query == null) return SearchTokens.text(_searchQuery);
    return SearchSyntax.wantedWords(query).join(' ');
  }

  /// Anything typed or filtered in the search bar (text, tags, properties).
  bool get hasSearchInput => _searchQuery.isNotEmpty || _hasFilters;

  /// Full-text results are shown (otherwise the home list, tag-filtered or not).
  bool get isTextSearch => searchText.isNotEmpty;

  /// What is being dragged on the home screen, while [isDragging].
  BlockNode? get dragged => _isDragging ? _dragged : null;
  BlockNode? _dragged;

  void setDragging(bool value, {BlockNode? node}) {
    if (_isDragging == value && _dragged == node) return;
    _isDragging = value;
    _dragged = value ? node : null;
    _overFolder = null;
    notifyListeners();
  }

  /// The name of the folder of the path what is dragged is over: let go, it
  /// goes into it (FR-4.15). The tile under the finger hides that name.
  String? get overFolder => _overFolder;
  String? _overFolder;

  void setOverFolder(String? name) {
    if (_overFolder == name) return;
    _overFolder = name;
    notifyListeners();
  }

  HomeStateManager() {
    _start();
    // Another device changed the workspace (sync design §7.5): the list
    // follows, once per burst of batches.
    _syncSubscription = SyncEvents.stream.listen((_) {
      _syncRefresh?.cancel();
      _syncRefresh = Timer(const Duration(milliseconds: 300), () {
        refreshCurrentView().catchError((Object e) {
          debugPrint('Refresh after a sync failed: $e');
        });
      });
    });
  }

  StreamSubscription<RemoteChanges>? _syncSubscription;
  Timer? _syncRefresh;

  Future<void> _start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _sort = HomeSort.fromName(prefs.getString(_sortKey));
      // A choice made while this was read wins.
      _grid ??= prefs.getBool(_gridKey);
    } catch (e) {
      debugPrint('Could not read how the home list is shown: $e');
    }
    await loadBlocks();
  }

  /// Orders the home list by [sort] and remembers the choice.
  Future<void> setSort(HomeSort sort) async {
    if (sort == _sort) return;
    _sort = sort;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortKey, sort.name);
    } catch (e) {
      debugPrint('Could not save the sort of the home list: $e');
    }
    // Read again: back to manual needs the order of the database.
    await refreshCurrentView();
  }

  /// [nodes] in the order chosen for the home list.
  Future<List<BlockNode>> _sorted(List<BlockNode> nodes) async {
    if (_sort != HomeSort.modified) return _sort.apply(nodes);
    final ids = <String>[];
    void collect(List<BlockNode> list) {
      for (final n in list) {
        ids.add(n.id);
        collect(n.children ?? const []);
      }
    }

    collect(nodes);
    Map<String, DateTime> changes = const {};
    try {
      changes = await BlockDatabase.instance.lastChildChanges(ids);
    } catch (e) {
      debugPrint('Could not read when the notes changed: $e');
    }
    return _sort.apply(nodes, modifiedAt: changes);
  }

  Future<void> loadBlocks() async {
    _folderStack.clear();
    final blocks = await BlockDatabase.instance.listChildHomeBlocks(null);
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    _nodes = await _sorted(BlockNode.buildRootNodes(blocks, blockContents));
    await _loadPins();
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
    final blocks = await BlockDatabase.instance.listChildHomeBlocks(folderId);
    final blockContents = await BlockContentDatabase.instance
        .selectListBlockContent(blocks);
    _nodes = await _sorted(
      BlockNode.buildRootNodes(blocks, blockContents, rootParentId: folderId),
    );
    await _loadPins();
    notifyListeners();
  }

  /// Adds [tag] to the search filters (FR-6.5). With several tags a note must
  /// carry all of them. Without text the home list shows the matching notes
  /// from every folder; with text, the search is limited to them. An
  /// [excluded] tag leaves out the notes carrying it (FR-8.6).
  Future<void> addTagFilter(String tag, {bool excluded = false}) async {
    final list = excluded ? _excludedTags : _activeTags;
    if (list.contains(tag)) return;
    list.add(tag);
    _lastChip = (
      text: excluded ? '-#$tag' : '#$tag',
      remove: () => list.remove(tag),
    );
    await _filtersChanged();
  }

  Future<void> removeTagFilter(String tag) async {
    if (!_activeTags.remove(tag)) return;
    _lastChip = null;
    await _filtersChanged();
  }

  Future<void> removeExcludedTag(String tag) async {
    if (!_excludedTags.remove(tag)) return;
    _lastChip = null;
    await _filtersChanged();
  }

  /// Adds a property filter (FR-2.9): like tags, several filters must all
  /// hold, and they limit the text search or, without text, show the
  /// matching notes from every folder.
  Future<void> addPropertyFilter(PropertyFilter filter) async {
    if (_activeProperties.contains(filter)) return;
    _activeProperties.add(filter);
    final value =
        filter.value.contains(RegExp(r'\s'))
            ? '"${filter.value}"'
            : filter.value;
    _lastChip = (
      text: '${filter.negated ? '-' : ''}${filter.key}:$value',
      remove: () => _activeProperties.remove(filter),
    );
    await _filtersChanged();
  }

  Future<void> removePropertyFilter(PropertyFilter filter) async {
    if (!_activeProperties.remove(filter)) return;
    _lastChip = null;
    await _filtersChanged();
  }

  /// A property suggestion was picked: the `key:...` being typed becomes a
  /// filter, or, inside an `OR` or a parenthesis, the word written whole.
  Future<void> selectPropertySuggestion(PropertyFilter filter) async {
    final rest = SearchTokens.dropProperty(_searchQuery);
    if (!SearchTokens.chipAllowed(_searchQuery)) {
      final value =
          filter.value.contains(RegExp(r'\s'))
              ? '"${filter.value}"'
              : filter.value;
      // The `-` and the parentheses typed before the key stay.
      final last = _searchQuery.substring(rest.length).trimLeft();
      final before = RegExp(r'^-?\(*').firstMatch(last)![0]!;
      _writeText('$rest$before${filter.key}:$value ');
      return;
    }
    _searchQuery = rest;
    await addPropertyFilter(filter);
  }

  /// Puts [text] in the search bar, as if typed.
  void _writeText(String text) {
    _propertySuggestions = [];
    _tagSuggestions = [];
    onSearchChanged(text);
  }

  /// The ids of the notes passing every filter: tags, properties, and the
  /// text's query (FR-8.6). Excluded tags and properties take their notes
  /// away from the others, or from every note when they are alone.
  Future<Set<String>> _filteredNoteIds() async {
    Set<String>? ids;
    bool some() => ids?.isNotEmpty ?? true;
    if (_activeTags.isNotEmpty) {
      ids = await TagDatabase.instance.getNoteIdsForTags(_activeTags);
    }
    final kept = [
      for (final f in _activeProperties)
        if (!f.negated) f,
    ];
    if (kept.isNotEmpty && some()) {
      final byProperty = await PropertySearch.noteIds(kept);
      ids = ids?.intersection(byProperty) ?? byProperty;
    }
    final query = _textQuery;
    if (query != null && some()) {
      final byQuery = await _queryNoteIds(query);
      ids = ids?.intersection(byQuery) ?? byQuery;
    }
    final left = [
      for (final f in _activeProperties)
        if (f.negated) f.withNegated(false),
    ];
    if ((_excludedTags.isNotEmpty || left.isNotEmpty) && some()) {
      var rest = ids ?? await _queryNoteIds(_everyNote);
      for (final tag in _excludedTags) {
        rest = rest.difference(
          await TagDatabase.instance.getNoteIdsForTags([tag]),
        );
      }
      for (final filter in left) {
        rest = rest.difference(await PropertySearch.noteIds([filter]));
      }
      ids = rest;
    }
    return ids ?? {};
  }

  static const _everyNote = ParsedQuery(
    kind: QueryKind.notes,
    filter: Everything(),
  );

  /// The notes [query] keeps, templates left out.
  Future<Set<String>> _queryNoteIds(ParsedQuery query) async {
    final db = await BlockDatabase.instance.database;
    final result = await QueryEngine(db).run(query);
    return {for (final hit in result.hits) hit.noteId};
  }

  Future<void> _filtersChanged() async {
    _tagSuggestions = [];
    _propertySuggestions = [];
    await _refilter();
  }

  /// Searches again, or shows the filtered list again, after a filter
  /// changed.
  Future<void> _refilter() async {
    if (isTextSearch) {
      _runSearch(immediately: true);
    } else {
      _searchResults = [];
      _isSearching = false;
      notifyListeners();
      await refreshCurrentView();
    }
  }

  /// A suggestion was picked: the `#word` being typed becomes a tag filter
  /// (excluded after a `-`), or, inside an `OR` or a parenthesis, the tag
  /// written whole.
  Future<void> selectTagSuggestion(String tag) async {
    final query = _searchQuery;
    final excluded = SearchTokens.lastExcluded(query);
    final rest = SearchTokens.dropLastWord(query);
    if (!SearchTokens.chipAllowed(query)) {
      final last = query.trimRight().substring(rest.trimRight().length).trim();
      final opening = RegExp(r'^-?\(*').firstMatch(last)![0]!;
      _writeText('$rest$opening#$tag ');
      return;
    }
    _searchQuery = rest;
    await addTagFilter(tag, excluded: excluded);
  }

  /// Enter in the search bar accepts the first suggestion, if any, or turns
  /// the `key:value` being typed into a filter when the key exists.
  Future<void> submitSearch() async {
    if (_tagSuggestions.isNotEmpty) {
      await selectTagSuggestion(_tagSuggestions.first);
    } else if (_propertySuggestions.isNotEmpty) {
      await selectPropertySuggestion(_propertySuggestions.first);
    } else {
      final typing = SearchTokens.typingProperty(_searchQuery);
      if (typing == null) return;
      final key = await PropertySearch.existingKey(typing.key);
      if (key == null || !PropertyFilter.valid(typing.value)) return;
      await selectPropertySuggestion(
        PropertyFilter(
          key,
          typing.value,
          SearchTokens.lastExcluded(_searchQuery),
        ),
      );
    }
  }

  Future<void> _loadFiltered() async {
    final ids = await _filteredNoteIds();
    final blocks = await BlockDatabase.instance.listHomeBlocksByIds(ids);
    final contents = await BlockContentDatabase.instance.selectListBlockContent(
      blocks,
    );
    final byBlock = {for (final c in contents) c.blockId: c};
    _nodes = await _sorted([
      for (final block in blocks)
        BlockNode.fromBlockAndContent(block, byBlock[block.id]!),
    ]);
    await _loadPins();
    notifyListeners();
  }

  Future<void> refreshCurrentView() async {
    // Something was imported, moved or deleted: the index follows (FR-7.14).
    SemanticIndex.instance.requestUpdate();
    if (_hasFilters) return _loadFiltered();
    debugPrint(
      'Refreshing current view - folder stack empty: ${_folderStack.isEmpty}',
    );

    if (_folderStack.isEmpty) {
      final blocks = await BlockDatabase.instance.listChildHomeBlocks(null);
      debugPrint('Loaded ${blocks.length} blocks from home');
      final blockContents = await BlockContentDatabase.instance
          .selectListBlockContent(blocks);
      _nodes = await _sorted(BlockNode.buildRootNodes(blocks, blockContents));
      debugPrint('Built ${_nodes.length} root nodes');
      await _loadPins();
      notifyListeners();
    } else {
      await _refreshFolder(_folderStack.last.id);
    }
  }

  // ---------------------------------------------------------------------------
  // Pinned items (FR-4.10)
  // ---------------------------------------------------------------------------

  Future<void> _loadPins() async {
    try {
      _pinned = await PinService.instance.list();
    } catch (e) {
      debugPrint('Loading the pinned items failed: $e');
    }
  }

  /// Pins [id] at the end of the section, or takes its pin away.
  Future<void> togglePin(String id) async {
    if (isPinned(id)) {
      await PinService.instance.unpin(id);
    } else {
      await PinService.instance.pin(id);
    }
    await _loadPins();
    notifyListeners();
  }

  /// Moves the pinned item at [oldIndex] to [newIndex] (indexes as given by
  /// `onReorderItem`: [newIndex] is already where it lands).
  Future<void> reorderPins(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    final items = List<PinnedItem>.of(_pinned);
    final moved = items.removeAt(oldIndex);
    items.insert(newIndex.clamp(0, items.length), moved);
    _pinned = items;
    notifyListeners();
    await PinService.instance.reorder([for (final p in items) p.id]);
    await _loadPins();
    notifyListeners();
  }

  /// Shows the folder [folderId], with its parents in the breadcrumb, from
  /// wherever the home screen is (a pinned folder, the Journal).
  Future<void> openFolderById(String folderId) async {
    final chain = <BlockNode>[];
    String? id = folderId;
    while (id != null) {
      final block = await BlockDatabase.instance.getBlockById(id);
      if (block == null || block.type.name != 'folder') break;
      final content = await BlockContentDatabase.instance.selectBlockContent(
        id,
      );
      chain.insert(0, BlockNode.fromBlockAndContent(block, content));
      id = block.parentId;
    }
    if (chain.isEmpty) return;
    if (hasSearchInput) clearSearch();
    await loadFolderWithChain(chain);
  }

  /// Moves [node] and everything under it to the trash (FR-2.13); the files
  /// of images and PDFs stay until the trash is purged.
  Future<TrashItem> deleteNode(BlockNode node) async {
    final item = await TrashService.instance.moveToTrash(node.id);
    await refreshCurrentView();
    return item;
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

  /// Moves [node] under [parentId] (null for the root). A folder is never
  /// moved into itself or one of its own sub-folders.
  Future<void> moveNodeToParent(BlockNode node, String? parentId) async {
    setDragging(false);
    var ancestor = parentId;
    while (ancestor != null) {
      if (ancestor == node.id) return;
      ancestor =
          (await BlockDatabase.instance.getBlockById(ancestor))?.parentId;
    }
    await BlockDatabase.instance.updateBlockParent(node.id, parentId);
    await refreshCurrentView();
  }

  /// Moves [node] to the end of folder [parentId] (null for the root) and
  /// returns what puts it back where it was.
  Future<Future<void> Function()> moveWithUndo(
    BlockNode node,
    String? parentId,
  ) async {
    final database = BlockDatabase.instance;
    final before = await database.getBlockById(node.id);
    await moveNodeToParent(node, parentId);
    return () async {
      if (before == null) return;
      await database.updateBlockParent(
        node.id,
        before.parentId,
        order: before.order,
      );
      await refreshCurrentView();
    };
  }

  void onSearchChanged(String query) {
    // `OR` right after a chip: the chip goes back into the text, so that
    // the two sides of the `OR` are both there (FR-8.6).
    final chip = _lastChip;
    if (chip != null && RegExp(r'^OR\s').hasMatch(query)) {
      _lastChip = null;
      chip.remove();
      onSearchChanged('${chip.text} $query');
      return;
    }
    final before = _filterKey;
    _searchQuery = query;
    _searchDebounce?.cancel();
    if (_keys == null && SearchSyntax.isStructured(query)) _loadKeys();
    _updateTagSuggestions(query);
    _updatePropertySuggestions(query);

    if (!isTextSearch) {
      _searchResults = [];
      _hybridResults = null;
      _isSearching = false;
      notifyListeners();
      // The text's query changed: the filtered list follows.
      if (_filterKey != before) {
        _searchDebounce = Timer(
          const Duration(milliseconds: 300),
          refreshCurrentView,
        );
      }
      return;
    }
    _runSearch();
  }

  /// Reads the property keys in use, then searches again with them.
  Future<void> _loadKeys() async {
    _keys = const {};
    try {
      final keys = await PropertySearch.keys();
      _keys = {for (final k in keys) k.toLowerCase()};
    } catch (e) {
      debugPrint('Could not read the property keys: $e');
      return;
    }
    if (_textQuery != null) await _refilter();
  }

  void _runSearch({bool immediately = false}) {
    _searchDebounce?.cancel();
    _isSearching = true;
    notifyListeners();

    Future<void> search() async {
      final text = searchText;
      final filters = _filterKey;
      final noteIds = _hasFilters ? await _filteredNoteIds() : null;
      // The meaning is looked for at the same time as the words. The words
      // never wait for it: what it finds once they are shown is added at the
      // end, so that nothing moves under the pointer.
      final semantic = _semanticSearch(text, noteIds);
      List<SemanticMatch>? early;
      semantic?.then((found) => early = found ?? const []);
      final results = await BlockContentDatabase.instance.searchBlocks(
        text,
        noteIds: noteIds,
        // The query chose the notes; a block shows with any of its words.
        any: _textQuery != null,
      );
      // The input moved on while the query ran: a newer search owns the state.
      if (text != searchText || filters != _filterKey) {
        return;
      }
      _searchResults = results;
      _isSearching = false;
      if (semantic == null) {
        _hybridResults = null;
        _semanticSearching = false;
        notifyListeners();
        return;
      }
      final inTime = early;
      if (inTime != null) {
        _hybridResults = HybridSearch.fuse(results, inTime);
        _semanticSearching = false;
        notifyListeners();
        return;
      }
      _hybridResults = HybridSearch.wordsOnly(results);
      _semanticSearching = true;
      notifyListeners();
      final late = await semantic;
      if (text != searchText || filters != _filterKey) {
        return;
      }
      _hybridResults = HybridSearch.appendLate(
        _hybridResults ?? const [],
        late ?? const [],
      );
      _semanticSearching = false;
      notifyListeners();
    }

    if (immediately) {
      search();
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 300), search);
    }
  }

  /// The notes close in meaning to [text] (FR-7.9), within the filters;
  /// null when semantic search is off or [text] says too little, completes
  /// with null when a newer search took its turn at the model. A failure
  /// gives no semantic results, never a failed search.
  Future<List<SemanticMatch>?>? _semanticSearch(
    String text,
    Set<String>? noteIds,
  ) {
    final index = SemanticIndex.instance;
    if (!index.enabled || !SemanticIndex.worthEmbedding(text)) return null;
    return () async {
      try {
        final found = await index.searchLatest(
          text,
          limit: noteIds == null ? 20 : 60,
        );
        if (found == null) return null;
        return [
          for (final m in found)
            if (noteIds == null || noteIds.contains(m.noteId)) m,
        ].take(20).toList();
      } catch (e) {
        debugPrint('Semantic search failed: $e');
        return const <SemanticMatch>[];
      }
    }();
  }

  /// Autocompletes the `#word` being typed, and turns a finished `#tag ` that
  /// exists into a filter.
  Future<void> _updateTagSuggestions(String query) async {
    final typing = SearchTokens.typingTag(query);
    final finished = SearchTokens.finishedTag(query);
    if (typing == null &&
        finished == null &&
        SearchTokens.finishedExcludedTag(query) == null) {
      if (_tagSuggestions.isNotEmpty) {
        _tagSuggestions = [];
        notifyListeners();
      }
      return;
    }

    final all = await TagDatabase.instance.getAllTags();
    if (query != _searchQuery) return; // stale

    // A finished tag in use becomes a chip, unless it belongs to an `OR`
    // or a parenthesis of the text.
    final excluded = SearchTokens.finishedExcludedTag(query);
    final done = finished ?? excluded;
    if (done != null &&
        SearchTokens.chipAllowed(query) &&
        all.any((u) => u.tag == done)) {
      _searchQuery = SearchTokens.dropLastWord(query);
      await addTagFilter(done, excluded: excluded != null);
      return;
    }

    _tagSuggestions =
        [
          if (typing != null)
            for (final usage in all)
              if (usage.tag.startsWith(typing) &&
                  !_activeTags.contains(usage.tag) &&
                  !_excludedTags.contains(usage.tag))
                usage.tag,
        ].take(8).toList();
    notifyListeners();
  }

  /// Suggests filters for the `key:value` being typed when the key is in
  /// use, and turns a finished `key:value ` into a filter.
  Future<void> _updatePropertySuggestions(String query) async {
    final typing = SearchTokens.typingProperty(query);
    final finished = SearchTokens.finishedProperty(query);
    if (typing == null && finished == null) {
      if (_propertySuggestions.isNotEmpty) {
        _propertySuggestions = [];
        notifyListeners();
      }
      return;
    }

    final typed = (typing ?? finished)!.key.toLowerCase();
    // `created:` and `modified:` are dates of the query syntax (FR-8.6).
    final key =
        typed == 'created' || typed == 'modified'
            ? null
            : await PropertySearch.existingKey(typed);
    if (query != _searchQuery) return; // stale
    final negated = SearchTokens.lastExcluded(query);
    if (key == null) {
      if (_propertySuggestions.isNotEmpty) {
        _propertySuggestions = [];
        notifyListeners();
      }
      return;
    }

    if (finished != null) {
      // Inside an `OR` or a parenthesis, or not a whole comparison: text.
      if (!SearchTokens.chipAllowed(query) ||
          !PropertyFilter.valid(finished.value)) {
        if (_propertySuggestions.isNotEmpty) {
          _propertySuggestions = [];
          notifyListeners();
        }
        return;
      }
      _searchQuery = SearchTokens.dropProperty(query);
      await addPropertyFilter(PropertyFilter(key, finished.value, negated));
      return;
    }

    final values = await PropertySearch.values(key, typed: typing!.value);
    if (query != _searchQuery) return; // stale
    _propertySuggestions =
        [
          if (typing.value.isEmpty) PropertyFilter(key, '', negated),
          for (final v in values) PropertyFilter(key, v, negated),
        ].where((f) => !_activeProperties.contains(f)).take(8).toList();
    notifyListeners();
  }

  /// Empties the search bar: text, tag and property filters.
  void clearSearch() {
    _searchDebounce?.cancel();
    final hadTags = _hasFilters;
    _activeTags.clear();
    _excludedTags.clear();
    _activeProperties.clear();
    _lastChip = null;
    _keys = null;
    _propertySuggestions = [];
    _searchQuery = "";
    _tagSuggestions = [];
    _isSearching = false;
    _searchResults = [];
    _hybridResults = null;
    notifyListeners();
    if (hadTags) refreshCurrentView();
  }

  var _disposed = false;

  /// A search or a refresh still running when the home screen goes away
  /// ends without telling anyone.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchDebounce?.cancel();
    _syncSubscription?.cancel();
    _syncRefresh?.cancel();
    super.dispose();
  }

  /// Shows the home list as a list or as a grid, and remembers the choice.
  Future<void> toggleViewMode() async {
    final grid = _grid = !isGridView;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_gridKey, grid);
    } catch (e) {
      debugPrint('Could not save how the home list is shown: $e');
    }
  }

  /// Back to the root folder: the Notes tab chosen again (FR-14.5).
  void navigateToRoot() {
    if (_folderStack.isEmpty) return;
    _folderStack.clear();
    refreshCurrentView();
  }

  void navigateBack() => navigateUp(1);

  /// Shows the folder [levels] above.
  void navigateUp(int levels) {
    final keep = _folderStack.length - levels;
    if (levels <= 0 || keep < 0) return;
    _folderStack.removeRange(keep, _folderStack.length);
    refreshCurrentView();
  }

  /// The note or folder [id]: from the list on screen when it is there, else
  /// read from the database. The list holds one folder only, and a search
  /// finds notes in every folder.
  Future<BlockNode?> nodeById(String id) async {
    final shown = findNodeById(id, _nodes);
    if (shown != null) return shown;
    final block = await BlockDatabase.instance.getBlockById(id);
    if (block == null) return null;
    final content = await BlockContentDatabase.instance.selectBlockContent(id);
    return BlockNode.fromBlockAndContent(block, content);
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
