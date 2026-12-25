import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/services/template_service.dart';

import 'package:Cephal/services/database/note_tree_sql.dart';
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
}

/// Reads the graph of the notes from the database (FR-8.1, FR-8.2): an edge
/// for each pair of notes joined by `[[links]]` or `((references))` in either
/// direction, and tag nodes joining the notes that carry a tag.
///
/// The walking, counting and sampling happen in SQLite, in temporary tables
/// (`graph_*`), inside one transaction: only what is drawn comes back to
/// Dart. On 50 000 notes and 100 000 links, reading every edge into Dart
/// took seconds.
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
  /// shows the notes that carry it (nested tags too).
  ///
  /// Empty when [centerId] is not a note or a tag.
  static Future<NoteGraph> local(
    Database db,
    String centerId, {
    int depth = 1,
    Set<GraphEdgeKind> kinds = allKinds,
  }) => db.transaction((txn) async {
    try {
      await _prepare(txn);
      final centerTag =
          centerId.startsWith(GraphNode.tagPrefix)
              ? centerId.substring(GraphNode.tagPrefix.length)
              : null;

      if (centerTag != null) {
        await _ownersUp(
          txn,
          "SELECT block_id FROM block_tags WHERE tag = ? OR tag LIKE ? ESCAPE '\\'",
          [centerTag, '${_escapeLike(centerTag)}/%'],
        );
        await txn.rawInsert(
          '''
          INSERT OR IGNORE INTO temp.graph_note
          SELECT o.note FROM block_tags t
          JOIN temp.graph_owner o ON o.block_id = t.block_id
          WHERE t.tag = ? OR t.tag LIKE ? ESCAPE '\\'
          ''',
          [centerTag, '${_escapeLike(centerTag)}/%'],
        );
        await txn.rawInsert(
          '''INSERT INTO temp.graph_edge
             SELECT id, ?, ${GraphEdgeKind.tag.index}, 1 FROM temp.graph_note''',
          [centerId],
        );
        depth -= 1;
      } else {
        final exists = await txn.rawQuery(
          "SELECT 1 FROM block WHERE id = ? AND type = 'note'",
          [centerId],
        );
        if (exists.isEmpty) return NoteGraph(nodes: const [], edges: const []);
        await txn.rawInsert('INSERT INTO temp.graph_note VALUES (?)', [
          centerId,
        ]);
      }
      await txn.execute(
        'INSERT INTO temp.graph_front SELECT id FROM temp.graph_note',
      );
      for (var step = 0; step < depth; step++) {
        if (!await _walk(txn, kinds)) break;
      }
      // The blocks of the last notes reached: where their edges start.
      await _ownersDown(txn, 'SELECT id FROM temp.graph_note');

      await _fillEdges(
        txn,
        centerTag == null ? kinds : ({...kinds}..remove(GraphEdgeKind.tag)),
        alsoTagsOf: centerTag == null ? centerId : null,
      );
      await txn.execute('''
        INSERT OR IGNORE INTO temp.graph_keep
        SELECT id FROM temp.graph_note
        UNION SELECT t FROM temp.graph_edge
        WHERE kind = ${GraphEdgeKind.tag.index}
      ''');
      return await _read(txn, centerId: centerId);
    } finally {
      await _clear(txn);
    }
  });

  /// Every note the [filter] keeps and what joins them (FR-8.2). Above
  /// [sampleSize] nodes, the most linked are kept, then by name;
  /// [NoteGraph.totalNotes] still counts all the notes the filter keeps.
  /// Template notes are left out.
  static Future<NoteGraph> global(
    Database db, {
    GraphFilter filter = const GraphFilter(),
    int sampleSize = GraphService.sampleSize,
  }) => db.transaction((txn) async {
    try {
      await _prepare(txn);
      await _fillOwners(txn);
      final where = StringBuffer();
      final args = <Object?>[];
      for (final tag in filter.tags) {
        final wanted = tag.toLowerCase();
        where.write('''
          AND n.id IN (SELECT o.note FROM block_tags t
                       JOIN temp.graph_owner o ON o.block_id = t.block_id
                       WHERE t.tag = ? OR t.tag LIKE ? ESCAPE '\\')
        ''');
        args.addAll([wanted, '${_escapeLike(wanted)}/%']);
      }
      final since = filter.changedSince;
      // The notes of the blocks changed since then, at any depth (FR-3.28).
      var changed = '';
      if (since != null) {
        // Typing changes the blocks of a note and their text, not the
        // note's own row. Plain scans: no index on the dates, but no
        // per-note subquery either.
        changed =
            ', ${NoteTreeSql.blockNote('SELECT id FROM block WHERE updated_at >= ? UNION SELECT block_id FROM block_content WHERE updated_at >= ?')}';
        where.write('''
          AND (n.updated_at >= ?
            OR n.id IN (SELECT note_id FROM block_note))
        ''');
        final ms = since.millisecondsSinceEpoch;
        args.insertAll(0, [ms, ms]);
        args.add(ms);
      }
      await txn.rawInsert('''
        WITH RECURSIVE ${TemplateService.templateTreeSql}$changed
        INSERT INTO temp.graph_note
        SELECT n.id FROM block n
        WHERE n.type = 'note'
          AND n.id NOT IN (SELECT id FROM template_tree)
          $where
      ''', args);
      final totalNotes =
          Sqflite.firstIntValue(
            await txn.rawQuery('SELECT COUNT(*) FROM temp.graph_note'),
          ) ??
          0;

      await _fillEdges(txn, filter.kinds);
      await txn.execute('''
        INSERT INTO temp.graph_degree
        SELECT id, COUNT(*) FROM (
          SELECT s AS id FROM temp.graph_edge
          UNION ALL SELECT t FROM temp.graph_edge
        ) GROUP BY id
      ''');
      // Sampled: the most linked nodes, then by name, so that the same
      // notes come back each time.
      await txn.rawInsert(
        '''
        WITH nodes(id, label) AS (
          SELECT g.id, COALESCE(bc.content, '')
          FROM temp.graph_note g
          LEFT JOIN block_content bc ON bc.block_id = g.id
          UNION ALL
          SELECT DISTINCT t, substr(t, 5) FROM temp.graph_edge WHERE kind = 2
        )
        INSERT OR IGNORE INTO temp.graph_keep
        SELECT n.id FROM nodes n
        LEFT JOIN temp.graph_degree d ON d.id = n.id
        ORDER BY COALESCE(d.d, 0) DESC, lower(n.label), n.id
        LIMIT ?
        ''',
        [sampleSize],
      );
      return await _read(txn, totalNotes: totalNotes);
    } finally {
      await _clear(txn);
    }
  });

  /// The note of every block a graph edge can start from or point to (link
  /// sources, reference ends, tagged blocks), at any depth (FR-3.28): read
  /// once into `graph_owner(block_id, note)`, so the steps below join a table
  /// instead of walking the tree each time. For the global graph only: the
  /// one of a note reads what is around it ([_ownersDown], [_ownersUp]).
  ///
  /// Most blocks are right under their note: one step for all of them, and
  /// the walk for the others alone.
  static Future<void> _fillOwners(Transaction txn) async {
    await txn.execute('''
      INSERT INTO temp.graph_parent
      SELECT b.id, b.parent_id, p.type
      FROM (SELECT source_block_id AS id FROM links
            UNION SELECT source_block_id FROM block_references
            UNION SELECT target_block_id FROM block_references
            UNION SELECT block_id FROM block_tags) s
      CROSS JOIN block b ON b.id = s.id
      CROSS JOIN block p ON p.id = b.parent_id
      WHERE b.type NOT IN ('note', 'folder')
    ''');
    await txn.execute('''
      INSERT INTO temp.graph_owner
      SELECT block_id, parent FROM temp.graph_parent
      WHERE parent_type = 'note'
    ''');
    await txn.execute('''
      WITH RECURSIVE walk(block_id, at, at_type, depth) AS (
        SELECT block_id, parent, parent_type, 1 FROM temp.graph_parent
        WHERE parent_type NOT IN ('note', 'folder')
        UNION ALL
        SELECT w.block_id, p.parent_id, q.type, w.depth + 1 FROM walk w
        CROSS JOIN block p ON p.id = w.at
        CROSS JOIN block q ON q.id = p.parent_id
        WHERE w.at_type NOT IN ('note', 'folder')
          AND w.depth < ${NoteTreeSql.maxDepth}
      )
      INSERT OR IGNORE INTO temp.graph_owner
      SELECT block_id, at FROM walk WHERE at_type = 'note'
    ''');
  }

  /// Adds every block of the notes [notes] selects to `graph_owner`.
  static Future<void> _ownersDown(Transaction txn, String notes) =>
      txn.execute('''
        WITH RECURSIVE ${NoteTreeSql.blocksOfNotes(notes)}
        INSERT OR IGNORE INTO temp.graph_owner
        SELECT block_id, note_id FROM block_note
      ''');

  /// Adds the blocks [blocks] selects, with their notes, to `graph_owner`.
  static Future<void> _ownersUp(
    Transaction txn,
    String blocks, [
    List<Object?> args = const [],
  ]) => txn.rawInsert('''
        WITH RECURSIVE ${NoteTreeSql.blockNote(blocks)}
        INSERT OR IGNORE INTO temp.graph_owner
        SELECT block_id, note_id FROM block_note
      ''', args);

  static const _tables = [
    'graph_note',
    'graph_front',
    'graph_next',
    'graph_keep',
  ];

  static Future<void> _prepare(Transaction txn) async {
    for (final t in _tables) {
      await txn.execute(
        'CREATE TEMP TABLE IF NOT EXISTS $t (id TEXT PRIMARY KEY)',
      );
    }
    await txn.execute(
      'CREATE TEMP TABLE IF NOT EXISTS graph_tag '
      '(note TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY (note, tag))',
    );
    await txn.execute(
      'CREATE TEMP TABLE IF NOT EXISTS graph_degree '
      '(id TEXT PRIMARY KEY, d INTEGER NOT NULL)',
    );
    await txn.execute('''
      CREATE TEMP TABLE IF NOT EXISTS graph_edge (
        s TEXT NOT NULL, t TEXT NOT NULL, kind INTEGER NOT NULL,
        w INTEGER NOT NULL
      )
    ''');
    await txn.execute(
      'CREATE TEMP TABLE IF NOT EXISTS graph_owner '
      '(block_id TEXT PRIMARY KEY, note TEXT NOT NULL) WITHOUT ROWID',
    );
    await txn.execute(
      'CREATE INDEX IF NOT EXISTS temp.graph_owner_note ON graph_owner(note)',
    );
    await txn.execute(
      'CREATE TEMP TABLE IF NOT EXISTS graph_parent (block_id TEXT PRIMARY KEY, '
      'parent TEXT NOT NULL, parent_type TEXT NOT NULL) WITHOUT ROWID',
    );
    await _clear(txn);
  }

  static Future<void> _clear(Transaction txn) async {
    for (final t in [
      ..._tables,
      'graph_edge',
      'graph_degree',
      'graph_tag',
      'graph_owner',
      'graph_parent',
    ]) {
      await txn.execute('DELETE FROM temp.$t');
    }
  }

  /// One step out from `graph_front`: the notes it links to or is linked
  /// from, by the walked [kinds], that are not in `graph_note` yet. They
  /// join `graph_note` and become the next front. False when there are none.
  static Future<bool> _walk(Transaction txn, Set<GraphEdgeKind> kinds) async {
    await txn.execute('DELETE FROM temp.graph_next');
    await _ownersDown(txn, 'SELECT id FROM temp.graph_front');
    if (kinds.contains(GraphEdgeKind.link)) {
      await _ownersUp(txn, '''
        SELECT l.source_block_id FROM temp.graph_front f
        CROSS JOIN links l ON l.target_note_id = f.id
      ''');
    }
    if (kinds.contains(GraphEdgeKind.reference)) {
      for (final (from, to) in const [
        ('source_block_id', 'target_block_id'),
        ('target_block_id', 'source_block_id'),
      ]) {
        await _ownersUp(txn, '''
          SELECT r.$to FROM temp.graph_front f
          CROSS JOIN temp.graph_owner o ON o.note = f.id
          CROSS JOIN block_references r ON r.$from = o.block_id
        ''');
      }
    }
    final steps = <String>[
      if (kinds.contains(GraphEdgeKind.link)) ...[
        '''SELECT l.target_note_id FROM temp.graph_front f
           CROSS JOIN temp.graph_owner sb ON sb.note = f.id
           CROSS JOIN links l ON l.source_block_id = sb.block_id
           CROSS JOIN block tb ON tb.id = l.target_note_id
           WHERE tb.type = 'note' ''',
        '''SELECT sb.note FROM temp.graph_front f
           CROSS JOIN links l ON l.target_note_id = f.id
           CROSS JOIN temp.graph_owner sb ON sb.block_id = l.source_block_id''',
      ],
      if (kinds.contains(GraphEdgeKind.reference)) ...[
        '''SELECT tb.note FROM temp.graph_front f
           CROSS JOIN temp.graph_owner sb ON sb.note = f.id
           CROSS JOIN block_references r ON r.source_block_id = sb.block_id
           CROSS JOIN temp.graph_owner tb ON tb.block_id = r.target_block_id''',
        '''SELECT sb.note FROM temp.graph_front f
           CROSS JOIN temp.graph_owner tb ON tb.note = f.id
           CROSS JOIN block_references r ON r.target_block_id = tb.block_id
           CROSS JOIN temp.graph_owner sb ON sb.block_id = r.source_block_id''',
      ],
    ];
    for (final sql in steps) {
      await txn.execute('INSERT OR IGNORE INTO temp.graph_next $sql');
    }
    await txn.execute(
      'DELETE FROM temp.graph_next WHERE id IN (SELECT id FROM temp.graph_note)',
    );
    await txn.execute(
      'INSERT INTO temp.graph_note SELECT id FROM temp.graph_next',
    );
    await txn.execute('DELETE FROM temp.graph_front');
    await txn.execute(
      'INSERT INTO temp.graph_front SELECT id FROM temp.graph_next',
    );
    final count = Sqflite.firstIntValue(
      await txn.rawQuery('SELECT COUNT(*) FROM temp.graph_next'),
    );
    return (count ?? 0) > 0;
  }

  /// The edges between the notes of `graph_note`, one per pair and kind, and
  /// the tag edges of the tags two of them carry (or that [alsoTagsOf]
  /// carries).
  static Future<void> _fillEdges(
    Transaction txn,
    Set<GraphEdgeKind> kinds, {
    String? alsoTagsOf,
  }) async {
    if (kinds.contains(GraphEdgeKind.link)) {
      await txn.execute('''
        INSERT INTO temp.graph_edge
        SELECT sb.note, l.target_note_id, ${GraphEdgeKind.link.index},
               COUNT(*)
        FROM temp.graph_note g
        CROSS JOIN temp.graph_owner sb ON sb.note = g.id
        CROSS JOIN links l ON l.source_block_id = sb.block_id
        CROSS JOIN temp.graph_note g2 ON g2.id = l.target_note_id
        WHERE sb.note != l.target_note_id
        GROUP BY sb.note, l.target_note_id
      ''');
    }
    if (kinds.contains(GraphEdgeKind.reference)) {
      await txn.execute('''
        INSERT INTO temp.graph_edge
        SELECT sb.note, tb.note, ${GraphEdgeKind.reference.index},
               COUNT(*)
        FROM temp.graph_note g
        CROSS JOIN temp.graph_owner sb ON sb.note = g.id
        CROSS JOIN block_references r ON r.source_block_id = sb.block_id
        CROSS JOIN temp.graph_owner tb ON tb.block_id = r.target_block_id
        CROSS JOIN temp.graph_note g2 ON g2.id = tb.note
        WHERE sb.note != tb.note
        GROUP BY sb.note, tb.note
      ''');
    }
    if (kinds.contains(GraphEdgeKind.tag)) {
      // Read once into a table: the query below looks at it twice.
      await txn.execute('''
        INSERT OR IGNORE INTO temp.graph_tag
        SELECT b.note, t.tag
        FROM temp.graph_note g
        CROSS JOIN temp.graph_owner b ON b.note = g.id
        CROSS JOIN block_tags t ON t.block_id = b.block_id
      ''');
      // A tag on one note joins nothing, unless it is the centre's.
      await txn.rawInsert(
        '''
        INSERT INTO temp.graph_edge
        SELECT note, '${GraphNode.tagPrefix}' || tag,
               ${GraphEdgeKind.tag.index}, 1
        FROM temp.graph_tag
        WHERE tag IN (SELECT tag FROM temp.graph_tag
                      GROUP BY tag HAVING COUNT(*) >= 2)
           OR tag IN (SELECT tag FROM temp.graph_tag WHERE note = ?)
        ''',
        [alsoTagsOf],
      );
    }
  }

  /// The nodes of `graph_keep` and the edges between them; [centerId] first,
  /// then the most linked.
  static Future<NoteGraph> _read(
    Transaction txn, {
    String? centerId,
    int? totalNotes,
  }) async {
    final nodeRows = await txn.rawQuery('''
      SELECT k.id AS id, bc.content AS label
      FROM temp.graph_keep k
      LEFT JOIN block_content bc ON bc.block_id = k.id
    ''');
    final edgeRows = await txn.rawQuery('''
      SELECT s, t, kind, w FROM temp.graph_edge
      WHERE s IN (SELECT id FROM temp.graph_keep)
        AND t IN (SELECT id FROM temp.graph_keep)
    ''');
    final edges = [
      for (final r in edgeRows)
        GraphEdge(
          r['s'] as String,
          r['t'] as String,
          GraphEdgeKind.values[r['kind'] as int],
          weight: r['w'] as int,
        ),
    ];
    final nodes = [
      for (final r in nodeRows)
        (r['id'] as String).startsWith(GraphNode.tagPrefix)
            ? GraphNode(
              id: r['id'] as String,
              label: (r['id'] as String).substring(GraphNode.tagPrefix.length),
              kind: GraphNodeKind.tag,
            )
            : GraphNode(
              id: r['id'] as String,
              label: (r['label'] as String?) ?? '',
              kind: GraphNodeKind.note,
            ),
    ];
    final graph = NoteGraph(nodes: nodes, edges: edges, totalNotes: totalNotes);
    // The centre first (the layout holds it in the middle), then the most
    // linked: the layout places the first ones inside. The same order each
    // time, whatever SQLite returns.
    graph.nodes.sort((a, b) {
      if (a.id == centerId) return -1;
      if (b.id == centerId) return 1;
      final c = b.degree.compareTo(a.degree);
      if (c != 0) return c;
      final l = a.label.toLowerCase().compareTo(b.label.toLowerCase());
      return l != 0 ? l : a.id.compareTo(b.id);
    });
    return graph;
  }

  static String _escapeLike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}
