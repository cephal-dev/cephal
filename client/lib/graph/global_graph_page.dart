import 'dart:typed_data';

import 'package:Cephal/graph/force_layout.dart';
import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/graph/graph_parts.dart';
import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/graph/graph_view.dart';
import 'package:Cephal/graph/local_graph_page.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/navigation_service.dart';

import 'package:material_ui/material_ui.dart';

/// How far back the global graph looks (FR-8.2).
enum GraphTimeRange {
  any(null),
  week(7),
  month(30),
  year(365);

  const GraphTimeRange(this.days);
  final int? days;

  String label(AppLocalizations l10n) => switch (this) {
    any => l10n.graphTimeAny,
    week => l10n.graphTimeWeek,
    month => l10n.graphTimeMonth,
    year => l10n.graphTimeYear,
  };
}

/// The global graph (FR-8.2): every note and what joins them, filtered by
/// tag, kind of edge and time. Above [GraphService.sampleSize] nodes it
/// shows the most linked and says so. A selected note opens, or shows its
/// own local graph (FR-8.3).
class GlobalGraphPage extends StatefulWidget {
  const GlobalGraphPage({
    super.key,
    required this.onOpenNote,
    this.layout = ForceLayout.compute,
    this.now = DateTime.now,
    this.sampleSize = GraphService.sampleSize,
  });

  /// Opens a note over the graph.
  final Future<void> Function(BuildContext context, String noteId) onOpenNote;
  final GraphLayouter layout;
  final DateTime Function() now;
  final int sampleSize;

  static Future<void> open(
    BuildContext context,
    NavigationService navigationService,
  ) => Navigator.push(
    context,
    MaterialPageRoute(
      builder:
          (_) => GlobalGraphPage(
            onOpenNote:
                (context, id) => navigationService.openNoteById(context, id),
          ),
    ),
  );

  @override
  State<GlobalGraphPage> createState() => _GlobalGraphPageState();
}

class _GlobalGraphPageState extends State<GlobalGraphPage> {
  Set<GraphEdgeKind> _kinds = GraphService.allKinds;
  Set<String> _tags = {};
  GraphTimeRange _range = GraphTimeRange.any;

  NoteGraph? _graph;
  Float32List? _positions;
  String? _selected;
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  GraphFilter get _filter => GraphFilter(
    kinds: _kinds,
    tags: _tags,
    changedSince:
        _range.days == null
            ? null
            : widget.now().subtract(Duration(days: _range.days!)),
  );

  Future<void> _load() async {
    final generation = ++_generation;
    if (!_loading) setState(() => _loading = true);
    final db = await BlockDatabase.instance.database;
    final graph = await GraphService.global(
      db,
      filter: _filter,
      sampleSize: widget.sampleSize,
    );
    final previous =
        _graph == null || _positions == null
            ? null
            : positionsById(_graph!, _positions!);
    final positions = await widget.layout(
      layoutInputFor(graph, previous: previous),
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _graph = graph;
      _positions = positions;
      _loading = false;
      if (_selected != null && graph.node(_selected!) == null) {
        _selected = null;
      }
    });
  }

  Future<void> _open(String id) async {
    await widget.onOpenNote(context, id);
    // The note may have new links.
    if (mounted) await _load();
  }

  Future<void> _neighbours(String id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => LocalGraphPage(
              noteId: id,
              closeOnOpen: false,
              layout: widget.layout,
              onOpenNote: (noteId) => widget.onOpenNote(context, noteId),
            ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _pickTags() async {
    final l10n = AppLocalizations.of(context);
    final all =
        (await TagDatabase.instance.getAllTags()).map((t) => t.tag).toList()
          ..sort();
    if (!mounted) return;
    final picked = {..._tags};
    final result = await showDialog<Set<String>>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: Text(l10n.graphTagFilterTitle),
                  content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final tag in all)
                            FilterChip(
                              key: ValueKey('graph-tag-$tag'),
                              label: Text('#$tag'),
                              selected: picked.contains(tag),
                              onSelected:
                                  (on) => setDialogState(
                                    () =>
                                        on
                                            ? picked.add(tag)
                                            : picked.remove(tag),
                                  ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('graph-tags-apply'),
                      onPressed: () => Navigator.pop(context, picked),
                      child: Text(l10n.graphApply),
                    ),
                  ],
                ),
          ),
    );
    if (result == null || !mounted) return;
    setState(() => _tags = result);
    await _load();
  }

  void _clearFilters() {
    setState(() {
      _kinds = GraphService.allKinds;
      _tags = {};
      _range = GraphTimeRange.any;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final graph = _graph;
    final positions = _positions;
    final selected = _selected == null ? null : graph?.node(_selected!);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.globalGraphTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GraphKindChips(
                  kinds: _kinds,
                  onChanged: (kinds) {
                    setState(() => _kinds = kinds);
                    _load();
                  },
                ),
                PopupMenuButton<GraphTimeRange>(
                  key: const ValueKey('graph-time'),
                  initialValue: _range,
                  onSelected: (range) {
                    setState(() => _range = range);
                    _load();
                  },
                  itemBuilder:
                      (context) => [
                        for (final r in GraphTimeRange.values)
                          PopupMenuItem(
                            key: ValueKey('graph-time-${r.name}'),
                            value: r,
                            child: Text(r.label(l10n)),
                          ),
                      ],
                  child: Chip(
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(_range.label(l10n)),
                  ),
                ),
                ActionChip(
                  key: const ValueKey('graph-tags'),
                  avatar: const Icon(Icons.sell_outlined, size: 18),
                  label: Text(l10n.graphTagFilter),
                  onPressed: _pickTags,
                ),
                for (final tag in _tags)
                  InputChip(
                    label: Text('#$tag'),
                    onDeleted: () {
                      setState(() => _tags = {..._tags}..remove(tag));
                      _load();
                    },
                  ),
              ],
            ),
          ),
          if (graph != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  graph.sampled
                      ? l10n.graphSampled(graph.noteCount, graph.totalNotes)
                      : l10n.graphNoteCount(graph.totalNotes),
                  key: const ValueKey('graph-count'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          SizedBox(
            height: 2,
            child: _loading ? const LinearProgressIndicator() : null,
          ),
          const Divider(height: 1),
          Expanded(
            child:
                graph == null || positions == null
                    ? const SizedBox.shrink()
                    : graph.nodes.isEmpty
                    ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.graphEmpty),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: _clearFilters,
                            child: Text(l10n.graphClearFilters),
                          ),
                        ],
                      ),
                    )
                    : Stack(
                      children: [
                        Positioned.fill(
                          child: GraphView(
                            key: const ValueKey('global-graph'),
                            graph: graph,
                            positions: positions,
                            selectedId: _selected,
                            semanticLabel: l10n.graphSemantics(
                              graph.noteCount,
                              graph.edges.length,
                            ),
                            onSelect: (id) => setState(() => _selected = id),
                          ),
                        ),
                        if (selected != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: GraphSelectionCard(
                                node: selected,
                                onClose: () => setState(() => _selected = null),
                                actions: [
                                  TextButton(
                                    key: const ValueKey('graph-neighbours'),
                                    onPressed: () => _neighbours(selected.id),
                                    child: Text(l10n.graphNeighbours),
                                  ),
                                  if (!selected.isTag)
                                    FilledButton.tonal(
                                      key: const ValueKey('graph-open'),
                                      onPressed: () => _open(selected.id),
                                      child: Text(l10n.graphOpen),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
          ),
        ],
      ),
    );
  }
}
