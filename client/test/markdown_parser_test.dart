import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ParsedBlock b(BlockType t, String s) => ParsedBlock(t, s);

List<ParsedBlock> blocks(String md) => MarkdownParser.parse(md).blocks;

void main() {
  group('blocks', () {
    test('headings, lists, numbers, quotes, paragraphs', () {
      expect(
        blocks(
          '# One\n\n## Two\n\n### Three\n#### Four\n\n'
          '- a\n* b\n+ c\n\n1. x\n2) y\n\n> quoted\n\nplain text\n',
        ),
        [
          b(BlockType.heading1, 'One'),
          b(BlockType.heading2, 'Two'),
          b(BlockType.heading3, 'Three'),
          b(BlockType.heading3, 'Four'),
          b(BlockType.listItem, 'a'),
          b(BlockType.listItem, 'b'),
          b(BlockType.listItem, 'c'),
          b(BlockType.numberedItem, 'x'),
          b(BlockType.numberedItem, 'y'),
          b(BlockType.quote, 'quoted'),
          b(BlockType.paragraph, 'plain text'),
        ],
      );
    });

    test('one line is one block; blank lines and rules are dropped', () {
      expect(blocks('first\nsecond\n\n---\n\n***\nthird'), [
        b(BlockType.paragraph, 'first'),
        b(BlockType.paragraph, 'second'),
        b(BlockType.paragraph, 'third'),
      ]);
    });

    test(
      'nesting is flattened, closing hashes and line breaks are removed',
      () {
        expect(blocks('- top\n    - nested\n  1. deep\n## Title ##\nbreak\\'), [
          b(BlockType.listItem, 'top'),
          b(BlockType.listItem, 'nested'),
          b(BlockType.numberedItem, 'deep'),
          b(BlockType.heading2, 'Title'),
          b(BlockType.paragraph, 'break'),
        ]);
      },
    );

    test('fenced code keeps its lines and ignores the language', () {
      expect(
        blocks(
          '```dart\nvoid main() {\n  print(1);\n}\n```\nafter\n\n~~~\nx\n~~~',
        ),
        [
          b(BlockType.code, 'void main() {\n  print(1);\n}'),
          b(BlockType.paragraph, 'after'),
          b(BlockType.code, 'x'),
        ],
      );
    });

    test(
      'markers inside code are not read, and an unclosed fence runs to the end',
      () {
        expect(blocks('```\n# not a heading\n- nor a list\n'), [
          b(BlockType.code, '# not a heading\n- nor a list'),
        ]);
      },
    );

    test('links, tags and references stay as typed', () {
      expect(blocks('See [[Other note]] and #idea/big, ((abc-123)) ok'), [
        b(
          BlockType.paragraph,
          'See [[Other note]] and #idea/big, ((abc-123)) ok',
        ),
      ]);
      // A tag at the start of a line is a tag, not a heading.
      expect(blocks('#idea is good'), [
        b(BlockType.paragraph, '#idea is good'),
      ]);
    });

    test('a URL alone becomes a bookmark', () {
      expect(
        blocks('https://example.com/a?b=1\n<https://x.org>\nsee https://y.org'),
        [
          b(BlockType.webbookmark, 'https://example.com/a?b=1'),
          b(BlockType.webbookmark, 'https://x.org'),
          b(BlockType.paragraph, 'see https://y.org'),
        ],
      );
    });

    test('images and PDFs alone on a line, with escapes decoded', () {
      final p = blocks(
        '![pic](../attachments/a/pic%20one.png)\n'
        '[paper](docs/paper.pdf)\n'
        '![web](https://x.org/i.png)\n'
        '![odd](file.xyz)\n'
        'text ![inline](a.png) more',
      );
      expect(p[0], b(BlockType.image, '../attachments/a/pic one.png'));
      expect(p[0].raw, '![pic](../attachments/a/pic%20one.png)');
      expect(p[0].alt, 'pic');
      expect(p[1], b(BlockType.document, 'docs/paper.pdf'));
      expect(p[2].type, BlockType.image);
      expect(p[2].isRemote, true);
      expect(p[3], b(BlockType.paragraph, '![odd](file.xyz)'));
      expect(p[4].type, BlockType.paragraph);
    });

    test('a table is one table block (FR-3.24)', () {
      expect(blocks('| a | b |\n|---|:-:|\n| 1 | 2 |\nafter'), [
        b(BlockType.table, '| a | b |\n| --- | :---: |\n| 1 | 2 |'),
        b(BlockType.paragraph, 'after'),
      ]);
    });

    test('pipes without a separator line stay text', () {
      expect(blocks('| a | b |\n| 1 | 2 |'), [
        b(BlockType.paragraph, '| a | b |'),
        b(BlockType.paragraph, '| 1 | 2 |'),
      ]);
    });

    test('Windows line endings and a BOM', () {
      expect(blocks('﻿# T\r\n\r\ntext\r\n'), [
        b(BlockType.heading1, 'T'),
        b(BlockType.paragraph, 'text'),
      ]);
    });
  });

  group('to-do items', () {
    List<(BlockType, String)> read(String md) => [
      for (final b in MarkdownParser.parse(md).blocks) (b.type, b.text),
    ];

    test('task list items become to-do items, checked or not', () {
      expect(
        read('- [ ] open\n- [x] done\n- [X] also done\n* [ ] star\n+ [x] plus'),
        [
          (BlockType.todoItem, 'open'),
          (BlockType.todoDone, 'done'),
          (BlockType.todoDone, 'also done'),
          (BlockType.todoItem, 'star'),
          (BlockType.todoDone, 'plus'),
        ],
      );
    });

    test('the due date stays in the text', () {
      expect(read('- [ ] pay @2026-12-01 14:30'), [
        (BlockType.todoItem, 'pay @2026-12-01 14:30'),
      ]);
    });

    test('a bullet that only looks like one is a bullet', () {
      expect(read('- [link](http://a.b) text\n- [] nothing\n- [y] no'), [
        (BlockType.listItem, '[link](http://a.b) text'),
        (BlockType.listItem, '[] nothing'),
        (BlockType.listItem, '[y] no'),
      ]);
    });

    test('an empty task is dropped, as an empty bullet is', () {
      expect(read('- [ ] \n- [x]\n- [ ] real'), [(BlockType.todoItem, 'real')]);
    });
  });

  group('front matter', () {
    const md =
        '---\n'
        'id: 3f9c\n'
        'title: "My: note"\n'
        'created: 2026-03-02T09:14:00.000Z\n'
        'updated: 2026-11-05T18:00:00.000Z\n'
        'tags: ["project/cephal", idea]\n'
        '---\n'
        '# My: note\n\nBody\n';

    test('is read and not turned into blocks', () {
      final p = MarkdownParser.parse(md);
      expect(p.hasFrontMatter, true);
      expect(p.frontTitle, 'My: note');
      expect(p.created, DateTime.utc(2026, 3, 2, 9, 14));
      expect(p.updated, DateTime.utc(2026, 11, 5, 18));
      expect(p.tags, ['project/cephal', 'idea']);
      expect(p.blocks, [
        b(BlockType.heading1, 'My: note'),
        b(BlockType.paragraph, 'Body'),
      ]);
    });

    test('YAML lists and a plain tags string', () {
      expect(
        MarkdownParser.parse('---\ntags:\n  - a\n  - "#b/c"\n---\nx').tags,
        ['a', 'b/c'],
      );
      expect(MarkdownParser.parse('---\ntags: one, two three\n---\nx').tags, [
        'one',
        'two',
        'three',
      ]);
    });

    test('a leading rule that is not YAML is not front matter', () {
      final p = MarkdownParser.parse('---\nJust a sentence\n---\nafter');
      expect(p.hasFrontMatter, false);
      expect(p.blocks, [
        b(BlockType.paragraph, 'Just a sentence'),
        b(BlockType.paragraph, 'after'),
      ]);
      expect(MarkdownParser.parse('---\nno closing').hasFrontMatter, false);
    });
  });

  group('asNote', () {
    String title(String md, [String fallback = 'file']) =>
        MarkdownParser.parse(md).asNote(fallbackTitle: fallback).title;

    test(
      'the title comes from the front matter, then the first # heading, then the file',
      () {
        expect(title('---\ntitle: FM\n---\n# Heading\nx'), 'FM');
        expect(title('# Heading\nx'), 'Heading');
        expect(title('just text'), 'file');
        expect(title(''), 'file');
        expect(title('', ''), 'Untitled');
      },
    );

    test('a first heading that repeats the title is not kept twice', () {
      final same = MarkdownParser.parse(
        '---\ntitle: T\n---\n# t\nx',
      ).asNote(fallbackTitle: 'f');
      expect(same.body, [b(BlockType.paragraph, 'x')]);
      final other = MarkdownParser.parse(
        '---\ntitle: T\n---\n# Other\nx',
      ).asNote(fallbackTitle: 'f');
      expect(other.body, [
        b(BlockType.heading1, 'Other'),
        b(BlockType.paragraph, 'x'),
      ]);
      final h = MarkdownParser.parse('# T\nx').asNote(fallbackTitle: 'f');
      expect(h.body, [b(BlockType.paragraph, 'x')]);
    });

    test('a title cannot break a [[link]]', () {
      expect(title('# A [[b]] c'), 'A b c');
    });

    test('front matter tags missing from the text are added', () {
      final n = MarkdownParser.parse(
        '---\ntags: [a, b]\n---\n# T\nsee #a',
      ).asNote(fallbackTitle: 'f');
      expect(n.body, [
        b(BlockType.paragraph, 'see #a'),
        b(BlockType.paragraph, '#b'),
      ]);
      // Code is not read for tags.
      final c = MarkdownParser.parse(
        '---\ntags: [a]\n---\n```\n#a\n```',
      ).asNote(fallbackTitle: 'f');
      expect(c.body.last, b(BlockType.paragraph, '#a'));
    });
  });

  test('what Cephal exports, it reads back', () {
    BlockNode n(BlockType t, String s) => BlockNode(
      id: s,
      parentId: null,
      type: t,
      order: 0,
      blockContent: BlockContent(
        id: s,
        blockId: s,
        content: s,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      children: null,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final original = [
      n(BlockType.heading1, 'Title'),
      n(BlockType.paragraph, 'Para with [[link]] and #tag'),
      n(BlockType.heading2, 'Sub'),
      n(BlockType.listItem, 'one'),
      n(BlockType.listItem, 'two'),
      n(BlockType.numberedItem, 'first'),
      n(BlockType.numberedItem, 'second'),
      n(BlockType.quote, 'wise words'),
      n(BlockType.code, 'a = 1\nb = 2'),
      n(BlockType.webbookmark, 'https://example.com'),
    ];
    final md = MarkdownExporter.note(original);
    expect(blocks(md), [
      for (final o in original) b(o.type, o.blockContent.content!),
    ]);
  });
}
