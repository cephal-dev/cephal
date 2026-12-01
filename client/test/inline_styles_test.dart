import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// (start, end, kinds) of each run, for short expectations.
List<(int, int, String)> _runs(String text) => [
  for (final s in InlineStyles.parse(text))
    (
      s.start,
      s.end,
      [if (s.bold) 'b', if (s.italic) 'i', if (s.code) 'c'].join(),
    ),
];

TextEditingValue _value(String text, int start, [int? end]) => TextEditingValue(
  text: text,
  selection: TextSelection(baseOffset: start, extentOffset: end ?? start),
);

void main() {
  group('InlineStyles.parse', () {
    test('finds bold, italic and code', () {
      expect(_runs('a **b** c'), [(2, 7, 'b')]);
      expect(_runs('a *b* c'), [(2, 5, 'i')]);
      expect(_runs('a `b` c'), [(2, 5, 'c')]);
      expect(_runs('***both***'), [(0, 10, 'bi')]);
    });

    test('several runs, in order', () {
      expect(_runs('**a** and *b* or `c`'), [
        (0, 5, 'b'),
        (10, 13, 'i'),
        (17, 20, 'c'),
      ]);
    });

    test('italic inside bold', () {
      expect(_runs('**a *b* c**'), [(0, 11, 'b'), (4, 7, 'i')]);
    });

    test('nothing is styled inside code', () {
      expect(_runs('`**not bold**`'), [(0, 14, 'c')]);
    });

    test('stars that are not markers stay as typed', () {
      expect(_runs('2*3*4'), isEmpty);
      expect(_runs('a * b * c'), isEmpty);
      expect(_runs('** not bold**'), isEmpty);
      expect(_runs('****'), isEmpty);
      expect(_runs('**'), isEmpty);
      expect(_runs('``'), isEmpty);
    });

    test('a run does not cross lines for code', () {
      expect(_runs('`a\nb`'), isEmpty);
    });

    test('markers and content offsets', () {
      final s = InlineStyles.parse('x **ab** y').single;
      expect(s.contentStart, 4);
      expect(s.contentEnd, 6);
      expect(s.isMarker(2), isTrue);
      expect(s.isMarker(4), isFalse);
      expect(s.isContent(5), isTrue);
      expect(s.isMarker(7), isTrue);
    });
  });

  group('InlineStyles.toggle', () {
    test('wraps the selection and keeps it on the text', () {
      final v = InlineStyles.toggle(
        _value('a word b', 2, 6),
        InlineStyles.bold,
      );
      expect(v.text, 'a **word** b');
      expect(v.selection, const TextSelection(baseOffset: 4, extentOffset: 8));
    });

    test('takes the markers away when the selection is already styled', () {
      final v = InlineStyles.toggle(
        _value('a **word** b', 4, 8),
        InlineStyles.bold,
      );
      expect(v.text, 'a word b');
      expect(v.selection, const TextSelection(baseOffset: 2, extentOffset: 6));
    });

    test('italic inside bold is added, not mistaken for a match', () {
      final v = InlineStyles.toggle(
        _value('**word**', 2, 6),
        InlineStyles.italic,
      );
      expect(v.text, '***word***');
      final back = InlineStyles.toggle(v, InlineStyles.italic);
      expect(back.text, '**word**');
      final noBold = InlineStyles.toggle(v, InlineStyles.bold);
      expect(noBold.text, '*word*');
    });

    test('bold around italic text', () {
      final v = InlineStyles.toggle(_value('*word*', 1, 5), InlineStyles.bold);
      expect(v.text, '***word***');
    });

    test('code', () {
      final v = InlineStyles.toggle(
        _value('run ls now', 4, 6),
        InlineStyles.code,
      );
      expect(v.text, 'run `ls` now');
      expect(InlineStyles.toggle(v, InlineStyles.code).text, 'run ls now');
    });

    test('no selection inserts a pair with the caret inside', () {
      final v = InlineStyles.toggle(_value('ab', 1), InlineStyles.bold);
      expect(v.text, 'a****b');
      expect(v.selection, const TextSelection.collapsed(offset: 3));
    });
  });

  group('drawing', () {
    Future<TextSpan> span(WidgetTester tester, String text) async {
      late TextSpan result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final controller = CustomTextController(HeaderState())
                ..text = text;
              result = controller.buildTextSpan(
                context: context,
                style: const TextStyle(fontSize: 16),
                withComposing: false,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      return result;
    }

    TextStyle? styleOf(TextSpan root, String piece) {
      for (final child in root.children ?? const <InlineSpan>[]) {
        if (child is TextSpan && child.text == piece) return child.style;
      }
      return null;
    }

    testWidgets('bold text is bold and its markers are faint', (tester) async {
      final root = await span(tester, 'a **b** c');
      expect(styleOf(root, 'b')?.fontWeight, FontWeight.w700);
      final marker = styleOf(root, '**');
      expect(marker, isNotNull);
      expect(marker!.color, isNotNull);
      expect(styleOf(root, 'a ')?.fontWeight, isNull);
    });

    testWidgets('a link in italic keeps its colour', (tester) async {
      final root = await span(tester, '*see [[Note]]*');
      final link = styleOf(root, '[[Note]]');
      expect(link?.fontStyle, FontStyle.italic);
      expect(link?.decoration, TextDecoration.underline);
    });

    testWidgets('a tag inside code is plain code', (tester) async {
      final root = await span(tester, '`#include`');
      final code = styleOf(root, '#include');
      expect(code?.fontFamily, 'monospace');
      expect(code?.color, isNull);
    });

    testWidgets('a code block is drawn as typed', (tester) async {
      late TextSpan result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final controller =
                  CustomTextController(HeaderState())
                    ..plain = true
                    ..text = '**x**';
              result = controller.buildTextSpan(
                context: context,
                withComposing: false,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      expect(result.children, isNull);
      expect(result.text, '**x**');
    });
  });
}
