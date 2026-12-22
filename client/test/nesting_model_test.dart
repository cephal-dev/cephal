import 'dart:math';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/graph/graph_model.dart';
import 'package:Cephal/graph/graph_service.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/search_index.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/export/markdown_files.dart';
import 'package:Cephal/services/export/workspace_snapshot.dart';
import 'package:Cephal/services/note_sections.dart';
import 'package:Cephal/services/note_versions.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Step 1 of the nesting design (`docs/NESTING_DESIGN.md`, FR-3.28): a
/// nested block's `parent_id` is the block above it, and every query still
/// finds its note.
late Database db;

Future<void> _block(
  String id,
  String type,
  String content, {
  String? parent,
  double order = 0,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parent,
    'type': type,
    'order': order,
    'created_at': 1,
    'updated_at': 1,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': 1,
    'updated_at': 1,
  });
  await SearchIndex.set(db, id, content);
}

/// Note "Plan" (`n`):
/// ```
/// t  Plan                      (title)
/// p  Steps
///    c  zeppelin crew #crew [[Other]]
///       g  grandchild Other ((o-p))
///    d  [ ] book the hangar
/// q  Last
/// ```
/// and note "Other" (`o`) with one paragraph `o-p`.
Future<void> _workspace() async {
  await _block('n', 'note', 'Plan');
  await _block('t', 'heading1', 'Plan', parent: 'n', order: 0);
  await _block('p', 'paragraph', 'Steps', parent: 'n', order: 1);
  await _block(
    'c',
    'paragraph',
    'zeppelin crew #crew [[Other]]',
    parent: 'p',
    order: 0,
  );
  await _block(
    'g',
    'paragraph',
    'grandchild Other ((o-p))',
    parent: 'c',
    order: 0,
  );
  await _block('d', 'todoItem', 'book the hangar', parent: 'p', order: 1);
  await _block('q', 'paragraph', 'Last mentions Other', parent: 'n', order: 2);
  await _block('o', 'note', 'Other');
  await _block('o-t', 'heading1', 'Other', parent: 'o', order: 0);
  await _block('o-p', 'paragraph', 'other text', parent: 'o', order: 1);
  await TagDatabase.syncTags(db, {
    'c': ['crew'],
  });
  await LinkDatabase.resyncLinks(db, 'c', 'zeppelin crew #crew [[Other]]');
  await BlockReferenceDatabase.syncRefs(db, {
    'g': ['o-p'],
  });
}

BlockNode _node(String id, String? parent, double order) {
  final now = DateTime(2026);
  return BlockNode(
    id: id,
    parentId: parent,
    type: BlockType.paragraph,
    order: order,
    blockContent: BlockContent(
      id: 'c-$id',
      blockId: id,
      content: id,
      createdAt: now,
      updatedAt: now,
    ),
    children: null,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('NoteTree', () {
    test('document order, depths and subtrees', () {
      final tree = NoteTree.of('n', [
        _node('q', 'n', 2),
        _node('g', 'c', 0),
        _node('c', 'p', 0),
        _node('t', 'n', 0),
        _node('d', 'p', 1),
        _node('p', 'n', 1),
      ]);
      expect(tree.ordered.map((b) => b.id), ['t', 'p', 'c', 'g', 'd', 'q']);
      expect(['t', 'p', 'c', 'g', 'd', 'q'].map(tree.depthOf), [
        0,
        0,
        1,
        2,
        1,
        0,
      ]);
      expect(tree.subtreeOf('p').map((b) => b.id), ['p', 'c', 'g', 'd']);
      expect(tree.childrenOf('n').map((b) => b.id), ['t', 'p', 'q']);
    });

    test('a missing parent is top level, a cycle is kept, none is lost', () {
      final tree = NoteTree.of('n', [
        _node('t', 'n', 0),
        _node('a', 'gone', 1),
        _node('x', 'y', 0),
        _node('y', 'x', 0),
      ]);
      expect(tree.ordered.map((b) => b.id).toSet(), {'t', 'a', 'x', 'y'});
      expect(tree.depthOf('a'), 0);
    });

    test('random trees: every block once, each after its parent', () {
      final random = Random(7);
      for (var round = 0; round < 200; round++) {
        final nodes = <BlockNode>[];
        for (var i = 0; i < 1 + random.nextInt(30); i++) {
          final parent =
              nodes.isEmpty || random.nextBool()
                  ? 'n'
                  : nodes[random.nextInt(nodes.length)].id;
          nodes.add(_node('b$i', parent, random.nextInt(5).toDouble()));
        }
        nodes.shuffle(random);
        final ordered = NoteTree.documentOrder(
          'n',
          nodes,
          id: (b) => b.id,
          parent: (b) => b.parentId,
        );
        expect(ordered.length, nodes.length);
        final at = {for (var i = 0; i < ordered.length; i++) ordered[i].id: i};
        for (final b in nodes) {
          if (b.parentId != 'n') expect(at[b.parentId]! < at[b.id]!, isTrue);
        }
      }
    });
  });

  group('queries', () {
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
      await _workspace();
    });

    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    test('a note loads every block, in document order', () async {
      final blocks = await BlockDatabase.instance.getBlocksByNoteId('n');
      expect(blocks.map((b) => b.id), ['t', 'p', 'c', 'g', 'd', 'q']);
      expect(blocks.firstWhere((b) => b.id == 'g').parentId, 'c');
      expect(await BlockDatabase.noteIdOf(db, 'g'), 'n');
      expect(await BlockDatabase.noteIdOf(db, 'n'), 'n');
      final sections = await NoteSections.blocksOf(db, 'n');
      expect(sections.map((s) => s.id), ['t', 'p', 'c', 'g', 'd', 'q']);
    });

    test('search finds a nested block with its note', () async {
      final found = await BlockContentDatabase.instance.searchBlocks(
        'zeppelin',
      );
      expect(found.map((r) => (r.blockId, r.noteId, r.noteTitle)), [
        ('c', 'n', 'Plan'),
      ]);
      final filtered = await BlockContentDatabase.instance.searchBlocks(
        'grandchild',
        noteIds: {'n'},
      );
      expect(filtered.single.blockId, 'g');
    });

    test('tags of a nested block count for its note', () async {
      expect(await TagDatabase.noteIdsForTags(db, ['crew']), {'n'});
      final tagged = await TagDatabase.blocksForTag(db, 'crew');
      expect(tagged.map((t) => (t.blockId, t.noteId)), [('c', 'n')]);
      final usage = (await TagDatabase.allTags(db)).single;
      expect((usage.tag, usage.noteCount), ('crew', 1));
    });

    test('backlinks, mentions and references from nested blocks', () async {
      final backlinks = await LinkDatabase.backlinksFor(db, 'o');
      expect(backlinks.map((b) => (b.sourceBlockId, b.sourceNoteId)), [
        ('c', 'n'),
      ]);
      // `g` is the first child of `c`: it is not a title. (`c` links to
      // Other already: not a mention.)
      final mentions = await LinkDatabase.mentionsFor(db, 'o', 'Other');
      expect(mentions.map((m) => m.sourceBlockId).toSet(), {'g', 'q'});
      final looked = await BlockReferenceDatabase.lookupIn(db, 'g');
      expect(looked?.noteId, 'n');
      final refs = await BlockReferenceDatabase.instance.referencesTo('o-p');
      expect(refs.map((r) => (r.sourceBlockId, r.sourceNoteId)), [('g', 'n')]);
      final referenceable = await BlockReferenceDatabase.instance
          .searchReferenceable('zeppelin');
      expect(referenceable.map((r) => r.blockId), ['c']);
    });

    test('a sub-task is listed under its parent task', () async {
      await _block('d2', 'todoItem', 'rent a truck', parent: 'd', order: 0);
      final tasks = (await TaskService.instance.load()).single.tasks;
      expect(tasks.map((t) => (t.blockId, t.depth)), [('d', 0), ('d2', 1)]);
      // Its parent checked (and so not listed): it stands alone.
      await db.update('block', {'type': 'todoDone'}, where: "id = 'd'");
      final open = (await TaskService.instance.load()).single.tasks;
      expect(open.map((t) => (t.blockId, t.depth)), [('d2', 0)]);
    });

    test('a reference shows its block\'s children', () async {
      final found = await BlockReferenceDatabase.instance.childrenOf('p');
      expect(found.children, [
        'zeppelin crew #crew [[Other]]',
        'book the hangar',
      ]);
      expect(found.deeper, 1);
      final none = await BlockReferenceDatabase.instance.childrenOf('q');
      expect(none.children, isEmpty);
    });

    test('a nested to-do is a task of its note', () async {
      final groups = await TaskService.instance.load();
      expect(groups.single.noteId, 'n');
      expect(groups.single.tasks.map((t) => t.blockId), ['d']);
      await TaskService.instance.setDone('d', true);
      expect(
        (await db.query('block', where: "id = 'd'")).single['type'],
        'todoDone',
      );
    });

    test('the graph joins the notes of nested blocks', () async {
      final graph = await GraphService.local(db, 'o');
      expect(
        graph.edges.any(
          (e) =>
              e.kind == GraphEdgeKind.link &&
              e.source == 'n' &&
              e.target == 'o',
        ),
        isTrue,
      );
      expect(
        graph.edges.any(
          (e) =>
              e.kind == GraphEdgeKind.reference &&
              e.source == 'n' &&
              e.target == 'o',
        ),
        isTrue,
      );
    });

    test('a version keeps the tree and a restore puts it back', () async {
      await NoteVersions.instance.snapshotIfDue(db, 'n', force: true);
      await db.update('block', {
        'parent_id': 'n',
        'order': 5,
      }, where: "id = 'g'");
      final version = (await NoteVersions.instance.list('n')).single;
      await NoteVersions.instance.restore(version.id);
      final g = (await db.query('block', where: "id = 'g'")).single;
      expect(g['parent_id'], 'c');
    });

    test('a template keeps its nesting', () async {
      final folder = await TemplateService.instance.ensureFolder();
      await db.update('block', {'parent_id': folder}, where: "id = 'n'");
      final copy = await TemplateService.instance.createNote('n');
      final blocks = await BlockDatabase.instance.getBlocksByNoteId(copy);
      final byText = <String, Block>{};
      for (final b in blocks) {
        final c = await BlockContentDatabase.instance.selectBlockContent(b.id);
        byText[c.content ?? ''] = b;
      }
      expect(
        byText['grandchild Other ((o-p))']!.parentId,
        byText['zeppelin crew #crew [[Other]]']!.id,
      );
      expect(byText['Steps']!.parentId, copy);
    });

    test('moving a block takes everything under it', () async {
      final result = await RefactoringService.instance.moveBlocks(['p'], 'o');
      expect(
        (await BlockDatabase.instance.getBlocksByNoteId('o')).map((b) => b.id),
        ['o-t', 'o-p', 'p', 'c', 'g', 'd'],
      );
      await result.undo();
      expect(
        (await BlockDatabase.instance.getBlocksByNoteId('n')).map((b) => b.id),
        ['t', 'p', 'c', 'g', 'd', 'q'],
      );
      // A nested block alone, and one with its ancestor (moves inside it).
      await RefactoringService.instance.moveBlocks(['c', 'g'], 'o');
      final moved = await BlockDatabase.instance.getBlocksByNoteId('o');
      expect(moved.map((b) => b.id), ['o-t', 'o-p', 'c', 'g']);
      expect(moved.firstWhere((b) => b.id == 'g').parentId, 'c');
    });

    test('the Markdown export keeps nested blocks', () async {
      final snapshot = await WorkspaceSnapshot.read(db);
      final text = MarkdownFiles.note(snapshot, snapshot.byId['n']!);
      for (final line in ['Steps', 'zeppelin crew', 'grandchild', 'hangar']) {
        expect(text, contains(line));
      }
    });

    testWidgets('saving a note keeps the parents of its blocks', (
      tester,
    ) async {
      late BlockNode note;
      await tester.runAsync(() async {
        final rows = await BlockDatabase.instance.getBlocksByNoteId('n');
        note = BlockNode(
          id: 'n',
          parentId: null,
          type: BlockType.note,
          order: 0,
          blockContent: await BlockContentDatabase.instance.selectBlockContent(
            'n',
          ),
          children: [
            for (final b in rows)
              BlockNode.fromBlockAndContent(
                b,
                await BlockContentDatabase.instance.selectBlockContent(b.id),
              ),
          ],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Editor(node: note),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.enterText(
        find.text('grandchild Other ((o-p))'),
        'grandchild 2',
      );
      await tester.pump();
      // The autosave runs 2 s after the last keystroke.
      await tester.pump(const Duration(seconds: 3));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.runAsync(() async {
        final parents = {
          for (final r in await db.query(
            'block',
            where: "parent_id IS NOT NULL",
          ))
            r['id']: r['parent_id'],
        };
        expect(parents['g'], 'c');
        expect(parents['c'], 'p');
        // A to-do is held by its list, under the same parent (FR-3.32).
        expect(parents[parents['d']], 'p');
        expect(parents['q'], 'n');
        final g = await BlockContentDatabase.instance.selectBlockContent('g');
        expect(g.content, 'grandchild 2');
      });
    });
  });
}
