import 'package:Cephal/models/property_filter.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/property_search.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/utils/search_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

late Database db;

Future<void> _prop(String id, String key, String value) =>
    BlockPropertyDatabase.setValue(db, id, key, value);

/// Lets the async work started by the state manager finish.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

/// Waits until [done], for at most [timeout]: a busy machine can take longer
/// than a fixed delay.
Future<void> _until(
  bool Function() done, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final end = DateTime.now().add(timeout);
  while (!done() && DateTime.now().isBefore(end)) {
    await _settle();
  }
}

void main() {
  group('SearchTokens property filters', () {
    test('typingProperty reads the key and the value typed so far', () {
      expect(SearchTokens.typingProperty('foo status:en'), (
        key: 'status',
        value: 'en',
      ));
      expect(SearchTokens.typingProperty('status:'), (
        key: 'status',
        value: '',
      ));
      expect(SearchTokens.typingProperty('status:"in pro'), (
        key: 'status',
        value: 'in pro',
      ));
      // A space inside an open quote is still typing.
      expect(SearchTokens.typingProperty('status:"in '), (
        key: 'status',
        value: 'in',
      ));
      expect(SearchTokens.typingProperty('status:done '), isNull);
      expect(SearchTokens.typingProperty('foo'), isNull);
      expect(SearchTokens.typingProperty('#tag:x'), isNull);
    });

    test('finishedProperty needs a space after the value', () {
      expect(SearchTokens.finishedProperty('foo status:done '), (
        key: 'status',
        value: 'done',
      ));
      expect(SearchTokens.finishedProperty('status:"in progress" '), (
        key: 'status',
        value: 'in progress',
      ));
      expect(SearchTokens.finishedProperty('status: '), (
        key: 'status',
        value: '',
      ));
      expect(SearchTokens.finishedProperty('status:"in '), isNull);
      expect(SearchTokens.finishedProperty('status:done'), isNull);
      expect(SearchTokens.finishedProperty('plain words '), isNull);
    });

    test('dropProperty removes the filter and keeps the text before it', () {
      expect(SearchTokens.dropProperty('foo status:done '), 'foo ');
      expect(SearchTokens.dropProperty('status:"in progress" '), '');
      expect(SearchTokens.dropProperty('foo bar status:"in pr'), 'foo bar ');
      expect(SearchTokens.dropProperty('no filter'), 'no filter');
    });
  });

  test('PropertyFilter matches a value containing it, without case', () {
    const f = PropertyFilter('status', 'Prog');
    expect(f.matches('in progress'), isTrue);
    expect(f.matches('done'), isFalse);
    expect(const PropertyFilter('status').matches('anything'), isTrue);
    expect(
      const PropertyFilter('Status', 'DONE'),
      PropertyFilter('status', 'done'),
    );
    expect(f.label, 'status: Prog');
    expect(const PropertyFilter('status').label, 'status:');
  });

  group('database', () {
    sqfliteFfiInit();

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = await openTestDatabase();
      BlockDatabase.useDatabaseForTesting(db);
      await insertBlock(db, 'dune', 'note', 'Dune');
      await insertBlock(
        db,
        'p1',
        'paragraph',
        'Arrakis and spice',
        parentId: 'dune',
      );
      await insertBlock(db, 'hobbit', 'note', 'The Hobbit');
      await insertBlock(
        db,
        'p2',
        'paragraph',
        'a hole in the ground',
        parentId: 'hobbit',
      );
      await insertBlock(db, 'meeting', 'note', 'Monday meeting');
      await insertBlock(
        db,
        'p3',
        'paragraph',
        'spice prices',
        parentId: 'meeting',
      );
      await _prop('dune', 'type', 'Book');
      await _prop('dune', 'status', 'in progress');
      await _prop('hobbit', 'Type', 'book');
      await _prop('hobbit', 'status', 'done');
      await _prop('meeting', 'type', 'meeting');
      // Keys the app sets are never searched.
      await _prop('meeting', BlockPropertyDatabase.keyDaily, '2026-11-24');
      // A template's properties are not those of a real note.
      await insertBlock(db, 'tpl', 'folder', 'Templates');
      await _prop('tpl', BlockPropertyDatabase.keySystem, 'templates');
      await insertBlock(db, 'bookTpl', 'note', 'Book', parentId: 'tpl');
      await _prop('bookTpl', 'type', 'book');
    });

    tearDown(() async {
      BlockDatabase.useDatabaseForTesting(null);
      await db.close();
    });

    test('noteIds keeps the notes passing every filter', () async {
      expect(
        await PropertySearch.noteIds([const PropertyFilter('type', 'book')]),
        {'dune', 'hobbit'},
      );
      expect(
        await PropertySearch.noteIds([
          const PropertyFilter('TYPE', 'book'),
          const PropertyFilter('status', 'progress'),
        ]),
        {'dune'},
      );
      expect(await PropertySearch.noteIds([const PropertyFilter('status')]), {
        'dune',
        'hobbit',
      });
      expect(
        await PropertySearch.noteIds([const PropertyFilter('daily')]),
        isEmpty,
      );
      expect(await PropertySearch.noteIds([]), isEmpty);
    });

    test('keys and values list what is in use, outside templates', () async {
      expect(await PropertySearch.keys(), ['type', 'status']);
      expect(await PropertySearch.existingKey('TYPE'), 'type');
      expect(await PropertySearch.existingKey('daily'), isNull);
      expect(await PropertySearch.existingKey('nope'), isNull);
      expect(await PropertySearch.values('type'), ['Book', 'meeting']);
      expect(await PropertySearch.values('status', typed: 'O'), [
        'done',
        'in progress',
      ]);
    });

    test('the home list and the text search follow the filters', () async {
      final manager = HomeStateManager();
      await _settle();

      // Typing a finished `key:value ` with a known key makes a filter.
      manager.onSearchChanged('type:book ');
      await _until(() => manager.nodes.length == 2);
      expect(manager.activeProperties, [const PropertyFilter('type', 'book')]);
      expect(manager.searchQuery, '');
      expect(manager.nodes.map((n) => n.id).toSet(), {'dune', 'hobbit'});

      // Text is searched only in the filtered notes.
      manager.onSearchChanged('spice');
      await _until(
        () => !manager.isSearching && manager.searchResults.isNotEmpty,
      );
      expect(manager.searchResults.map((r) => r.noteId).toSet(), {'dune'});

      // An unknown key stays plain text.
      manager.clearSearch();
      manager.onSearchChanged('12:30 ');
      await _settle();
      expect(manager.activeProperties, isEmpty);
      expect(manager.searchQuery, '12:30 ');

      // Values of a known key are suggested after the colon.
      manager.clearSearch();
      manager.onSearchChanged('status:');
      await _settle();
      expect(manager.propertySuggestions, [
        const PropertyFilter('status'),
        const PropertyFilter('status', 'done'),
        const PropertyFilter('status', 'in progress'),
      ]);
      await manager.selectPropertySuggestion(manager.propertySuggestions[1]);
      await _until(() => manager.nodes.length == 1);
      expect(manager.nodes.map((n) => n.id).toList(), ['hobbit']);

      await manager.removePropertyFilter(
        const PropertyFilter('status', 'done'),
      );
      await _settle();
      expect(manager.activeProperties, isEmpty);
      manager.dispose();
    });
  });
}
