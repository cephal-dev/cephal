import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/list.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:flutter_test/flutter_test.dart';

Block _block(String id, String? parentId, double order, BlockType type) {
  final now = DateTime(2026, 1, 1);
  return Block(
    id: id,
    parentId: parentId,
    type: type,
    order: order,
    createdAt: now,
    updatedAt: now,
  );
}

BlockContent _content(String blockId, String? text) {
  final now = DateTime(2026, 1, 1);
  return BlockContent(
    id: 'c-$blockId',
    blockId: blockId,
    content: text,
    createdAt: now,
    updatedAt: now,
  );
}

TextEditingValue _typed(String text) => TextEditingValue(text: text);

void main() {
  group('BlockNode.buildRootNodes', () {
    test('builds a tree and sorts roots and children by order', () {
      final blocks = [
        _block('p2', 'n1', 2, BlockType.paragraph),
        _block('n2', null, 2, BlockType.note),
        _block('p1', 'n1', 1, BlockType.paragraph),
        _block('n1', null, 1, BlockType.note),
      ];
      final contents = [for (final b in blocks) _content(b.id, b.id)];

      final roots = BlockNode.buildRootNodes(blocks, contents);

      expect(roots.map((n) => n.id), ['n1', 'n2']);
      expect(roots.first.children!.map((n) => n.id), ['p1', 'p2']);
      expect(roots.last.children, isNull);
    });

    test('uses rootParentId to select the roots (notes inside a folder)', () {
      final blocks = [
        _block('f1', null, 1, BlockType.folder),
        _block('n1', 'f1', 1, BlockType.note),
      ];
      final contents = [for (final b in blocks) _content(b.id, null)];

      final roots = BlockNode.buildRootNodes(
        blocks,
        contents,
        rootParentId: 'f1',
      );

      expect(roots.map((n) => n.id), ['n1']);
    });

    test('throws when a block has no content', () {
      final blocks = [_block('n1', null, 1, BlockType.note)];

      expect(
        () => BlockNode.buildRootNodes(blocks, const []),
        throwsException,
      );
    });
  });

  group('BlockNode factories', () {
    test('NoteFromScratch creates a note with one heading1 child', () {
      final note = BlockNode.NoteFromScratch(3, parentId: 'f1');

      expect(note.type, BlockType.note);
      expect(note.parentId, 'f1');
      expect(note.order, 3.0);
      expect(note.children!.single.type, BlockType.heading1);
    });

    test('generated ids are unique', () {
      final a = BlockNode.paragraphFromScratch(0);
      final b = BlockNode.paragraphFromScratch(0);

      expect(a.id, isNot(b.id));
      expect(a.blockContent.blockId, a.id);
    });
  });

  group('BlockNode.hasNoText', () {
    test('a new note has no text', () {
      expect(BlockNode.NoteFromScratch(0).hasNoText, isTrue);
    });

    test('spaces only count as empty', () {
      final note = BlockNode.NoteFromScratch(0);
      note.children!.first.blockContent.content = '  \n ';

      expect(note.hasNoText, isTrue);
    });

    test('any text in any block counts', () {
      final note = BlockNode.NoteFromScratch(0);
      note.children!.add(BlockNode.paragraphFromScratch(1));
      note.children!.last.blockContent.content = 'hello';

      expect(note.hasNoText, isFalse);
    });
  });

  group('BlockContent.merge', () {
    test('appends non-empty content', () {
      final a = _content('a', 'Hello ');
      a.merge(_content('b', 'world'));

      expect(a.content, 'Hello world');
    });

    test('ignores empty or null content', () {
      final a = _content('a', 'Hello');
      a.merge(_content('b', ''));
      a.merge(_content('c', null));

      expect(a.content, 'Hello');
    });
  });

  group('HFormatter', () {
    test('strips "# ", "## ", "### " and sets the heading level', () {
      final state = HeaderState();
      final formatter = HFormatter(state);

      expect(formatter.formatEditUpdate(_typed(''), _typed('# Title')).text,
          'Title');
      expect(state.header, 1);

      formatter.formatEditUpdate(_typed(''), _typed('## Title'));
      expect(state.header, 2);

      formatter.formatEditUpdate(_typed(''), _typed('### Title'));
      expect(state.header, 3);
    });

    test('resets to paragraph when the text becomes empty', () {
      final state = HeaderState()..header = 2;

      HFormatter(state).formatEditUpdate(_typed('a'), _typed(''));

      expect(state.header, 0);
    });

    test('keeps the heading level when emptied if told to (note title)', () {
      final state = HeaderState()..header = 1;
      final formatter = HFormatter(state, keepLevelWhenEmpty: () => true);

      final result = formatter.formatEditUpdate(_typed('a'), _typed(''));

      expect(result.text, '');
      expect(state.header, 1);
    });

    test('leaves other text untouched', () {
      final state = HeaderState();

      final result = HFormatter(state).formatEditUpdate(
        _typed(''),
        _typed('#nospace'),
      );

      expect(result.text, '#nospace');
      expect(state.header, 0);
    });
  });

  group('ListFormatter', () {
    test('strips "- " and flags a list item', () {
      final state = ListState();

      final result = ListFormatter(state).formatEditUpdate(
        _typed(''),
        _typed('- item'),
      );

      expect(result.text, 'item');
      expect(state.isList, 1);
    });

    test('resets when the text becomes empty', () {
      final state = ListState()..isList = 1;

      ListFormatter(state).formatEditUpdate(_typed('a'), _typed(''));

      expect(state.isList, 0);
    });
  });
}
