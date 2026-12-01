import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/graph/force_layout.dart';
import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/graph/graph_parts.dart';
import 'package:Cephal/graph/global_graph_page.dart';
import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/graph/graph_view.dart';
import 'package:Cephal/graph/local_graph_page.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;
var _order = 0.0;

Future<void> _block(
  String id,
  String type,
  String content, {
  String? parentId,
  int updatedAt = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': _order++,
    'created_at': 1,
    'updated_at': updatedAt,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': updatedAt,
  });
}

/// A note with one paragraph `<id>-p`.
Future<void> _note(String id, {String? parentId, int updatedAt = 1}) async {
  await _block(id, 'note', id, parentId: parentId, updatedAt: updatedAt);
  await _block('$id-p', 'paragraph', 'text of $id', parentId: id);
}

Future<void> _link(String from, String to) => db.insert('links', {
  'id': 'l-$from-$to',
  'source_block_id': '$from-p',
  'target_note_id': to,
  'created_at': 1,
});

Future<void> _reference(String from, String to) => db.insert(
  'block_references',
  {'source_block_id': '$from-p', 'target_block_id': '$to-p'},
);

Future<void> _tag(String note, String tag) =>
    db.insert('block_tags', {'block_id': '$note-p', 'tag': tag});

Set<String> _ids(NoteGraph g) => {for (final n in g.nodes) n.id};

Future<Float32List> _inline(LayoutInput input) async => ForceLayout.run(input);

void main() {
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    // a -> b, c -> a, d -> c, b ((ref)) e; f alone.
    for (final id in ['a', 'b', 'c', 'd', 'e', 'f']) {
      await _note(id);
    }
    await _link('a', 'b');
    await _link('c', 'a');
    await _link('d', 'c');
    await _reference('b', 'e');
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  group('local graph (FR-8.1)', () {
    test('one level: the notes linked to and from, centre first', () async {
      final g = await GraphService.local(db, 'a');
      expect(g.nodes.first.id, 'a');
      expect(_ids(g), {'a', 'b', 'c'});
      expect(g.edges.map((e) => '${e.source}>${e.target}'), {'a>b', 'c>a'});
      expect(g.node('a')!.degree, 2);
      expect(g.sampled, isFalse);
    });

    test('two levels walk links and references both ways', () async {
      final g = await GraphService.local(db, 'a', depth: 2);
      expect(_ids(g), {'a', 'b', 'c', 'd', 'e'});
      final kinds = {
        for (final e in g.edges) '${e.source}>${e.target}': e.kind,
      };
      expect(kinds['b>e'], GraphEdgeKind.reference);
    });

    test('a kind left out is not walked', () async {
      final g = await GraphService.local(
        db,
        'b',
        kinds: {GraphEdgeKind.reference},
      );
      expect(_ids(g), {'b', 'e'});
    });

    test('the centre\'s tags, and tags shared inside the graph', () async {
      await _tag('a', 'solo');
      await _tag('b', 'shared');
      await _tag('c', 'shared');
      await _tag('d', 'far');
      await _tag('c', 'lonely');
      final g = await GraphService.local(db, 'a');
      expect(_ids(g), {
        'a',
        'b',
        'c',
        GraphNode.tagId('solo'),
        GraphNode.tagId('shared'),
      });
      final shared = g.node(GraphNode.tagId('shared'))!;
      expect(shared.isTag, isTrue);
      expect(shared.tag, 'shared');
      expect(shared.degree, 2);

      final noTags = await GraphService.local(
        db,
        'a',
        kinds: {GraphEdgeKind.link},
      );
      expect(noTags.nodes.where((n) => n.isTag), isEmpty);
    });

    test('a tag at the centre shows the notes that carry it', () async {
      await _tag('b', 'topic');
      await _tag('f', 'topic/sub');
      final g = await GraphService.local(db, GraphNode.tagId('topic'));
      expect(g.nodes.first.id, GraphNode.tagId('topic'));
      expect(_ids(g), {GraphNode.tagId('topic'), 'b', 'f'});
      final two = await GraphService.local(
        db,
        GraphNode.tagId('topic'),
        depth: 2,
      );
      expect(_ids(two), containsAll(['a', 'e']));
    });

    test('a missing note gives an empty graph', () async {
      final g = await GraphService.local(db, 'nope');
      expect(g.nodes, isEmpty);
    });

    test('a link inside the note itself is no edge', () async {
      await _link('f', 'f');
      final g = await GraphService.local(db, 'f');
      expect(_ids(g), {'f'});
      expect(g.edges, isEmpty);
    });
  });

  group('global graph (FR-8.2)', () {
    test('every note, template notes left out', () async {
      await _block('tpl', 'folder', 'Templates');
      await BlockPropertyDatabase.setValue(db, 'tpl', 'system', 'templates');
      await _note('t1', parentId: 'tpl');
      final g = await GraphService.global(db);
      expect(_ids(g), {'a', 'b', 'c', 'd', 'e', 'f'});
      expect(g.totalNotes, 6);
      expect(g.sampled, isFalse);
    });

    test('filters: tags, time, kinds', () async {
      await _tag('a', 'x');
      await _tag('b', 'x');
      await _tag('c', 'x/y');
      final tagged = await GraphService.global(
        db,
        filter: const GraphFilter(tags: {'x'}),
      );
      expect(_ids(tagged).where((id) => !id.startsWith('tag:')).toSet(), {
        'a',
        'b',
        'c',
      });
      // Only tags carried by two notes are drawn.
      expect(_ids(tagged), contains(GraphNode.tagId('x')));
      expect(_ids(tagged), isNot(contains(GraphNode.tagId('x/y'))));

      await db.update(
        'block',
        {'updated_at': 5000},
        where: 'id = ?',
        whereArgs: ['d-p'],
      );
      final recent = await GraphService.global(
        db,
        filter: GraphFilter(
          changedSince: DateTime.fromMillisecondsSinceEpoch(4000),
        ),
      );
      expect(_ids(recent), {'d'});

      final refs = await GraphService.global(
        db,
        filter: const GraphFilter(kinds: {GraphEdgeKind.reference}),
      );
      expect(refs.edges.single.kind, GraphEdgeKind.reference);
      expect(refs.nodes.where((n) => n.isTag), isEmpty);
    });

    test('sampled above the limit: the most linked, with the total', () async {
      final g = await GraphService.global(db, sampleSize: 3);
      expect(g.nodes, hasLength(3));
      expect(g.totalNotes, 6);
      expect(g.sampled, isTrue);
      // a, b and c have two edges each (b: a link and a reference), d and
      // e one, f none.
      expect(_ids(g), {'a', 'c', 'b'});
      for (final e in g.edges) {
        expect(_ids(g), containsAll([e.source, e.target]));
      }
    });
  });

  group('layout (FR-8.5)', () {
    LayoutInput input(int n, List<(int, int)> edges, {int? fixed}) =>
        LayoutInput(
          count: n,
          edgesA: Int32List.fromList([for (final e in edges) e.$1]),
          edgesB: Int32List.fromList([for (final e in edges) e.$2]),
          fixed: fixed,
        );

    double dist(Float32List p, int i, int j) => math.sqrt(
      math.pow(p[i * 2] - p[j * 2], 2) +
          math.pow(p[i * 2 + 1] - p[j * 2 + 1], 2),
    );

    test('linked nodes end closer than the others, all finite', () {
      // Two triangles joined by one edge.
      final p = ForceLayout.run(
        input(6, [(0, 1), (1, 2), (2, 0), (3, 4), (4, 5), (5, 3), (2, 3)]),
      );
      expect(p.every((v) => v.isFinite), isTrue);
      expect(dist(p, 0, 1), lessThan(dist(p, 0, 5)));
      expect(dist(p, 3, 4), lessThan(dist(p, 1, 4)));
    });

    test('the same input gives the same layout; the fixed node stays', () {
      final a = ForceLayout.run(input(20, [(0, 1), (0, 2), (2, 3)], fixed: 0));
      final b = ForceLayout.run(input(20, [(0, 1), (0, 2), (2, 3)], fixed: 0));
      expect(a, b);
      expect(a[0], 0);
      expect(a[1], 0);
    });

    test('a known start only settles', () {
      final first = ForceLayout.run(input(10, [(0, 1), (1, 2), (2, 3)]));
      final again = ForceLayout.run(
        LayoutInput(
          count: 10,
          edgesA: Int32List.fromList([0, 1, 2]),
          edgesB: Int32List.fromList([1, 2, 3]),
          start: first,
        ),
      );
      for (var i = 0; i < 10; i++) {
        final moved = math.sqrt(
          math.pow(again[i * 2] - first[i * 2], 2) +
              math.pow(again[i * 2 + 1] - first[i * 2 + 1], 2),
        );
        expect(moved, lessThan(ForceLayout.edgeLength));
      }
    });

    test('nodes started at one place are pushed apart', () {
      final p = ForceLayout.run(
        LayoutInput(
          count: 3,
          edgesA: Int32List(0),
          edgesB: Int32List(0),
          start: Float32List(6),
        ),
      );
      expect(p.every((v) => v.isFinite), isTrue);
      expect(dist(p, 0, 1), greaterThan(1));
    });

    test('the isolate gives what run gives', () async {
      final i = input(30, [(0, 1), (1, 2), (5, 6)]);
      expect(await ForceLayout.compute(i), ForceLayout.run(i));
    });

    test('a re-centred graph starts from the old places, shifted', () {
      final g = NoteGraph(
        nodes: const [
          GraphNode(id: 'b', label: 'b', kind: GraphNodeKind.note),
          GraphNode(id: 'a', label: 'a', kind: GraphNodeKind.note),
          GraphNode(id: 'new', label: 'new', kind: GraphNodeKind.note),
        ],
        edges: const [GraphEdge('a', 'b', GraphEdgeKind.link)],
      );
      final i = layoutInputFor(
        g,
        previous: {'a': Offset.zero, 'b': const Offset(50, 10)},
        fixedId: 'b',
      );
      expect(i.fixed, 0);
      expect(i.start![0], 0);
      expect(i.start![2], -50);
      expect(i.start![3], -10);
      expect(i.start![4].isNaN, isTrue);
    });
  });

  _globalTests();

  group('local graph page (FR-8.3)', () {
    Future<void> pump(
      WidgetTester tester,
      List<String> opened, {
      String center = 'a',
    }) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed:
                          () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder:
                                  (_) => LocalGraphPage(
                                    noteId: center,
                                    layout: _inline,
                                    onOpenNote: (id) async => opened.add(id),
                                  ),
                            ),
                          ),
                      child: const Text('go'),
                    ),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await _settle(tester);
    }

    Future<void> tapNode(WidgetTester tester, String id) async {
      final state = tester.state<GraphViewState>(find.byType(GraphView));
      final at = state.screenPositionOf(id)!;
      final box = tester.getTopLeft(find.byType(GraphView));
      await tester.tapAt(box + at);
      await _settle(tester);
    }

    testWidgets('select, centre, go back, open', (tester) async {
      final opened = <String>[];
      await pump(tester, opened);
      expect(find.byType(GraphView), findsOneWidget);
      expect(find.text('a'), findsWidgets);

      await tapNode(tester, 'b');
      expect(find.byKey(const ValueKey('graph-selection')), findsOneWidget);
      expect(find.text('1 connection'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('graph-centre')));
      await _settle(tester);
      // b at the centre: its reference to e shows.
      final view = tester.widget<GraphView>(find.byType(GraphView));
      expect(view.centerId, 'b');
      expect(_ids(view.graph), {'a', 'b', 'e'});

      // Back: the previous centre, not the page.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(tester.widget<GraphView>(find.byType(GraphView)).centerId, 'a');

      await tapNode(tester, 'c');
      await tester.tap(find.byKey(const ValueKey('graph-open')));
      await _settle(tester);
      expect(opened, ['c']);
      // Opening closed the graph.
      expect(find.byType(GraphView), findsNothing);
    });

    testWidgets('depth and kinds reload the graph', (tester) async {
      await pump(tester, []);
      await tester.tap(find.text('2 levels'));
      await _settle(tester);
      expect(_ids(tester.widget<GraphView>(find.byType(GraphView)).graph), {
        'a',
        'b',
        'c',
        'd',
        'e',
      });
      await tester.tap(find.byKey(const ValueKey('graph-kind-reference')));
      await _settle(tester);
      expect(_ids(tester.widget<GraphView>(find.byType(GraphView)).graph), {
        'a',
        'b',
        'c',
        'd',
      });
    });

    testWidgets('a note with no link says how to make one', (tester) async {
      await pump(tester, [], center: 'f');
      expect(find.textContaining('No links yet'), findsOneWidget);
    });
  });
}

void _globalTests() {
  group('global graph page (FR-8.2)', () {
    Future<void> pump(
      WidgetTester tester,
      List<String> opened, {
      int sampleSize = GraphService.sampleSize,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GlobalGraphPage(
            layout: _inline,
            sampleSize: sampleSize,
            now: () => DateTime.fromMillisecondsSinceEpoch(10 * 86400000),
            onOpenNote: (context, id) async => opened.add(id),
          ),
        ),
      );
      await _settle(tester);
    }

    NoteGraph shown(WidgetTester tester) =>
        tester.widget<GraphView>(find.byType(GraphView)).graph;

    Future<void> tapNode(WidgetTester tester, String id) async {
      final state = tester.state<GraphViewState>(find.byType(GraphView));
      final at = state.screenPositionOf(id)!;
      await tester.tapAt(tester.getTopLeft(find.byType(GraphView)) + at);
      await _settle(tester);
    }

    testWidgets('every note, open one, see its neighbours', (tester) async {
      final opened = <String>[];
      await pump(tester, opened);
      expect(find.text('6 notes'), findsOneWidget);
      expect(_ids(shown(tester)), {'a', 'b', 'c', 'd', 'e', 'f'});

      await tapNode(tester, 'a');
      await tester.tap(find.byKey(const ValueKey('graph-open')));
      await _settle(tester);
      expect(opened, ['a']);
      // The global graph stays below the note.
      expect(find.byType(GlobalGraphPage), findsOneWidget);

      await tapNode(tester, 'a');
      await tester.tap(find.byKey(const ValueKey('graph-neighbours')));
      await _settle(tester);
      expect(find.byType(LocalGraphPage), findsOneWidget);
      expect(
        _ids(tester.widget<GraphView>(find.byType(GraphView).last).graph),
        {'a', 'b', 'c'},
      );
    });

    testWidgets('sampled: says how many out of how many', (tester) async {
      await pump(tester, [], sampleSize: 3);
      expect(shown(tester).nodes, hasLength(3));
      expect(find.text('The 3 most linked notes out of 6'), findsOneWidget);
    });

    testWidgets('time range and tags filter the notes', (tester) async {
      await tester.runAsync(() async {
        await db.update(
          'block',
          {'updated_at': 9 * 86400000},
          where: 'id IN (?, ?)',
          whereArgs: ['a-p', 'b-p'],
        );
        await _tag('a', 'x');
        await _tag('c', 'x');
      });
      await pump(tester, []);
      await tester.tap(find.byKey(const ValueKey('graph-time')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-time-week')));
      await _settle(tester);
      expect(_ids(shown(tester)), {'a', 'b'});
      expect(find.text('2 notes'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('graph-time')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-time-any')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-tags')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-tag-x')));
      await tester.tap(find.byKey(const ValueKey('graph-tags-apply')));
      await _settle(tester);
      expect(_ids(shown(tester)), {'a', 'c', GraphNode.tagId('x')});

      // With the week too: c is older; a tag on one note joins nothing.
      await tester.tap(find.byKey(const ValueKey('graph-time')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-time-week')));
      await _settle(tester);
      expect(_ids(shown(tester)), {'a'});

      // Nothing left: says so, and the filters can be cleared.
      await tester.runAsync(() => _tag('f', 'z'));
      await tester.tap(find.byKey(const ValueKey('graph-tags')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('graph-tag-z')));
      await tester.tap(find.byKey(const ValueKey('graph-tags-apply')));
      await _settle(tester);
      expect(find.text('No note matches these filters.'), findsOneWidget);
      await tester.tap(find.text('Clear the filters'));
      await _settle(tester);
      expect(find.text('6 notes'), findsOneWidget);
    });
  });
}

/// The database and the layout run outside the fake clock.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    // The spinner turns while loading: pumpAndSettle would never end.
    await tester.pump(const Duration(milliseconds: 100));
  }
}
