import 'dart:typed_data';

import 'package:Cephal/graph/force_layout.dart';
import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/l10n/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

/// Computes a layout; [ForceLayout.compute] in the app, [ForceLayout.run]
/// wrapped in a future in tests.
typedef GraphLayouter = Future<Float32List> Function(LayoutInput input);

/// The layout input of [graph], starting each node from where it was in
/// [previous] (by id), with [fixedId] held in the middle.
LayoutInput layoutInputFor(
  NoteGraph graph, {
  Map<String, Offset>? previous,
  String? fixedId,
}) {
  final index = {
    for (var i = 0; i < graph.nodes.length; i++) graph.nodes[i].id: i,
  };
  final a = <int>[];
  final b = <int>[];
  for (final e in graph.edges) {
    final i = index[e.source];
    final j = index[e.target];
    if (i == null || j == null) continue;
    a.add(i);
    b.add(j);
  }
  Float32List? start;
  if (previous != null && previous.isNotEmpty) {
    start = Float32List(graph.nodes.length * 2);
    for (var i = 0; i < graph.nodes.length; i++) {
      final p = previous[graph.nodes[i].id];
      start[i * 2] = p?.dx ?? double.nan;
      start[i * 2 + 1] = p?.dy ?? double.nan;
    }
    // The old centre is not the new one: its place is taken.
    if (fixedId != null && previous[fixedId] != null) {
      final shift = previous[fixedId]!;
      for (var i = 0; i < start.length; i += 2) {
        start[i] -= shift.dx;
        start[i + 1] -= shift.dy;
      }
    }
  }
  return LayoutInput(
    count: graph.nodes.length,
    edgesA: Int32List.fromList(a),
    edgesB: Int32List.fromList(b),
    start: start,
    fixed: fixedId == null ? null : index[fixedId],
  );
}

Map<String, Offset> positionsById(NoteGraph graph, Float32List positions) => {
  for (var i = 0; i < graph.nodes.length; i++)
    graph.nodes[i].id: Offset(positions[i * 2], positions[i * 2 + 1]),
};

/// The kinds of edge to draw (FR-8.2): links, references, tags.
class GraphKindChips extends StatelessWidget {
  const GraphKindChips({
    super.key,
    required this.kinds,
    required this.onChanged,
  });

  final Set<GraphEdgeKind> kinds;
  final ValueChanged<Set<GraphEdgeKind>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget chip(GraphEdgeKind kind, String label) => FilterChip(
      key: ValueKey('graph-kind-${kind.name}'),
      label: Text(label),
      selected: kinds.contains(kind),
      onSelected:
          (on) => onChanged(on ? {...kinds, kind} : ({...kinds}..remove(kind))),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        chip(GraphEdgeKind.link, l10n.graphLinks),
        chip(GraphEdgeKind.reference, l10n.graphReferences),
        chip(GraphEdgeKind.tag, l10n.graphTags),
      ],
    );
  }
}

/// The selected node (FR-8.3): its name, how many connections it has, and
/// what can be done with it.
class GraphSelectionCard extends StatelessWidget {
  const GraphSelectionCard({
    super.key,
    required this.node,
    required this.actions,
    this.onClose,
  });

  final GraphNode node;
  final List<Widget> actions;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = node.label.trim().isEmpty ? l10n.untitled : node.label;
    return Card(
      key: const ValueKey('graph-selection'),
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              node.isTag ? Icons.sell_outlined : Icons.description_outlined,
              color:
                  node.isTag
                      ? theme.colorScheme.secondary
                      : theme.colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    node.isTag ? '#$label' : label,
                    style: theme.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    l10n.graphConnections(node.degree),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Wrap(spacing: 4, children: actions),
            if (onClose != null)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: onClose,
              ),
          ],
        ),
      ),
    );
  }
}
