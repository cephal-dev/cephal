/// What a node of the graph stands for.
enum GraphNodeKind { note, tag }

/// Why two nodes are joined (FR-8.2): a `[[link]]`, a `((block reference))`
/// or a `#tag` the note carries.
enum GraphEdgeKind { link, reference, tag }

/// One node of a [NoteGraph]: a note, or a tag joining the notes that carry
/// it.
class GraphNode {
  const GraphNode({
    required this.id,
    required this.label,
    required this.kind,
    this.degree = 0,
  });

  /// The note id, or [tagId] of the tag.
  final String id;

  /// The note title, or the tag without its `#`.
  final String label;
  final GraphNodeKind kind;

  /// The number of edges at the node, in the graph it belongs to.
  final int degree;

  bool get isTag => kind == GraphNodeKind.tag;

  /// The tag of a tag node.
  String? get tag => isTag ? id.substring(tagPrefix.length) : null;

  /// Note ids are UUIDs: they never start with this.
  static const tagPrefix = 'tag:';

  static String tagId(String tag) => '$tagPrefix$tag';

  GraphNode withDegree(int degree) =>
      GraphNode(id: id, label: label, kind: kind, degree: degree);

  @override
  String toString() => 'GraphNode($label, ${kind.name}, $degree)';
}

/// An edge between two nodes; links and references have a direction, kept
/// for the painter, but the layout and the neighbours ignore it.
class GraphEdge {
  const GraphEdge(this.source, this.target, this.kind, {this.weight = 1});

  final String source;
  final String target;
  final GraphEdgeKind kind;

  /// How many links (or references) of that kind go from source to target.
  final int weight;

  String other(String id) => id == source ? target : source;

  @override
  String toString() => 'GraphEdge($source -> $target, ${kind.name})';
}

/// The nodes and edges to draw, with what was left out when the graph was
/// sampled (FR-8.2).
class NoteGraph {
  NoteGraph({
    required List<GraphNode> nodes,
    required this.edges,
    int? totalNotes,
  }) : nodes = _withDegrees(nodes, edges),
       totalNotes =
           totalNotes ??
           nodes.where((n) => n.kind == GraphNodeKind.note).length;

  final List<GraphNode> nodes;
  final List<GraphEdge> edges;

  /// The notes the filters keep, before sampling.
  final int totalNotes;

  int get noteCount => nodes.where((n) => n.kind == GraphNodeKind.note).length;

  /// Whether some notes the filters keep are not drawn.
  bool get sampled => noteCount < totalNotes;

  late final Map<String, int> _index = {
    for (var i = 0; i < nodes.length; i++) nodes[i].id: i,
  };

  int? indexOf(String id) => _index[id];

  GraphNode? node(String id) {
    final i = _index[id];
    return i == null ? null : nodes[i];
  }

  /// The nodes joined to [id], once each.
  Set<String> neighbours(String id) => {
    for (final e in edges)
      if (e.source == id) e.target else if (e.target == id) e.source,
  };

  static List<GraphNode> _withDegrees(
    List<GraphNode> nodes,
    List<GraphEdge> edges,
  ) {
    final degree = <String, int>{};
    for (final e in edges) {
      degree[e.source] = (degree[e.source] ?? 0) + 1;
      degree[e.target] = (degree[e.target] ?? 0) + 1;
    }
    return [for (final n in nodes) n.withDegree(degree[n.id] ?? 0)];
  }
}
