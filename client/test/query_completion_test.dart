import 'package:Cephal/query/query_completion.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements CompletionSource {
  @override
  Future<List<String>> tags(String prefix) async => [
    for (final t in ['idea', 'ideas/later', 'book'])
      if (t.startsWith(prefix)) t,
  ];

  @override
  Future<List<String>> keys() async => ['status', 'Stage', 'is', 'two words'];

  @override
  Future<String?> existingKey(String key) async => switch (key.toLowerCase()) {
    'status' => 'status',
    'stage' => 'Stage',
    _ => null,
  };

  @override
  Future<List<String>> values(String key, String typed) async => [
    for (final v in ['reading', 'read later', 'done'])
      if (v.contains(typed)) v,
  ];

  @override
  Future<List<String>> folders() async => ['Projects', 'Old projects', 'Inbox'];
}

/// The suggestions' words for [text] with the caret at its end, or at `|`.
Future<List<String>> _suggest(String text) async {
  final caret = text.contains('|') ? text.indexOf('|') : text.length;
  final slot = CompletionSlot.at(text.replaceFirst('|', ''), caret);
  if (slot == null) return const [];
  return [
    for (final s in await QueryCompletion(_Fake()).suggest(slot)) s.insert,
  ];
}

void main() {
  group('the word at the caret', () {
    test('a tag, a word, a value', () {
      final tag = CompletionSlot.at('is:open #id', 11)!;
      expect(tag.kind, CompletionKind.tag);
      expect(tag.typed, 'id');
      expect((tag.start, tag.end), (8, 11));

      final word = CompletionSlot.at('-sta', 4)!;
      expect(word.kind, CompletionKind.word);
      expect(word.typed, 'sta');
      expect(word.start, 1, reason: 'the - stays');

      final value = CompletionSlot.at('(status:"rea', 12)!;
      expect(value.kind, CompletionKind.value);
      expect(value.key, 'status');
      expect(value.typed, 'rea');
      expect(value.start, 1);
    });

    test('the caret in the middle of a word replaces all of it', () {
      final slot = CompletionSlot.at('#idxyz tea', 3)!;
      expect(slot.typed, 'id');
      expect((slot.start, slot.end), (0, 6));
    });

    test('nothing between words, in a phrase, a comparison or a link', () {
      expect(CompletionSlot.at('tea ', 4), isNull);
      expect(CompletionSlot.at('"green te', 9), isNull);
      expect(CompletionSlot.at('pages:>3', 8), isNull);
      expect(CompletionSlot.at('created:2026-01-01..', 20), isNull);
      expect(CompletionSlot.at('https://exa', 11), isNull);
      expect(CompletionSlot.at('a OR', 4), isNull);
      expect(CompletionSlot.at('', 0), isNull);
    });
  });

  group('suggestions', () {
    test('tags', () async {
      expect(await _suggest('#ide'), ['#idea', '#ideas/later']);
      expect(await _suggest('-#bo'), ['#book']);
    });

    test("the query's words and the property keys", () async {
      expect(await _suggest('s'), ['sort:', 'show:', 'status:', 'Stage:']);
      expect(await _suggest('i'), ['is:', 'in:'], reason: 'no key "is:"');
      expect(await _suggest('two'), isEmpty, reason: 'a key with a space');
    });

    test('values of the fixed words', () async {
      expect(await _suggest('is:'), [
        'is:task',
        'is:open',
        'is:done',
        'is:block',
      ]);
      expect(await _suggest('is:o'), ['is:open']);
      expect(await _suggest('due:o'), ['due:overdue']);
      expect(await _suggest('created:3'), ['created:30d', 'created:365d']);
      expect(await _suggest('sort:'), [
        'sort:title',
        'sort:created',
        'sort:modified',
        'sort:due',
      ]);
      expect(await _suggest('sort:created'), [
        'sort:created-asc',
        'sort:created-desc',
      ]);
      expect(await _suggest('limit:'), isEmpty);
      expect(await _suggest('view:'), ['view:list', 'view:board']);
    });

    test("a board's columns and what its cards show", () async {
      expect(await _suggest('group:s'), [
        'group:state',
        'group:status',
        'group:Stage',
      ]);
      expect(await _suggest('group:#id'), [
        'group:#idea',
        'group:#ideas/later',
      ]);
      expect(await _suggest('show:'), [
        'show:due',
        'show:created',
        'show:modified',
        'show:status',
        'show:Stage',
      ]);
      expect(await _suggest('show:due,st'), [
        'show:due,status',
        'show:due,Stage',
      ]);
    });

    test('folders, quoted when they hold a space', () async {
      expect(await _suggest('in:proj'), ['in:Projects', 'in:"Old projects"']);
    });

    test('the root, before the folders', () async {
      expect((await _suggest('in:')).first, 'in:root');
      expect((await _suggest('in:roo')).single, 'in:root');
    });

    test("a property's values, quoted when they hold a space", () async {
      expect(await _suggest('status:rea'), [
        'status:reading',
        'status:"read later"',
      ]);
      expect(await _suggest('stage:'), [
        'stage:reading',
        'stage:"read later"',
        'stage:done',
      ]);
      expect(await _suggest('unknown:'), isEmpty);
    });

    test('what is already written whole is not offered', () async {
      expect(await _suggest('is:open'), isEmpty);
      expect(await _suggest('#book'), isEmpty);
    });
  });

  group('taking a suggestion', () {
    const finished = QuerySuggestion(label: 'is:open', insert: 'is:open');
    const key = QuerySuggestion(
      label: 'status:',
      insert: 'status:',
      finished: false,
    );

    test('a whole term is followed by a space', () {
      final slot = CompletionSlot.at('#a is:o', 7)!;
      expect(QueryCompletion.apply('#a is:o', slot, finished), (
        '#a is:open ',
        11,
      ));
    });

    test('a space already there is kept, not doubled', () {
      final slot = CompletionSlot.at('is:o #a', 4)!;
      expect(QueryCompletion.apply('is:o #a', slot, finished), (
        'is:open #a',
        8,
      ));
    });

    test('a key waits for its value', () {
      final slot = CompletionSlot.at('-sta', 4)!;
      expect(QueryCompletion.apply('-sta', slot, key), ('-status:', 8));
    });
  });
}
