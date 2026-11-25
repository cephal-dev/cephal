import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/template_service.dart';

import 'package:sqflite/sqflite.dart';

/// What the global graph keeps (FR-8.2).
class GraphFilter {
  const GraphFilter({
    this.kinds = GraphService.allKinds,
    this.tags = const {},
    this.changedSince,
  });

  /// The kinds of edge drawn; without [GraphEdgeKind.tag] there are no tag
  /// nodes.
  final Set<GraphEdgeKind> kinds;

  /// Only the notes that carry every one of these tags (nested tags count).
  final Set<String> tags;

  /// Only the notes changed since then.
  final DateTime? changedSince;

  GraphFilter copyWith({
    Set<GraphEdgeKind>? kinds,
    Set<String>? tags,
    DateTime? Function()? changedSince,
  }) => GraphFilter(
    kinds: kinds ?? this.kinds,
    tags: tags ?? this.tags,
    changedSince: changedSince == null ? this.changedSince : changedSince(),
  );
}

/// Reads the graph of the notes from the database (FR-8.1, FR-8.2): an edge
/// for each pair of notes joined by `[[links]]` or `((references))` in either
/// direction, and tag nodes joining the notes that carry a tag.
class GraphService {
  GraphService._();

  static const allKinds = {
    GraphEdgeKind.link,
    GraphEdgeKind.reference,
    GraphEdgeKind.tag,
  };

  /// Above this many nodes the global graph keeps the most linked ones
  /// (FR-8.2). The local graph is never cut.
  static const sampleSize = 500;

  /// The note (or tag node) [centerId] and the notes within [depth] steps of
  /// it by links and references (FR-8.1). Tags are not walked through, so a
  /// common tag does not pull in half the workspace: the centre's tags are
  /// shown, and those shared by two notes of the graph. A tag at the centre
  /// shows the notes that carry it.
  ///
  /// Empty when [centerId] is not a note or a tag.
  static Future<NoteGraph> local(
    DatabaseExecutor db,
    String centerId, {
    int depth = 1,
    Set<GraphEdgeKind> kinds = allKinds,
  }) async {
    final noteEdges = await _noteEdges(db, kinds);
    final centerTag =
        centerId.startsWith(GraphNode.tagPrefix)
            ? centerId.substring(GraphNode.tagPrefix.length)
            : null;

    final notes = <String>{};
    final edges = <GraphEdge>[];
    var frontier = <String>{};
    if (centerTag != null) {
      final tagged = await TagDatabase.noteIdsForTags(db, [centerTag]);
      notes.addAll(tagged);
      frontier = {...tagged};
      for (final id in tagged) {
        edges.add(GraphEdge(id, centerId, GraphEdgeKind.tag));
      }
      depth -= 1;
    } else {
      final exists = await db.rawQuery(
        "SELECT 1 FROM block WHERE id = ? AND type = 'note'",
        [centerId],
      );
      if (exists.isEmpty) return NoteGraph(nodes: const [], edges: const []);
      notes.add(centerId);
      frontier = {centerId};
    }

    // Walk the links and references, both ways.
    final around = <String, List<String>>{};
    for (final e in noteEdges) {
      (around[e.source] ??= []).add(e.target);
      (around[e.target] ??= []).add(e.source);
    }
    for (var step = 0; step < depth && frontier.isNotEmpty; step++) {
      final next = <String>{};
      for (final id in frontier) {
        for (final other in around[id] ?? const <String>[]) {
          if (notes.add(other)) next.add(other);
        }
      }
      frontier = next;
    }
    edges.addAll(
      noteEdges.where(
        (e) => notes.contains(e.source) && notes.contains(e.target),
      ),
    );

    final titles = await _titles(db, notes);
    final nodes = <GraphNode>[
      for (final id in notes)
        if (titles.containsKey(id))
          GraphNode(id: id, label: titles[id]!, kind: GraphNodeKind.note),
    ];
    if (centerTag != null) {
      nodes.insert(
        0,
        GraphNode(id: centerId, label: centerTag, kind: GraphNodeKind.tag),
      );
    } else if (kinds.contains(GraphEdgeKind.tag)) {
      final tagsByNote = await _tagsOf(db, notes);
      final centerTags = tagsByNote[centerId] ?? const <String>{};
      final carriers = <String, List<String>>{};
      tagsByNote.forEach((note, tags) {
        for (final tag in tags) {
          (carriers[tag] ??= []).add(note);
        }
      });
      carriers.forEach((tag, carriedBy) {
        if (!centerTags.contains(tag) && carriedBy.length < 2) return;
        final id = GraphNode.tagId(tag);
        nodes.add(GraphNode(id: id, label: tag, kind: GraphNodeKind.tag));
        for (final note in carriedBy) {
          edges.add(GraphEdge(note, id, GraphEdgeKind.tag));
        }
      });
    }
    // The centre first: the layout holds it in the middle.
    final at = nodes.indexWhere((n) => n.id == centerId);
    if (at > 0) nodes.insert(0, nodes.removeAt(at));

    final kept = {for (final n in nodes) n.id};
    return NoteGraph(
      nodes: nodes,
      edges: [
        for (final e in edges)
          if (kept.contains(e.source) && kept.contains(e.target)) e,
      ],
    );
  }

  /// Every note the [filter] keeps and what joins them (FR-8.2). Above
  /// [sampleSize] nodes, the most linked are kept; [NoteGraph.totalNotes]
  /// still counts all the notes the filter keeps. Template notes are left
  /// out.
  static Future<NoteGraph> global(
    DatabaseExecutor db, {
    GraphFilter filter = const GraphFilter(),
    int sampleSize = GraphService.sampleSize,
  }) async {
    var titles = await _titles(db, null);
    if (filter.tags.isNotEmpty) {
      final tagged = await TagDatabase.noteIdsForTags(db, filter.tags);
      titles = {
        for (final e in titles.entries)
          if (tagged.contains(e.key)) e.key: e.value,
      };
    }
    final since = filter.changedSince;
    if (since != null) {
      final changed = await _lastChanges(db);
      final ms = since.millisecondsSinceEpoch;
      titles = {
        for (final e in titles.entries)
          if ((changed[e.key] ?? 0) >= ms) e.key: e.value,
      };
    }
    final totalNotes = titles.length;

    final edges = [
      for (final e in await _noteEdges(db, filter.kinds))
        if (titles.containsKey(e.source) && titles.containsKey(e.target)) e,
    ];
    final nodes = [
      for (final e in titles.entries)
        GraphNode(id: e.key, label: e.value, kind: GraphNodeKind.note),
    ];
    if (filter.kinds.contains(GraphEdgeKind.tag)) {
      final carriers = <String, List<String>>{};
      (await _tagsOf(db, null)).forEach((note, tags) {
        if (!titles.containsKey(note)) return;
        for (final tag in tags) {
          (carriers[tag] ??= []).add(note);
        }
      });
      carriers.forEach((tag, carriedBy) {
        // A tag on one note joins nothing.
        if (carriedBy.length < 2) return;
        final id = GraphNode.tagId(tag);
        nodes.add(GraphNode(id: id, label: tag, kind: GraphNodeKind.tag));
        for (final note in carriedBy) {
          edges.add(GraphEdge(note, id, GraphEdgeKind.tag));
        }
      });
    }

    var graph = NoteGraph(nodes: nodes, edges: edges, totalNotes: totalNotes);
    if (graph.nodes.length <= sampleSize) return graph;

    // Sampled: the most linked nodes, then by name so that the same notes
    // come back each time.
    final ranked = [...graph.nodes]..sort((a, b) {
      final c = b.degree.compareTo(a.degree);
      if (c != 0) return c;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    final kept = ranked.take(sampleSize).toList();
    final ids = {for (final n in kept) n.id};
    graph = NoteGraph(
      nodes: kept,
      edges: [
        for (final e in edges)
          if (ids.contains(e.source) && ids.contains(e.target)) e,
      ],
      totalNotes: totalNotes,
    );
    return graph;
  }

  /// The links and references between two different notes, one edge per
  /// pair and kind.
  static Future<List<GraphEdge>> _noteEdges(
    DatabaseExecutor db,
    Set<GraphEdgeKind> kinds,
  ) async {
    final edges = <GraphEdge>[];
    if (kinds.contains(GraphEdgeKind.link)) {
      final rows = await db.rawQuery('''
        SELECT sb.parent_id AS s, l.target_note_id AS t, COUNT(*) AS w
        FROM links l
        JOIN block sb ON sb.id = l.source_block_id
        JOIN block nb ON nb.id = sb.parent_id AND nb.type = 'note'
        JOIN block tb ON tb.id = l.target_note_id AND tb.type = 'note'
        WHERE sb.parent_id != l.target_note_id
        GROUP BY sb.parent_id, l.target_note_id
      ''');
      for (final r in rows) {
        edges.add(
          GraphEdge(
            r['s'] as String,
            r['t'] as String,
            GraphEdgeKind.link,
            weight: r['w'] as int,
          ),
        );
      }
    }
    if (kinds.contains(GraphEdgeKind.reference)) {
      final rows = await db.rawQuery('''
        SELECT sb.parent_id AS s, tb.parent_id AS t, COUNT(*) AS w
        FROM block_references r
        JOIN block sb ON sb.id = r.source_block_id
        JOIN block nb ON nb.id = sb.parent_id AND nb.type = 'note'
        JOIN block tb ON tb.id = r.target_block_id
        JOIN block tn ON tn.id = tb.parent_id AND tn.type = 'note'
        WHERE sb.parent_id != tb.parent_id
        GROUP BY sb.parent_id, tb.parent_id
      ''');
      for (final r in rows) {
        edges.add(
          GraphEdge(
            r['s'] as String,
            r['t'] as String,
            GraphEdgeKind.reference,
            weight: r['w'] as int,
          ),
        );
      }
    }
    return edges;
  }

  /// Note titles, of [ids] or (null) of every note outside the templates.
  static Future<Map<String, String>> _titles(
    DatabaseExecutor db,
    Set<String>? ids,
  ) async {
    final out = <String, String>{};
    void read(List<Map<String, Object?>> rows) {
      for (final r in rows) {
        out[r['id'] as String] = (r['title'] as String?) ?? '';
      }
    }

    if (ids == null) {
      read(
        await db.rawQuery('''
          WITH RECURSIVE ${TemplateService.templateTreeSql}
          SELECT b.id AS id, bc.content AS title
          FROM block b
          LEFT JOIN block_content bc ON bc.block_id = b.id
          WHERE b.type = 'note'
            AND b.id NOT IN (SELECT id FROM template_tree)
        '''),
      );
      return out;
    }
    final list = ids.toList();
    const chunk = BlockContentDatabase.maxParameters;
    for (var i = 0; i < list.length; i += chunk) {
      final part = list.sublist(i, (i + chunk).clamp(0, list.length));
      final marks = List.filled(part.length, '?').join(', ');
      read(
        await db.rawQuery('''
          SELECT b.id AS id, bc.content AS title
          FROM block b
          LEFT JOIN block_content bc ON bc.block_id = b.id
          WHERE b.type = 'note' AND b.id IN ($marks)
        ''', part),
      );
    }
    return out;
  }

  /// The tags of each note, of [ids] or (null) of every note.
  static Future<Map<String, Set<String>>> _tagsOf(
    DatabaseExecutor db,
    Set<String>? ids,
  ) async {
    final out = <String, Set<String>>{};
    void read(List<Map<String, Object?>> rows) {
      for (final r in rows) {
        (out[r['note'] as String] ??= {}).add(r['tag'] as String);
      }
    }

    const select = '''
      SELECT DISTINCT b.parent_id AS note, t.tag AS tag
      FROM block_tags t
      JOIN block b ON b.id = t.block_id
      JOIN block nb ON nb.id = b.parent_id AND nb.type = 'note'
    ''';
    if (ids == null) {
      read(await db.rawQuery(select));
      return out;
    }
    final list = ids.toList();
    const chunk = BlockContentDatabase.maxParameters;
    for (var i = 0; i < list.length; i += chunk) {
      final part = list.sublist(i, (i + chunk).clamp(0, list.length));
      final marks = List.filled(part.length, '?').join(', ');
      read(await db.rawQuery('$select WHERE b.parent_id IN ($marks)', part));
    }
    return out;
  }

  /// The last change of each note: its own row, its blocks and their text
  /// (typing changes the blocks, not the note's row).
  static Future<Map<String, int>> _lastChanges(DatabaseExecutor db) async {
    final rows = await db.rawQuery('''
      SELECT n.id AS id,
             MAX(n.updated_at, COALESCE(MAX(MAX(c.updated_at,
                 COALESCE(cc.updated_at, 0))), 0)) AS changed
      FROM block n
      LEFT JOIN block c ON c.parent_id = n.id
      LEFT JOIN block_content cc ON cc.block_id = c.id
      WHERE n.type = 'note'
      GROUP BY n.id
    ''');
    return {
      for (final r in rows) r['id'] as String: (r['changed'] as int?) ?? 0,
    };
  }
}
