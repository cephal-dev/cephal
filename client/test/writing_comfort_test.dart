import 'package:Cephal/editor/note_outline.dart';
import 'package:Cephal/editor/widgets/link_search_overlay.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/note_sections.dart';
import 'package:Cephal/spell/spell_backend.dart';
import 'package:Cephal/spell/spell_checker.dart';
import 'package:Cephal/spell/spell_words.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:Cephal/utils/text_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A checker that knows a fixed list of words per language.
class FakeSpellBackend extends SpellBackend {
  FakeSpellBackend(this.words, {this.suggestions = const {}});

  final Map<String, Set<String>> words;
  final Map<String, Map<String, List<String>>> suggestions;
  final List<(String, List<String>)> asked = [];

  @override
  Future<Set<String>> languages() async => words.keys.toSet();

  @override
  Future<Set<String>> unknown(String language, List<String> list) async {
    asked.add((language, list));
    final known = words[language] ?? const {};
    return {
      for (final w in list)
        if (!known.contains(w.toLowerCase())) w,
    };
  }

  @override
  Future<List<String>> suggest(String language, String word) async =>
      suggestions[language]?[word] ?? const [];
}

void main() {
  group('links to a heading (FR-5.15)', () {
    test('splitLink cuts at a # between two non-spaces', () {
      expect(BlockParser.splitLink('Note#Plan'), (
        title: 'Note',
        heading: 'Plan',
      ));
      expect(BlockParser.splitLink(' Note # Plan '), (
        title: 'Note # Plan',
        heading: null,
      ));
      expect(BlockParser.splitLink('C#'), (title: 'C#', heading: null));
      expect(BlockParser.splitLink('C# tips'), (
        title: 'C# tips',
        heading: null,
      ));
      expect(BlockParser.splitLink('Issue #12'), (
        title: 'Issue #12',
        heading: null,
      ));
      expect(BlockParser.splitLink('Book#Part one'), (
        title: 'Book',
        heading: 'Part one',
      ));
    });

    test('a heading link counts as a link to its note', () {
      expect(
        BlockParser.extractLinkTitles('See [[Book#Part one]] and [[C#]]'),
        ['Book', 'C#'],
      );
    });

    test('renaming a note keeps the heading of its links', () {
      expect(
        BlockParser.renameLink(
          '[[Book#Plan]] [[book]] [[Other#Plan]]',
          'Book',
          'Novel',
        ),
        '[[Novel#Plan]] [[Novel]] [[Other#Plan]]',
      );
    });

    test('a # inside a link is not a tag', () {
      expect(BlockParser.extractTags('[[Book#Plan]] #real'), ['real']);
    });

    test('the [[ autocomplete lists headings after Title#', () {
      expect(LinkSearchOverlay.headingQuery('Book#pa'), (
        title: 'Book',
        partial: 'pa',
      ));
      expect(LinkSearchOverlay.headingQuery('Book#'), (
        title: 'Book',
        partial: '',
      ));
      expect(LinkSearchOverlay.headingQuery('#pa'), isNull);
      expect(LinkSearchOverlay.headingQuery('Issue #'), isNull);
      expect(LinkSearchOverlay.headingQuery('Book'), isNull);
    });
  });

  group('outline (FR-4.13)', () {
    final blocks = [
      ('t', BlockType.heading1, 'Title'),
      ('a', BlockType.heading1, 'Intro'),
      ('p', BlockType.paragraph, 'text'),
      ('b', BlockType.heading2, '**Bold** part'),
      ('e', BlockType.heading3, '   '),
      ('c', BlockType.heading3, 'Detail'),
    ];

    test('the headings, title and empty ones left out, markers removed', () {
      expect(NoteOutline.headingsOf(blocks), const [
        OutlineHeading('a', 1, 'Intro'),
        OutlineHeading('b', 2, 'Bold part'),
        OutlineHeading('c', 3, 'Detail'),
      ]);
    });

    test('a heading is found by its text, whatever the case and markers', () {
      final headings = NoteOutline.headingsOf(blocks);
      expect(NoteOutline.find(headings, 'bold  PART')?.blockId, 'b');
      expect(NoteOutline.find(headings, 'missing'), isNull);
    });

    test('the outline shows from three headings on', () {
      final outline = NoteOutline();
      outline.update(NoteOutline.headingsOf(blocks.take(4)));
      expect(outline.shown, isFalse);
      outline.update(NoteOutline.headingsOf(blocks));
      expect(outline.shown, isTrue);
      outline.setCurrent('b');
      outline.update(NoteOutline.headingsOf(blocks.take(2)));
      expect(outline.currentId, isNull);
    });

    test('InlineStyles.plain removes the markers only', () {
      expect(
        InlineStyles.plain('**Plan** of [the doc](https://x.org) ~~old~~'),
        'Plan of the doc old',
      );
      expect(InlineStyles.plain('2*3*4'), '2*3*4');
    });
  });

  group('sections for a preview (FR-5.16)', () {
    const blocks = [
      SectionBlock('t', BlockType.heading1, 'Title'),
      SectionBlock('p0', BlockType.paragraph, 'start'),
      SectionBlock('h1', BlockType.heading2, 'One'),
      SectionBlock('p1', BlockType.paragraph, 'in one'),
      SectionBlock('h1a', BlockType.heading3, 'One a'),
      SectionBlock('p2', BlockType.paragraph, 'in one a'),
      SectionBlock('h2', BlockType.heading2, 'Two'),
      SectionBlock('p3', BlockType.paragraph, 'in two'),
    ];

    test('a heading gives its section, sub-headings included', () {
      expect(NoteSections.sectionIn(blocks, headingId: 'h1').map((b) => b.id), [
        'h1',
        'p1',
        'h1a',
        'p2',
      ]);
      expect(
        NoteSections.sectionIn(blocks, headingId: 'h1a').map((b) => b.id),
        ['h1a', 'p2'],
      );
    });

    test('no heading gives the note but its title', () {
      expect(NoteSections.sectionIn(blocks, limit: 3).map((b) => b.id), [
        'p0',
        'h1',
        'p1',
      ]);
    });
  });

  group('counts (FR-3.27)', () {
    test('words, characters and reading time', () {
      final stats = TextStats.of(['Un **mot** ici', "l'arbre — 42", '']);
      expect(stats.words, 5);
      expect(stats.characters, 'Un mot ici'.length + "l'arbre — 42".length);
      expect(stats.readingMinutes, 1);
      expect(TextStats.of(['']).readingMinutes, 0);
      expect(
        TextStats.of([List.filled(461, 'word').join(' ')]).readingMinutes,
        3,
      );
    });
  });

  group('spell check (FR-3.25)', () {
    test('words to check leave out code, links, tags, URLs and numbers', () {
      final text =
          'Bonjour `codee` [[Notte]] #tagg ((abc-1)) https://exemple.org '
          'x 3e abc12 camelCase [texte](https://lien.fr) fin';
      expect(SpellWords.of(text).map((w) => w.$3), ['Bonjour', 'texte', 'fin']);
    });

    test('elisions and hyphens have their own readings', () {
      expect(SpellWords.readings("l’homme"), [
        ["l’homme"],
        ["l'homme"],
        ['homme'],
      ]);
      expect(SpellWords.readings('peut-être'), [
        ['peut-être'],
        ['peut', 'être'],
      ]);
    });

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a word known in any active language is correct', () async {
      final checker = SpellChecker(
        backend: FakeSpellBackend({
          'fr': {'le', 'chat', 'dort', 'homme'},
          'en': {'the', 'cat', 'sleeps', 'meeting'},
        }),
      );
      final found = await checker.check(
        "Le chat dort, the cat sleeps, meeting, l'homme, chatt",
      );
      expect(found.map((w) => w.$3), ['chatt']);
    });

    test('a language turned off no longer makes words correct', () async {
      final checker = SpellChecker(
        backend: FakeSpellBackend({
          'fr': {'chat'},
          'en': {'meeting'},
        }),
      );
      await checker.setLanguages(['fr']);
      expect((await checker.check('chat meeting')).map((w) => w.$3), [
        'meeting',
      ]);
      await checker.setEnabled(false);
      expect(await checker.check('zzzz'), isEmpty);
    });

    test('the personal dictionary is kept and accepted', () async {
      final checker = SpellChecker(backend: FakeSpellBackend({'fr': {}}));
      expect((await checker.check('Cephal')).length, 1);
      await checker.addToDictionary('Cephal');
      expect(await checker.check('Cephal'), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(SpellChecker.personalKey), ['Cephal']);
      await checker.removeFromDictionary('Cephal');
      expect((await checker.check('Cephal')).length, 1);
    });

    test('corrections of the block language come first', () async {
      final backend = FakeSpellBackend(
        {
          'fr': {'le', 'chat', 'dort'},
          'en': {'the'},
        },
        suggestions: {
          'fr': {
            'mainson': ['maison'],
          },
          'en': {
            'mainson': ['mansion', 'maison'],
          },
        },
      );
      final checker = SpellChecker(backend: backend);
      await checker.check('le chat dort mainson');
      expect(
        await checker.suggestions('mainson', context: 'le chat dort mainson'),
        ['maison', 'mansion'],
      );
    });

    test('words are asked once', () async {
      final backend = FakeSpellBackend({
        'fr': {'chat'},
      });
      final checker = SpellChecker(backend: backend);
      await checker.check('chat chat');
      await checker.check('chat');
      expect(backend.asked.map((a) => '${a.$1}:${a.$2.join(',')}'), [
        'fr:chat',
      ]);
    });
  });
}
