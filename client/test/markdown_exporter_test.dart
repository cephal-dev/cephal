import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

BlockNode _b(BlockType type, String text) {
  final node = BlockNode.paragraphFromScratch(0);
  node.type = type;
  node.blockContent.content = text;
  return node;
}

String _md(List<BlockNode> blocks, {Map<String, String?> refs = const {}}) =>
    MarkdownExporter.note(blocks, refs: refs);

void main() {
  test('the first block is the title, whatever its type', () {
    expect(_md([_b(BlockType.paragraph, 'Hello')]), '# Hello\n');
    expect(_md([_b(BlockType.heading1, 'Hello')]), '# Hello\n');
  });

  test('headings, paragraphs and quotes', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.heading2, 'Part'),
      _b(BlockType.paragraph, 'Some text'),
      _b(BlockType.heading3, 'Detail'),
      _b(BlockType.quote, 'Said'),
    ]);

    expect(md, '# Title\n\n## Part\n\nSome text\n\n### Detail\n\n> Said\n');
  });

  test('consecutive list items stay together, with blank lines around', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.paragraph, 'Intro'),
      _b(BlockType.listItem, 'one'),
      _b(BlockType.listItem, 'two'),
      _b(BlockType.paragraph, 'After'),
    ]);

    expect(md, '# Title\n\nIntro\n\n- one\n- two\n\nAfter\n');
  });

  test('links and tags are kept as typed', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.paragraph, 'see [[Other note]] #topic/sub'),
    ]);

    expect(md, contains('see [[Other note]] #topic/sub'));
  });

  test('bookmarks, images and PDFs', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.webbookmark, 'https://example.com'),
      _b(BlockType.image, 'attachments/abc/photo.png'),
      _b(BlockType.document, 'attachments/def/paper.pdf'),
    ]);

    expect(md, contains('<https://example.com>'));
    expect(md, contains('![photo.png](attachments/abc/photo.png)'));
    expect(md, contains('[paper.pdf](attachments/def/paper.pdf)'));
  });

  test('a block that is only a reference becomes a quote of the original', () {
    final md = _md(
      [_b(BlockType.heading1, 'Title'), _b(BlockType.paragraph, '((idea-1))')],
      refs: {'idea-1': 'a great idea'},
    );

    expect(md, '# Title\n\n> a great idea\n');
  });

  test('a reference inside a sentence is replaced by the text', () {
    final md = _md(
      [
        _b(BlockType.heading1, 'Title'),
        _b(BlockType.paragraph, 'as said: ((idea-1)).'),
      ],
      refs: {'idea-1': 'a great idea'},
    );

    expect(md, contains('as said: a great idea.'));
  });

  test('a reference to a deleted block says so', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.paragraph, '((gone))'),
      _b(BlockType.paragraph, 'and ((gone))'),
    ]);

    expect(md, contains('> deleted block'));
    expect(md, contains('and deleted block'));
  });

  test('empty blocks are left out, an empty note gives an empty string', () {
    expect(
      _md([
        _b(BlockType.heading1, 'Title'),
        _b(BlockType.paragraph, '  '),
        _b(BlockType.paragraph, 'End'),
      ]),
      '# Title\n\nEnd\n',
    );
    expect(_md([_b(BlockType.heading1, '')]), '');
  });

  test('to-do items are written as task list items, together with bullets', () {
    final md = _md([
      _b(BlockType.heading1, 'Title'),
      _b(BlockType.todoItem, 'buy milk @2026-12-01'),
      _b(BlockType.todoDone, 'call Ana'),
      _b(BlockType.listItem, 'plain'),
    ]);

    expect(
      md,
      '# Title\n\n- [ ] buy milk @2026-12-01\n- [x] call Ana\n- plain\n',
    );
  });
}
