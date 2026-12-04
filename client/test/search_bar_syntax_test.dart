import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/property_filter.dart';
import 'package:Cephal/query/query_syntax.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/utils/search_syntax.dart';
import 'package:Cephal/utils/search_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Database db;

Future<void> _block(
  String id,
  String type,
  String content, {
  String? parentId,
  int created = 1,
}) async {
  await db.insert('block', {
    'id': id,
    'parent_id': parentId,
    'type': type,
    'order': 1,
    'created_at': created,
    'updated_at': created,
  });
  await db.insert('block_content', {
    'id': 'c-$id',
    'block_id': id,
    'content': content,
    'created_at': created,
    'updated_at': created,
  });
  await db.rawInsert(
    'INSERT INTO block_content_fts(content, block_id) VALUES (?, ?)',
    [content, id],
  );
}

/// Waits until [done], for at most five seconds.
Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!done() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Set<String> _ids(HomeStateManager m) => {for (final n in m.nodes) n.id};

void main() {
  group('the query syntax in the text', () {
    test('plain words are no query', () {
      expect(SearchSyntax.isStructured('green tea'), isFalse);
      expect(SearchSyntax.isStructured('a - b'), isFalse);
      expect(SearchSyntax.isStructured('status:done'), isFalse);
      expect(SearchSyntax.parse('green tea'), isNull);
      for (final text in [
        'tea -coffee',
        'tea OR coffee',
        '(tea',
        '"green tea"',
        'created:7d',
      ]) {
        expect(SearchSyntax.isStructured(text), isTrue, reason: text);
      }
    });

    test('the words looked for leave the excluded ones out', () {
      final query = SearchSyntax.parse('tea -coffee (milk OR "green tea")')!;
      expect(SearchSyntax.wantedWords(query), ['tea', 'milk', 'green tea']);
    });

    test("the query's own words and unknown keys stay text", () {
      final plain = SearchSyntax.parse('is:open -x')!;
      expect(SearchSyntax.wantedWords(plain), ['is:open']);
      final unknown = SearchSyntax.parse('status:done -x')!;
      expect(SearchSyntax.wantedWords(unknown), ['status:done']);
      final known = SearchSyntax.parse('status:done -x', keys: {'status'})!;
      expect(SearchSyntax.wantedWords(known), isEmpty);
      expect(
        (known.filter as AllOf).parts.first,
        isA<PropertyTerm>(),
        reason: 'a key in use is a property',
      );
    });

    test('tags, and a tag still being typed waits', () {
      final tags = SearchSyntax.parse('#a OR #b ')!;
      expect(tags.filter, isA<AnyOf>());
      expect(SearchSyntax.wantedWords(tags), isEmpty);
      expect(SearchSyntax.parse('tea OR #b'), isNull, reason: '#b is typed');
      expect(SearchSyntax.parse('tea OR #b '), isNotNull);
      expect(SearchSyntax.parse('(tea OR coffee'), isNull);
    });
  });

  group('chips', () {
    test('a - before a tag or a key', () {
      expect(SearchTokens.typingTag('-#Ide'), 'ide');
      expect(SearchTokens.typingTag('(#id'), 'id');
      expect(SearchTokens.finishedExcludedTag('a -#idea '), 'idea');
      expect(SearchTokens.finishedExcludedTag('a #idea '), isNull);
      expect(SearchTokens.finishedTag('a -#idea '), isNull);
      expect(SearchTokens.lastExcluded('a -status:d'), isTrue);
      expect(SearchTokens.typingProperty('-status:d'), (
        key: 'status',
        value: 'd',
      ));
      expect(SearchTokens.finishedProperty('(status:done '), (
        key: 'status',
        value: 'done',
      ));
      expect(SearchTokens.dropProperty('a -status:done '), 'a ');
    });

    test('no chip after OR or in an open parenthesis', () {
      expect(SearchTokens.chipAllowed('a #b '), isTrue);
      expect(SearchTokens.chipAllowed('(a) #b '), isTrue);
      expect(SearchTokens.chipAllowed('a OR #b '), isFalse);
      expect(SearchTokens.chipAllowed('(#b '), isFalse);
      expect(SearchTokens.chipAllowed('(a #b '), isFalse);
    });

    test('a property chip compares', () {
      expect(const PropertyFilter('pages', '>300').matches('412'), isTrue);
      expect(const PropertyFilter('pages', '<300').matches('412'), isFalse);
      expect(const PropertyFilter('pages', '300..500').matches('412'), isTrue);
      expect(PropertyFilter.valid('>'), isFalse);
      expect(PropertyFilter.valid('book'), isTrue);
      expect(
        const PropertyFilter('type', 'book', true).toString(),
        '-type: book',
      );
    });
  });

  testWidgets('an excluded chip is crossed out and can be removed', (
    tester,
  ) async {
    final removed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CephalSearchBar(
            query: '',
            tags: const [],
            excludedTags: const ['archive'],
            onRemoveExcludedTag: removed.add,
            properties: const [PropertyFilter('type', 'book', true)],
            onChanged: (_) {},
            onSubmitted: () {},
            onRemoveTag: (_) {},
            onClear: () {},
          ),
        ),
      ),
    );
    final chip = find.byKey(const ValueKey('excluded-tag-chip-archive'));
    expect(chip, findsOneWidget);
    final label = tester.widget<Text>(
      find.descendant(of: chip, matching: find.text('#archive')),
    );
    expect(label.style?.decoration, TextDecoration.lineThrough);
    expect(
      find.byKey(const ValueKey('excluded-property-chip-type: book')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: chip, matching: find.byIcon(Icons.clear)),
    );
    expect(removed, ['archive']);
  });

  group('the home search', () {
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
      final now = DateTime.now().millisecondsSinceEpoch;
      await _block('dune', 'note', 'Dune', created: now);
      await _block('p1', 'paragraph', 'Arrakis and spice', parentId: 'dune');
      await _block('hobbit', 'note', 'The Hobbit');
      await _block(
        'p2',
        'paragraph',
        'a hole in the ground',
        parentId: 'hobbit',
      );
      await _block('meeting', 'note', 'Monday meeting');
      await _block('p3', 'paragraph', 'spice prices', parentId: 'meeting');
      await db.insert('block_tags', {'block_id': 'p1', 'tag': 'scifi'});
      await db.insert('block_tags', {'block_id': 'p2', 'tag': 'fantasy'});
      for (final (id, key, value) in [
        ('dune', 'type', 'book'),
        ('dune', 'pages', '412'),
        ('hobbit', 'type', 'book'),
        ('hobbit', 'pages', '310'),
        ('meeting', 'type', 'meeting'),
      ]) {
        await BlockPropertyDatabase.setValue(db, id, key, value);
      }
    });

    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    test(
      'excluded tags and properties are chips that leave notes out',
      () async {
        final manager = HomeStateManager();
        await _until(() => manager.nodes.isNotEmpty);

        manager.onSearchChanged('-#scifi ');
        await _until(() => manager.excludedTags.isNotEmpty);
        await _until(() => _ids(manager).length == 2);
        expect(manager.excludedTags, ['scifi']);
        expect(manager.searchQuery, '');
        expect(_ids(manager), {'hobbit', 'meeting'});

        manager.clearSearch();
        manager.onSearchChanged('-type:book ');
        await _until(() => manager.activeProperties.isNotEmpty);
        await _until(() => _ids(manager).length == 1);
        expect(manager.activeProperties, [
          const PropertyFilter('type', 'book', true),
        ]);
        expect(_ids(manager), {'meeting'});

        manager.clearSearch();
        manager.onSearchChanged('pages:>350 ');
        await _until(() => manager.activeProperties.isNotEmpty);
        await _until(() => _ids(manager).length == 1);
        expect(_ids(manager), {'dune'});
        manager.dispose();
      },
    );

    test('OR after a chip brings it back into the text', () async {
      final manager = HomeStateManager();
      await _until(() => manager.nodes.isNotEmpty);

      manager.onSearchChanged('#scifi ');
      await _until(() => manager.activeTags.isNotEmpty);
      manager.onSearchChanged('OR ');
      expect(manager.activeTags, isEmpty);
      expect(manager.searchQuery, '#scifi OR ');

      manager.onSearchChanged('#scifi OR #fantasy ');
      await _until(() => _ids(manager).length == 2);
      expect(manager.activeTags, isEmpty, reason: 'no chip after OR');
      expect(manager.searchQuery, '#scifi OR #fantasy ');
      expect(_ids(manager), {'dune', 'hobbit'});
      manager.dispose();
    });

    test('-word, OR and created: narrow the search', () async {
      final manager = HomeStateManager();
      await _until(() => manager.nodes.isNotEmpty);

      manager.onSearchChanged('spice -arrakis');
      await _until(
        () => !manager.isSearching && manager.searchResults.isNotEmpty,
      );
      expect({for (final r in manager.searchResults) r.noteId}, {'meeting'});
      expect(manager.searchText, 'spice');

      manager.onSearchChanged('spice OR hole');
      await _until(
        () => !manager.isSearching && manager.searchResults.length == 3,
      );
      expect(
        {for (final r in manager.searchResults) r.noteId},
        {'dune', 'meeting', 'hobbit'},
      );

      // No word to look for: the list shows the notes the query keeps.
      manager.onSearchChanged('created:7d');
      await _until(() => _ids(manager).length == 1);
      expect(manager.isTextSearch, isFalse);
      expect(_ids(manager), {'dune'});

      // Back to nothing: the folder again.
      manager.onSearchChanged('');
      await _until(() => _ids(manager).length == 3);
      manager.dispose();
    });
  });
}
