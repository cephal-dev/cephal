import 'package:Cephal/l10n/app_localizations_en.dart';
import 'package:Cephal/editor/formatters/block_kind.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:Cephal/editor/formatters/list.dart';
import 'package:Cephal/editor/slash_commands.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/utils/markdown_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _v(String text) => TextEditingValue(text: text);

void main() {
  group('KindFormatter', () {
    late KindState state;
    late KindFormatter formatter;

    setUp(() {
      state = KindState();
      formatter = KindFormatter(state);
    });

    test('"> " makes a quote and is removed', () {
      final result = formatter.formatEditUpdate(_v(''), _v('> '));

      expect(state.kind, BlockType.quote);
      expect(result.text, '');
    });

    test('"1. " (any number) makes a numbered item', () {
      expect(formatter.formatEditUpdate(_v(''), _v('1. hi')).text, 'hi');
      expect(state.kind, BlockType.numberedItem);

      state.kind = null;
      formatter.formatEditUpdate(_v(''), _v('12. '));
      expect(state.kind, BlockType.numberedItem);
    });

    test('three backticks make a code block and drop the language', () {
      final result = formatter.formatEditUpdate(_v(''), _v('```dart'));

      expect(state.kind, BlockType.code);
      expect(result.text, '');
    });

    test('other text is left alone', () {
      for (final text in [
        'hello',
        '>no space',
        '1.no space',
        '`one`',
        '1 . x',
      ]) {
        state.kind = null;
        expect(formatter.formatEditUpdate(_v(''), _v(text)).text, text);
        expect(state.kind, isNull);
      }
    });

    test('a disabled formatter (code, title) does nothing', () {
      final off = KindFormatter(state, disabled: () => true);

      expect(off.formatEditUpdate(_v(''), _v('> x')).text, '> x');
      expect(state.kind, isNull);
    });
  });

  test('headings and bullets are not recognised inside code', () {
    final header = HeaderState();
    final list = ListState();

    final h = HFormatter(header, disabled: () => true);
    final l = ListFormatter(list, disabled: () => true);

    expect(h.formatEditUpdate(_v(''), _v('# comment')).text, '# comment');
    expect(l.formatEditUpdate(_v(''), _v('- item')).text, '- item');
    expect(header.isHeader, 0);
    expect(list.isList, 0);
  });

  group('SlashCommand.filter', () {
    final l10n = AppLocalizationsEn();
    List<String> labels(String q) => [
      for (final c in SlashCommand.filter(q, l10n)) c.label(l10n),
    ];

    test('no query lists every command', () {
      expect(SlashCommand.filter('', l10n), SlashCommand.all);
    });

    test('matches the label start, ignoring case', () {
      expect(labels('QUO'), ['Quote']);
      expect(labels('head'), ['Heading 1', 'Heading 2', 'Heading 3']);
    });

    test('matches keywords', () {
      expect(labels('h2'), ['Heading 2']);
      expect(labels('snippet'), ['Code']);
    });

    test('finds a word inside a label too', () {
      expect(labels('ered'), ['Numbered list']);
      expect(labels('list'), ['Bulleted list', 'Numbered list']);
    });

    test('nothing matches gibberish', () {
      expect(SlashCommand.filter('zzzz', l10n), isEmpty);
    });

    test('image, PDF, file, voice and secret put a block of their own', () {
      expect(
        [
          for (final c in SlashCommand.all)
            if (c.isMedia) c.type,
        ],
        [
          BlockType.image,
          BlockType.document,
          BlockType.file,
          BlockType.audio,
          BlockType.vaultRef,
        ],
      );
    });
  });

  group('MarkdownExporter with the new blocks', () {
    BlockNode b(BlockType type, String text) {
      final n = BlockNode.paragraphFromScratch(0);
      n.type = type;
      n.blockContent.content = text;
      return n;
    }

    test('numbered items count up and restart after another block', () {
      final md = MarkdownExporter.note([
        b(BlockType.heading1, 'T'),
        b(BlockType.numberedItem, 'a'),
        b(BlockType.numberedItem, 'b'),
        b(BlockType.paragraph, 'x'),
        b(BlockType.numberedItem, 'c'),
      ]);

      expect(md, '# T\n\n1. a\n2. b\n\nx\n\n1. c\n');
    });

    test('code is fenced and a quote is prefixed', () {
      final md = MarkdownExporter.note([
        b(BlockType.heading1, 'T'),
        b(BlockType.code, 'a = 1\nb = 2'),
        b(BlockType.quote, 'said'),
      ]);

      expect(md, '# T\n\n```\na = 1\nb = 2\n```\n\n> said\n');
    });
  });
}
