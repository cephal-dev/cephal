import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('links', () {
    test('extracts titles in order, trimmed, keeping duplicates', () {
      expect(
        BlockParser.extractLinkTitles('See [[ A ]] and [[B]] then [[A]]'),
        ['A', 'B', 'A'],
      );
    });

    test('ignores empty, unclosed and multi-line links', () {
      expect(BlockParser.extractLinkTitles('[[]] [[   ]] [[open'), isEmpty);
      expect(BlockParser.extractLinkTitles('[[a\nb]]'), isEmpty);
    });

    test('reports offsets', () {
      final tokens = BlockParser.parseLinks('x [[Note]] y');

      expect(tokens.single, const ParsedToken(2, 10, 'Note'));
    });

    test('linkTitleAtOffset finds the link under the cursor', () {
      const text = 'a [[Note]] b';

      expect(BlockParser.linkTitleAtOffset(text, 5), 'Note');
      expect(BlockParser.linkTitleAtOffset(text, 10), 'Note');
      expect(BlockParser.linkTitleAtOffset(text, 2), isNull);
      expect(BlockParser.linkTitleAtOffset(text, 11), isNull);
    });

    test('renameLink rewrites matching links only, case-insensitively', () {
      expect(
        BlockParser.renameLink('[[Old]] [[old ]] [[Other]] Old', 'OLD', 'New'),
        '[[New]] [[New]] [[Other]] Old',
      );
    });
  });

  group('tags', () {
    test('extracts lower-cased distinct tags, including nested ones', () {
      expect(
        BlockParser.extractTags('#Idea and #topic/sub, #idea again #été'),
        ['idea', 'topic/sub', 'été'],
      );
    });

    test('does not match inside words, urls or headings without a tag', () {
      expect(
        BlockParser.extractTags('a#b http://x.com/#frag # space'),
        isEmpty,
      );
    });

    test('reports offsets without the hash in value', () {
      expect(
        BlockParser.parseTags('hi #tag').single,
        const ParsedToken(3, 7, 'tag'),
      );
    });
  });

  group('tags edge cases and rewriting', () {
    test('ignores a # inside a [[link]]', () {
      expect(BlockParser.extractTags('[[Note #1]] and #real'), ['real']);
    });

    test('renameTag renames the tag and its children, case-insensitively', () {
      expect(
        BlockParser.renameTag(
          '#Idea #idea/sub #ideal #other',
          'idea',
          'thought',
        ),
        '#thought #thought/sub #ideal #other',
      );
    });

    test('removeTag keeps the words but drops the hash', () {
      expect(
        BlockParser.removeTag('I like #music/jazz and #music', 'music'),
        'I like music/jazz and music',
      );
    });

    test('openTagBefore finds the tag being typed at the cursor', () {
      expect(
        BlockParser.openTagBefore('note #idea/su', 13),
        const ParsedToken(5, 13, 'idea/su'),
      );
      expect(BlockParser.openTagBefore('#', 1), const ParsedToken(0, 1, ''));
    });

    test('openTagBefore is null after a space, inside a link or in a word', () {
      expect(BlockParser.openTagBefore('#idea ', 6), isNull);
      expect(BlockParser.openTagBefore('[[Note #1', 9), isNull);
      expect(BlockParser.openTagBefore('word#x', 6), isNull);
      expect(BlockParser.openTagBefore('[[A]] #x', 8)?.value, 'x');
    });

    test('isValidTag', () {
      expect(BlockParser.isValidTag('topic/sub-1_é'), isTrue);
      for (final bad in ['', 'a b', '#a', 'a/', '/a', 'a//b', 'a#']) {
        expect(BlockParser.isValidTag(bad), isFalse, reason: bad);
      }
    });

    test('isSameOrChildTag', () {
      expect(BlockParser.isSameOrChildTag('a/b', 'a'), isTrue);
      expect(BlockParser.isSameOrChildTag('a', 'a'), isTrue);
      expect(BlockParser.isSameOrChildTag('ab', 'a'), isFalse);
    });
  });

  group('block references', () {
    test('extracts distinct ids', () {
      expect(
        BlockParser.extractBlockRefIds(
          '((abc-123)) and ((def)) and ((abc-123))',
        ),
        ['abc-123', 'def'],
      );
    });

    test('ignores single parentheses and empty refs', () {
      expect(BlockParser.extractBlockRefIds('(a) (()) ((a b))'), isEmpty);
    });
  });

  group('mentions', () {
    test('finds whole-word, case-insensitive occurrences', () {
      expect(
        BlockParser.findMentions(
          'Rust, rust and trust',
          'rust',
        ).map((t) => t.start),
        [0, 6],
      );
    });

    test('ignores text inside a link and tags or paths around it', () {
      expect(
        BlockParser.findMentions('[[Rust]] #rust a/rust', 'rust'),
        isEmpty,
      );
    });

    test('linkMentions uses the title spelling of the note', () {
      expect(
        BlockParser.linkMentions('about rust and Rust', 'Rust'),
        'about [[Rust]] and [[Rust]]',
      );
    });

    test('an empty title never matches', () {
      expect(BlockParser.findMentions('anything', '  '), isEmpty);
    });
  });
}
