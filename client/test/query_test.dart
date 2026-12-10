import 'package:Cephal/query/query_engine.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

/// 2026-12-04 at noon: the "now" of every test.
final now = DateTime(2026, 12, 4, 12);

int _at(int month, int day) =>
    DateTime(2026, month, day, 10).millisecondsSinceEpoch;

Future<void> _row(
  String id,
  String type,
  String content, {
  String? parentId,
  double order = 1,
  int? created,
  int? updated,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': order,
    'created_at': created ?? _at(11, 1),
    'updated_at': updated ?? created ?? _at(11, 1),
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': created ?? _at(11, 1),
    'updated_at': updated ?? created ?? _at(11, 1),
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content, id],
  );
}

/// A note with its title block and (type, text) blocks; [created] and
/// [updated] date all of them.
Future<void> _note(
  String id,
  String title,
  List<(String, String)> blocks, {
  String? folder,
  int? created,
  int? updated,
}) async {
  await _row(
    id,
    'note',
    title,
    parentId: folder,
    created: created,
    updated: created,
  );
  await _row(
    '$id-t',
    'heading1',
    title,
    parentId: id,
    order: 0,
    created: created,
    updated: created,
  );
  for (var i = 0; i < blocks.length; i++) {
    await _row(
      '$id-${i + 1}',
      blocks[i].$1,
      blocks[i].$2,
      parentId: id,
      order: i + 1.0,
      created: created,
      updated: updated ?? created,
    );
  }
}

Future<void> _tag(String block, String tag) =>
    db.insert('block_tags', {'block_id': block, 'tag': tag});

Future<void> _prop(String id, String key, String value) =>
    BlockPropertyDatabase.setValue(db, id, key, value);

Future<QueryResult> _run(String text, {String? own}) => QueryEngine(
  db,
  now: () => now,
).run(ParsedQuery.parse(text), ownNoteId: own);

Future<List<String>> _titles(String text, {String? own}) async => [
  for (final h in (await _run(text, own: own)).hits) h.noteTitle,
];

Future<List<String>> _texts(String text) async => [
  for (final h in (await _run(text)).hits)
    switch (h) {
      TaskHit(:final label) => label,
      BlockHit(text: final t) => t,
      NoteHit() => h.noteTitle,
    },
];

QueryError? _error(String text) => ParsedQuery.tryParse(text).$2;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('syntax', () {
    test('terms, exclusion, OR and parentheses', () {
      final q = ParsedQuery.parse(
        '(#book OR #article) -#archive status:"in progress" draft',
      );
      expect(q.kind, QueryKind.notes);
      final all = q.filter as AllOf;
      expect(all.parts, hasLength(4));
      final or = all.parts[0] as AnyOf;
      expect(
        [for (final p in or.parts) (p as TagTerm).tag],
        ['book', 'article'],
      );
      expect(((all.parts[1] as NoneOf).part as TagTerm).tag, 'archive');
      final property = all.parts[2] as PropertyTerm;
      expect(property.key, 'status');
      expect((property.test as Contains).text, 'in progress');
      expect((all.parts[3] as WordTerm).word, 'draft');
    });

    test('OR binds tighter than the spaces, as in Gmail', () {
      final q = ParsedQuery.parse('#idea OR #question -#archive');
      final all = q.filter as AllOf;
      expect(all.parts.first, isA<AnyOf>());
      expect(all.parts.last, isA<NoneOf>());
    });

    test('a lower-case or is a word, a quoted phrase is one term', () {
      final q = ParsedQuery.parse('tea or "green tea"');
      final all = q.filter as AllOf;
      expect((all.parts[1] as WordTerm).word, 'or');
      expect((all.parts[2] as PhraseTerm).phrase, 'green tea');
    });

    test('comparisons and ranges, as GitHub writes them', () {
      final pages = ParsedQuery.parse('pages:>300').filter as PropertyTerm;
      expect((pages.test as Compare).op, CompareOp.gt);
      expect(pages.test.matches('320'), isTrue);
      expect(pages.test.matches('300'), isFalse);
      expect(pages.test.matches('99'), isFalse);

      final date =
          ParsedQuery.parse('date:2026-12-01..*').filter as PropertyTerm;
      expect(date.test.matches('2026-12-24'), isTrue);
      expect(date.test.matches('2026-12-24 14:30'), isTrue);
      expect(date.test.matches('2026-11-30'), isFalse);

      final created =
          ParsedQuery.parse('created:>=2026-11-01').filter as DateTerm;
      expect(created.field, DateField.created);
      expect(created.test, isA<DayCompare>());

      final relative = ParsedQuery.parse('modified:7d').filter as DateTerm;
      expect((relative.test as LastDays).days, 7);
      expect(
        relative.test.matches(const QueryDay(2026, 11, 28), now: now),
        isTrue,
      );
      expect(
        relative.test.matches(const QueryDay(2026, 11, 27), now: now),
        isFalse,
      );
    });

    test('options: sort as on GitHub, limit', () {
      final q = ParsedQuery.parse('#x sort:created sort:title-desc limit:5');
      expect(q.sort, const [
        SortKey(SortField.created, descending: true),
        SortKey(SortField.title, descending: true),
      ]);
      expect(q.limit, 5);
      expect(q.filter, isA<TagTerm>());
      expect(ParsedQuery.parse('sort:title').filter, isA<Everything>());
    });

    test('is: and due: choose what is listed', () {
      expect(ParsedQuery.parse('is:task').kind, QueryKind.tasks);
      expect(ParsedQuery.parse('is:open #x').kind, QueryKind.tasks);
      expect(ParsedQuery.parse('due:today').kind, QueryKind.tasks);
      expect(ParsedQuery.parse('is:block #idea').kind, QueryKind.blocks);
      expect(
        (ParsedQuery.parse('-is:done').filter as NoneOf).part,
        isA<StateTerm>(),
      );
    });

    test('a URL is a word, not a property', () {
      expect(ParsedQuery.parse('https://example.com').filter, isA<WordTerm>());
    });

    test('what is wrong is said', () {
      expect(_error('')!.kind, QueryErrorKind.empty);
      expect(_error('"open')!.kind, QueryErrorKind.unclosedQuote);
      expect(_error('(#a OR #b')!.kind, QueryErrorKind.unbalancedParentheses);
      expect(_error('#a)')!.kind, QueryErrorKind.unbalancedParentheses);
      expect(_error('()')!.kind, QueryErrorKind.emptyGroup);
      expect(_error('#a OR')!.kind, QueryErrorKind.danglingOr);
      expect(_error('OR #a')!.kind, QueryErrorKind.danglingOr);
      expect(
        _error('is:nothing'),
        const QueryError(QueryErrorKind.unknownIs, 'is:nothing'),
      );
      expect(_error('created:yesterday')!.kind, QueryErrorKind.badDate);
      expect(_error('created:2026-02-30')!.kind, QueryErrorKind.badDate);
      expect(_error('due:soon')!.kind, QueryErrorKind.badDue);
      expect(_error('pages:>')!.kind, QueryErrorKind.badComparison);
      expect(_error('sort:size')!.kind, QueryErrorKind.badSort);
      expect(_error('sort:due')!.kind, QueryErrorKind.sortNeedsTasks);
      expect(_error('limit:0')!.kind, QueryErrorKind.badLimit);
      expect(_error('view:table')!.kind, QueryErrorKind.badView);
      expect(_error('view:board')!.kind, QueryErrorKind.boardNeedsGroup);
      expect(_error('(#a sort:title)')!.kind, QueryErrorKind.optionPlacement);
      expect(_error('-sort:title')!.kind, QueryErrorKind.optionPlacement);
      expect(_error('#a OR limit:3')!.kind, QueryErrorKind.optionPlacement);
      expect(_error('-is:task')!.kind, QueryErrorKind.negatedKind);
      expect(_error('is:block is:open')!.kind, QueryErrorKind.mixedKinds);
      expect(_error('is:block -#a')!.kind, QueryErrorKind.blockNeedsTerm);
      expect(
        _error('is:block status:done')!.kind,
        QueryErrorKind.blockNeedsTerm,
      );
    });
  });

  group('engine', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: BlockDatabase.schemaVersion,
          onCreate: BlockDatabase.onCreate,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      BlockDatabase.useDatabaseForTesting(db);
    });

    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    test('words, tags, exclusion and OR on notes', () async {
      await _note('a', 'Alpha', [('paragraph', 'about green tea #drink')]);
      await _tag('a-1', 'drink');
      await _note('b', 'Beta', [('paragraph', 'black coffee #drink')]);
      await _tag('b-1', 'drink');
      await _note('c', 'Gamma', [('paragraph', 'tea time #archive')]);
      await _tag('c-1', 'archive');

      expect(await _titles('tea sort:title'), ['Alpha', 'Gamma']);
      expect(await _titles('#drink sort:title'), ['Alpha', 'Beta']);
      expect(await _titles('tea -#archive'), ['Alpha']);
      expect(await _titles('coffee OR #archive sort:title'), ['Beta', 'Gamma']);
      expect(await _titles('"green tea"'), ['Alpha']);
      expect(await _titles('"tea green"'), isEmpty);
      expect(await _titles('-#drink'), ['Gamma']);
    });

    test('nested tags match their parent', () async {
      await _note('a', 'Alpha', [('paragraph', '#project/cephal')]);
      await _tag('a-1', 'project/cephal');
      expect(await _titles('#project'), ['Alpha']);
    });

    test('properties: contains, has, comparisons, ranges', () async {
      await _note('a', 'Short', []);
      await _prop('a', 'pages', '120');
      await _prop('a', 'status', 'In progress');
      await _note('b', 'Long', []);
      await _prop('b', 'pages', '450');
      await _prop('b', 'date', '2026-12-24');
      await _note('c', 'None', []);

      expect(await _titles('status:progress'), ['Short']);
      expect(await _titles('pages: sort:title'), ['Long', 'Short']);
      expect(await _titles('-pages:'), ['None']);
      expect(await _titles('pages:>300'), ['Long']);
      expect(await _titles('pages:100..200'), ['Short']);
      expect(await _titles('date:>=2026-12-01'), ['Long']);
      // The keys the app sets are not the user's.
      await _prop('c', 'pinned', '1');
      expect(await _titles('pinned:'), isEmpty);
    });

    test('in: a folder and its sub-folders', () async {
      await _row('f', 'folder', 'Projects');
      await _row('g', 'folder', 'Old', parentId: 'f');
      await _row('h', 'folder', 'Elsewhere');
      await _note('a', 'Top', [], folder: 'f');
      await _note('b', 'Deep', [], folder: 'g');
      await _note('c', 'Out', [], folder: 'h');
      await _note('d', 'Root', []);
      expect(await _titles('in:projects sort:title'), ['Deep', 'Top']);
      expect(await _titles('in:"Old"'), ['Deep']);
      expect(await _titles('-in:Projects sort:title'), ['Out', 'Root']);
      expect(await _titles('in:root'), ['Root']);
      expect(await _titles('-in:Root sort:title'), ['Deep', 'Out', 'Top']);
      // In quotes, a folder of that name.
      expect(await _titles('in:"root"'), isEmpty);
      await _row('r', 'folder', 'Root');
      await _note('e', 'Inside', [], folder: 'r');
      expect(await _titles('in:"root"'), ['Inside']);
      expect(await _titles('in:root'), ['Root']);
    });

    test('created and modified, the latest block counting', () async {
      await _note('a', 'Old', [('paragraph', 'x')], created: _at(10, 1));
      await _note(
        'b',
        'Touched',
        [('paragraph', 'y')],
        created: _at(10, 1),
        updated: _at(12, 2),
      );
      await _note('c', 'New', [('paragraph', 'z')], created: _at(12, 1));

      expect(await _titles('created:>2026-11-01'), ['New']);
      expect(await _titles('created:2026-10-01 sort:title'), [
        'Old',
        'Touched',
      ]);
      expect(await _titles('modified:7d sort:title'), ['New', 'Touched']);
      // Most recently modified first by default.
      expect(await _titles('sort:modified'), ['Touched', 'New', 'Old']);
      final hit = (await _run('Touched')).hits.single as NoteHit;
      expect(hit.modified, DateTime.fromMillisecondsSinceEpoch(_at(12, 2)));
    });

    test('tasks: state, due dates, ordered by due date', () async {
      await _note('a', 'Work', [
        ('todoItem', 'late report @2026-12-01'),
        ('todoItem', 'call today @2026-12-04'),
        ('todoItem', 'next week @2026-12-09'),
        ('todoItem', 'someday'),
        ('todoDone', 'done already @2026-11-20'),
        ('paragraph', 'not a task @2026-12-04'),
      ]);

      expect(await _texts('is:open'), [
        'late report',
        'call today',
        'next week',
        'someday',
      ]);
      expect(await _texts('is:done'), ['done already']);
      expect(await _texts('due:overdue'), ['late report']);
      expect(await _texts('due:today'), ['call today']);
      expect(await _texts('due:week'), ['call today', 'next week']);
      expect(await _texts('due:none'), ['someday']);
      expect(await _texts('due:<2026-12-04 is:open'), ['late report']);
      expect(await _texts('due:2026-12-02..2026-12-31'), [
        'call today',
        'next week',
      ]);
      // Done items come after open ones.
      expect((await _texts('is:task')).last, 'done already');
      expect(await _texts('is:open sort:due-desc limit:2'), [
        'next week',
        'call today',
      ]);
      expect((await _run('is:open limit:2')).total, 4);
    });

    test(
      'a tag holds for what is nested under it and for the note title',
      () async {
        await _note('a', 'Plan #project', [('todoItem', 'first')]);
        await _tag('a-t', 'project');
        await _note('b', 'Misc', [
          ('listItem', 'errands #home'),
          ('paragraph', 'other'),
        ]);
        await _tag('b-1', 'home');
        await _row('b-1-1', 'todoItem', 'buy milk', parentId: 'b-1');
        await _row('b-3', 'todoItem', 'unrelated', parentId: 'b', order: 3);

        expect(await _texts('is:task #project'), ['first']);
        expect(await _texts('is:task #home'), ['buy milk']);
        expect(await _texts('is:task -#home -#project'), ['unrelated']);
      },
    );

    test(
      'blocks: the matching blocks with their note, never titles or queries',
      () async {
        await _note('a', 'Ideas #idea', [
          ('paragraph', 'fly #idea'),
          ('paragraph', 'swim'),
          ('query', '#idea is:block'),
        ]);
        await _tag('a-t', 'idea');
        await _tag('a-1', 'idea');
        await _note('b', 'Other', [('paragraph', 'run #idea')]);
        await _tag('b-1', 'idea');

        final hits = (await _run('is:block #idea')).hits.cast<BlockHit>();
        expect(
          [for (final h in hits) h.text],
          ['fly #idea', 'swim', 'run #idea'],
        );
        expect(hits.first.noteTitle, 'Ideas #idea');
        expect(await _texts('is:block run OR swim'), ['swim', 'run #idea']);
      },
    );

    test(
      'the own note, templates and other kinds of blocks are left out',
      () async {
        await _row('tpl', 'folder', 'Templates');
        await _prop('tpl', 'system', 'templates');
        await _note('t', 'Template', [
          ('todoItem', 'template task'),
        ], folder: 'tpl');
        await _note('a', 'Here', [('todoItem', 'own task')]);
        await _note('b', 'There', [('todoItem', 'other task')]);

        expect(await _titles('sort:title', own: 'a'), ['There']);
        expect(await _texts('is:task'), ['own task', 'other task']);
        final own = await _run('is:task', own: 'a');
        expect(
          [for (final h in own.hits) (h as TaskHit).label],
          ['other task'],
        );
      },
    );
  });
}
