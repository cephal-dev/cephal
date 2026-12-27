import 'package:Cephal/utils/block_parser.dart';

/// How the text of a block is read by the semantic index (FR-7.8). Plain
/// Dart, so tools can use it too.
class SemanticText {
  SemanticText._();

  static final _link = RegExp(r'\[\[([^\]\n]+)\]\]');
  static final _ref = RegExp(r'\(\([A-Za-z0-9-]+\)\)');
  static final _tag = RegExp(r'#([\p{L}\p{N}_/-]+)', unicode: true);
  static final _namedLink = RegExp(
    r'\[([^\[\]\n]+)\]\('
    '${BlockParser.linkAddress}'
    r'\)',
  );
  static final _markers = RegExp(r'\*{1,3}|`|~~|==');
  static final _spaces = RegExp(r'\s+');

  /// The text of a block as the model reads it: links as their title, tags
  /// as words, named links as their text, references and style markers left
  /// out.
  static String prepare(String text) =>
      text
          .replaceAll(BlockParser.tagBreak, '')
          .replaceAllMapped(_link, (m) => m.group(1)!)
          .replaceAllMapped(_namedLink, (m) => m.group(1)!)
          .replaceAll(_ref, ' ')
          .replaceAllMapped(_tag, (m) => m.group(1)!.replaceAll('/', ' '))
          .replaceAll(_markers, '')
          .replaceAll(_spaces, ' ')
          .trim();

  static final _letters = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// At least three letters or digits: a lone emoji or `-` says nothing.
  static bool worthEmbedding(String text) =>
      _letters.allMatches(text).length >= 3;
}
