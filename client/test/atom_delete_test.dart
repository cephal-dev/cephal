import 'package:Cephal/editor/formatters/atom_delete.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _v(String text, int cursor) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: cursor),
);

void main() {
  final formatter = AtomDeleteFormatter();

  group('Backspace', () {
    test('right after a link deletes the whole link', () {
      final result = formatter.formatEditUpdate(
        _v('see [[Note A]]', 14),
        _v('see [[Note A]', 13),
      );

      expect(result.text, 'see ');
      expect(result.selection.baseOffset, 4);
    });

    test('right after a block reference deletes the whole reference', () {
      final result = formatter.formatEditUpdate(
        _v('x ((abc-123)) y', 13),
        _v('x ((abc-123) y', 12),
      );

      expect(result.text, 'x  y');
      expect(result.selection.baseOffset, 2);
    });

    test('inside a link is a normal deletion', () {
      final result = formatter.formatEditUpdate(
        _v('[[Note A]]', 7),
        _v('[[NoteA]]', 6),
      );

      expect(result.text, '[[NoteA]]');
    });

    test('after plain text is a normal deletion', () {
      final result = formatter.formatEditUpdate(
        _v('[[A]] hi', 8),
        _v('[[A]] h', 7),
      );

      expect(result.text, '[[A]] h');
    });
  });

  group('Delete', () {
    test('right before a link deletes the whole link', () {
      final result = formatter.formatEditUpdate(
        _v('a [[B]] c', 2),
        _v('a [B]] c', 2),
      );

      expect(result.text, 'a  c');
      expect(result.selection.baseOffset, 2);
    });
  });

  test('a selection being deleted or typing is left alone', () {
    expect(
      formatter.formatEditUpdate(_v('[[A]]', 5), _v('[[A]]x', 6)).text,
      '[[A]]x',
    );
    expect(
      formatter
          .formatEditUpdate(
            const TextEditingValue(
              text: '[[A]]',
              selection: TextSelection(baseOffset: 0, extentOffset: 5),
            ),
            _v('', 0),
          )
          .text,
      '',
    );
  });

  group('BlockParser atoms', () {
    test('wholeBlockRef only matches a block that is just one reference', () {
      expect(BlockParser.wholeBlockRef(' ((abc-1)) '), 'abc-1');
      expect(BlockParser.wholeBlockRef('see ((abc-1))'), isNull);
      expect(BlockParser.wholeBlockRef('((a)) ((b))'), isNull);
      expect(BlockParser.wholeBlockRef(''), isNull);
    });
  });
}
