import 'dart:typed_data';

import 'package:Cephal/graph/force_layout.dart';
import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/graph/graph_parts.dart';
import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/graph/graph_view.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';

import 'package:material_ui/material_ui.dart';

/// The local graph (FR-8.1): a note and the notes it links to or that link
/// to it, one or two levels out, with its tags. Selecting a node can open
/// it or put it in the middle (FR-8.3); back goes to the previous centre.
class LocalGraphPage extends StatefulWidget {
  const LocalGraphPage({
    super.key,
    required this.noteId,
    required this.onOpenNote,
    this.closeOnOpen = true,
    this.layout = ForceLayout.compute,
  });

  final String noteId;

  /// Opens a note of the graph.
  final Future<void> Function(String noteId) onOpenNote;

  /// Whether opening a note closes the graph first: yes from the editor,
  /// which then opens the note; no from the global graph, kept below it.
  final bool closeOnOpen;

  final GraphLayouter layout;

  static Future<void> open(
    BuildContext context, {
    required String noteId,
    required Future<void> Function(String noteId) onOpenNote,
    bool closeOnOpen = true,
  }) => Navigator.push(
    context,
    MaterialPageRoute(
      builder:
          (_) => LocalGraphPage(
            noteId: noteId,
            onOpenNote: onOpenNote,
            closeOnOpen: closeOnOpen,
          ),
    ),
  );

  @override
  State<LocalGraphPage> createState() => _LocalGraphPageState();
}

class _LocalGraphPageState extends State<LocalGraphPage> {
  late String _center = widget.noteId;
  final _trail = <String>[];
  int _depth = 1;
  Set<GraphEdgeKind> _kinds = GraphService.allKinds;

  NoteGraph? _graph;
  Float32List? _positions;
  String? _selected;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final db = await BlockDatabase.instance.database;
    final graph = await GraphService.local(
      db,
      _center,
      depth: _depth,
      kinds: _kinds,
    );
    final previous =
        _graph == null || _positions == null
            ? null
            : positionsById(_graph!, _positions!);
    final positions = await widget.layout(
      layoutInputFor(graph, previous: previous, fixedId: _center),
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _graph = graph;
      _positions = positions;
      if (_selected != null && graph.node(_selected!) == null) {
        _selected = null;
      }
    });
  }

  void _recentre(String id) {
    if (id == _center) return;
    setState(() {
      _trail.add(_center);
      _center = id;
      _selected = null;
    });
    _load();
  }

  void _back() {
    setState(() {
      _center = _trail.removeLast();
      _selected = null;
    });
    _load();
  }

  Future<void> _open(String id) async {
    if (widget.closeOnOpen) Navigator.pop(context);
    await widget.onOpenNote(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final graph = _graph;
    final positions = _positions;
    final selected = _selected == null ? null : graph?.node(_selected!);
    final alone = graph != null && graph.nodes.length <= 1;

    return PopScope(
      canPop: _trail.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            graph?.node(_center)?.label.trim().isNotEmpty == true
                ? graph!.node(_center)!.isTag
                    ? '#${graph.node(_center)!.label}'
                    : graph.node(_center)!.label
                : l10n.localGraphTitle,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<int>(
                    key: const ValueKey('graph-depth'),
                    showSelectedIcon: false,
                    segments: [
                      for (final d in const [1, 2])
                        ButtonSegment(
                          value: d,
                          label: Text(l10n.graphDepth(d)),
                        ),
                    ],
                    selected: {_depth},
                    onSelectionChanged: (s) {
                      setState(() => _depth = s.single);
                      _load();
                    },
                  ),
                  GraphKindChips(
                    kinds: _kinds,
                    onChanged: (kinds) {
                      setState(() => _kinds = kinds);
                      _load();
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child:
                  graph == null || positions == null
                      ? const Center(child: CircularProgressIndicator())
                      : Stack(
                        children: [
                          Positioned.fill(
                            child: GraphView(
                              key: const ValueKey('local-graph'),
                              graph: graph,
                              positions: positions,
                              centerId: _center,
                              selectedId: _selected,
                              semanticLabel: l10n.graphSemantics(
                                graph.noteCount,
                                graph.edges.length,
                              ),
                              onSelect: (id) => setState(() => _selected = id),
                            ),
                          ),
                          if (alone)
                            Align(
                              alignment: const Alignment(0, -0.6),
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  l10n.graphNoLinks,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                            ),
                          if (selected != null)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 560,
                                ),
                                child: GraphSelectionCard(
                                  node: selected,
                                  onClose:
                                      () => setState(() => _selected = null),
                                  actions: [
                                    if (selected.id != _center)
                                      TextButton(
                                        key: const ValueKey('graph-centre'),
                                        onPressed: () => _recentre(selected.id),
                                        child: Text(l10n.graphCentre),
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
      ),
    );
  }
}
