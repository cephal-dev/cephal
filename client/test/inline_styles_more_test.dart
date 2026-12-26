import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/paste.dart';
import 'package:Cephal/semantic/semantic_text.dart';
import 'package:Cephal/utils/inline_styles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

// Strikethrough, highlight and named links (FR-3.26).

List<(int, int, String)> _runs(String text) => [
  for (final s in InlineStyles.parse(text))
    (
      s.start,
      s.end,
      [
        if (s.bold) 'b',
        if (s.italic) 'i',
        if (s.code) 'c',
        if (s.strike) 's',
        if (s.highlight) 'h',
        if (s.isLink) 'l',
      ].join(),
    ),
];

TextEditingValue _value(String text, int start, [int? end]) => TextEditingValue(
  text: text,
  selection: TextSelection(baseOffset: start, extentOffset: end ?? start),
);

void main() {
  group('parse', () {
    test('strikethrough and highlight', () {
      expect(_runs('a ~~b~~ c'), [(2, 7, 's')]);
      expect(_runs('a ==b c== d'), [(2, 9, 'h')]);
      expect(_runs('~~**both**~~'), [(0, 12, 's'), (2, 10, 'b')]);
    });

    test('a comparison or a lone marker is not a style', () {
      expect(_runs('if a == b and c == d'), isEmpty);
      expect(_runs('~~ nothing ~~'), isEmpty);
      expect(_runs('approx ~5 and ~~'), isEmpty);
    });

    test('a named link', () {
      const text = 'see [the guide](https://example.com/a_b?x=1) now';
      final spans = InlineStyles.parse(text);
      expect(spans, hasLength(1));
      final link = spans.single;
      expect(link.url, 'https://example.com/a_b?x=1');
      expect(text.substring(link.contentStart, link.contentEnd), 'the guide');
      expect(link.start, 4);
      expect(link.end, text.indexOf(' now'));
    });

    test('a named link can hold styles, its address cannot', () {
      expect(_runs('[**bold** name](https://x.org/**a**)'), [
        (0, 36, 'l'),
        (1, 9, 'b'),
      ]);
    });

    test('images, note links and other schemes are not named links', () {
      expect(_runs('![alt](https://x.org/a.png)'), isEmpty);
      expect(_runs('[[Note]](https://x.org)'), isEmpty);
      expect(_runs('[mail](mailto:a@b.c)'), isEmpty);
      expect(_runs('[file](notes/a.md)'), isEmpty);
    });

    test('code keeps its markers as text', () {
      expect(_runs('`~~a~~ [b](https://x.org)`'), [(0, 26, 'c')]);
    });

    test('linkAt finds the address anywhere in the link', () {
      const text = 'a [b](https://x.org) c';
      expect(InlineStyles.linkAt(text, 0), isNull);
      expect(InlineStyles.linkAt(text, 2), 'https://x.org');
      expect(InlineStyles.linkAt(text, 3), 'https://x.org');
      expect(InlineStyles.linkAt(text, 19), 'https://x.org');
      expect(InlineStyles.linkAt(text, 20), isNull);
    });
  });

  group('toggle', () {
    test('wraps and unwraps strikethrough and highlight', () {
      final struck = InlineStyles.toggle(
        _value('a word here', 2, 6),
        InlineStyles.strike,
      );
      expect(struck.text, 'a ~~word~~ here');
      expect(
        struck.selection,
        const TextSelection(baseOffset: 4, extentOffset: 8),
      );
      final back = InlineStyles.toggle(struck, InlineStyles.strike);
      expect(back.text, 'a word here');

      final marked = InlineStyles.toggle(
        _value('a word here', 2, 6),
        InlineStyles.highlight,
      );
      expect(marked.text, 'a ==word== here');
      expect(
        InlineStyles.toggle(marked, InlineStyles.highlight).text,
        'a word here',
      );
    });

    test('an empty selection gets a pair of markers', () {
      final value = InlineStyles.toggle(_value('ab', 1), InlineStyles.strike);
      expect(value.text, 'a~~~~b');
      expect(value.selection, const TextSelection.collapsed(offset: 3));
    });
  });

  group('paste', () {
    test('a web address pasted over words makes a named link', () {
      expect(
        InlineStyles.namedLinkFor('the guide', ' https://x.org/a '),
        '[the guide](https://x.org/a)',
      );
      expect(InlineStyles.namedLinkFor('', 'https://x.org'), isNull);
      expect(InlineStyles.namedLinkFor('two\nlines', 'https://x.org'), isNull);
      expect(
        InlineStyles.namedLinkFor('https://old.org', 'https://x.org'),
        isNull,
      );
      expect(InlineStyles.namedLinkFor('words', 'not a url'), isNull);
      expect(InlineStyles.namedLinkFor('words', 'https://x.org two'), isNull);
    });

    test('the paste formatter applies it', () {
      final formatter = PasteFormatter(onPaste: (_, _, _) => fail('no'));
      final old = _value('read the guide today', 5, 14);
      final pasted = formatter.formatEditUpdate(
        old,
        const TextEditingValue(
          text: 'read https://x.org today',
          selection: TextSelection.collapsed(offset: 18),
        ),
      );
      expect(pasted.text, 'read [the guide](https://x.org) today');
      expect(
        pasted.selection.baseOffset,
        'read [the guide](https://x.org)'.length,
      );
    });

    test('a web address pasted with nothing selected stays as is', () {
      final formatter = PasteFormatter(onPaste: (_, _, _) => fail('no'));
      const next = TextEditingValue(
        text: 'read https://x.org',
        selection: TextSelection.collapsed(offset: 18),
      );
      expect(formatter.formatEditUpdate(_value('read ', 5), next), next);
    });
  });

  test('the semantic index reads a named link as its text', () {
    expect(
      SemanticText.prepare('See ~~old~~ ==new== [the guide](https://x.org).'),
      'See old new the guide.',
    );
    // The sign that keeps a web page's # from making a tag is not read.
    expect(SemanticText.prepare('See #\u2060flutter'), 'See flutter');
  });

  group('drawing', () {
    Future<TextSpan> span(
      WidgetTester tester,
      String text, {
      int? caret,
      bool focused = false,
    }) async {
      late TextSpan result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final controller =
                  CustomTextController(HeaderState())
                    ..text = text
                    ..focused = focused;
              if (caret != null) {
                controller.selection = TextSelection.collapsed(offset: caret);
              }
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

    testWidgets('strikethrough and highlight', (tester) async {
      final root = await span(tester, 'a ~~b~~ ==c==');
      expect(styleOf(root, 'b')?.decoration, TextDecoration.lineThrough);
      expect(styleOf(root, 'c')?.backgroundColor, isNotNull);
      expect(styleOf(root, '~~')?.color, isNotNull);
    });

    testWidgets('a named link shows only its text', (tester) async {
      final root = await span(tester, 'a [b](https://x.org) c');
      expect(styleOf(root, 'b')?.decoration, TextDecoration.underline);
      expect(styleOf(root, '[')?.fontSize, lessThan(1));
      expect(styleOf(root, '](https://x.org)')?.fontSize, lessThan(1));
    });

    testWidgets('its markers show while the caret is inside', (tester) async {
      final inside = await span(
        tester,
        'a [b](https://x.org) c',
        caret: 4,
        focused: true,
      );
      expect(styleOf(inside, '](https://x.org)')?.fontSize, 16);

      final unfocused = await span(tester, 'a [b](https://x.org) c', caret: 4);
      expect(styleOf(unfocused, '](https://x.org)')?.fontSize, lessThan(1));

      final after = await span(
        tester,
        'a [b](https://x.org) c',
        caret: 20,
        focused: true,
      );
      expect(styleOf(after, '](https://x.org)')?.fontSize, lessThan(1));
    });
  });
}
