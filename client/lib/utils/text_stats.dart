import 'package:Cephal/utils/inline_styles.dart';

/// Word count, character count and reading time of some text (FR-3.27).
class TextStats {
  const TextStats({required this.words, required this.characters});

  /// Reading speed used for [readingMinutes].
  static const wordsPerMinute = 230;

  static final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _space = RegExp(r'\s+');

  final int words;

  /// Characters as they read, spaces included, style markers left out.
  final int characters;

  /// Whole minutes, at least 1 as soon as there is a word.
  int get readingMinutes =>
      words == 0 ? 0 : (words / wordsPerMinute).ceil().clamp(1, 1 << 30);

  static const empty = TextStats(words: 0, characters: 0);

  /// The stats of [texts] (one per block). Style markers are not counted.
  static TextStats of(Iterable<String> texts) {
    var words = 0;
    var characters = 0;
    for (final raw in texts) {
      final text = InlineStyles.plain(raw);
      characters += text.replaceAll('\n', '').runes.length;
      for (final token in text.split(_space)) {
        if (_word.hasMatch(token)) words++;
      }
    }
    return TextStats(words: words, characters: characters);
  }
}
