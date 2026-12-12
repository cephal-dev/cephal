import 'package:Cephal/semantic/piece_tokenizer.dart';

/// The BERT "uncased" tokenizer of bge-micro (FR-7.8): text is cleaned,
/// lowercased, stripped of accents and split on spaces and punctuation, then
/// each word is cut into the longest pieces found in the vocabulary
/// (`play`, `##ing`).
class WordPiece implements PieceTokenizer {
  WordPiece(List<String> vocab)
    : _ids = {for (var i = 0; i < vocab.length; i++) vocab[i]: i} {
    cls = _ids['[CLS]'] ?? (throw const FormatException('vocab: no [CLS]'));
    sep = _ids['[SEP]'] ?? (throw const FormatException('vocab: no [SEP]'));
    unk = _ids['[UNK]'] ?? (throw const FormatException('vocab: no [UNK]'));
  }

  /// One token per line, as in `vocab.txt`.
  factory WordPiece.fromVocabText(String text) {
    final lines = text.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    return WordPiece([for (final l in lines) l.trimRight()]);
  }

  final Map<String, int> _ids;
  late final int cls;
  late final int sep;
  late final int unk;

  int get vocabSize => _ids.length;

  static const _maxWordLength = 100;

  /// The ids of [text], between `[CLS]` and `[SEP]`, at most [maxLength] in
  /// all (the end of a long text is left out).
  @override
  List<int> encode(String text, {int maxLength = 256}) {
    final out = <int>[cls];
    for (final word in basicTokens(text)) {
      for (final id in _pieces(word)) {
        if (out.length >= maxLength - 1) break;
        out.add(id);
      }
      if (out.length >= maxLength - 1) break;
    }
    out.add(sep);
    return out;
  }

  Iterable<int> _pieces(String word) sync* {
    if (word.length > _maxWordLength) {
      yield unk;
      return;
    }
    final pieces = <int>[];
    var start = 0;
    while (start < word.length) {
      var end = word.length;
      int? found;
      while (start < end) {
        final piece =
            start > 0
                ? '##${word.substring(start, end)}'
                : word.substring(0, end);
        found = _ids[piece];
        if (found != null) break;
        end--;
      }
      if (found == null) {
        yield unk;
        return;
      }
      pieces.add(found);
      start = end;
    }
    yield* pieces;
  }

  static final _control = RegExp(r'[\p{Cc}\p{Cf}]', unicode: true);
  static final _space = RegExp(r'[\s\p{Zs}]+', unicode: true);
  static final _punct = RegExp(r'\p{P}', unicode: true);
  static final _marks = RegExp(r'\p{Mn}', unicode: true);

  /// The words of [text] as BERT's basic tokenizer gives them.
  static List<String> basicTokens(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0 || rune == 0xfffd) continue;
      if (rune < 128) {
        // ASCII, most of the text: no pattern to run.
        if (rune == 9 || rune == 10 || rune == 13) {
          buffer.writeCharCode(32);
        } else if (rune >= 32 && rune != 127) {
          buffer.writeCharCode(rune);
        }
        continue;
      }
      final ch = String.fromCharCode(rune);
      if (_control.hasMatch(ch)) {
        continue;
      } else if (_isCjk(rune)) {
        buffer
          ..write(' ')
          ..write(ch)
          ..write(' ');
      } else {
        buffer.write(ch);
      }
    }
    final out = <String>[];
    for (final raw in buffer.toString().split(_space)) {
      if (raw.isEmpty) continue;
      final word = stripAccents(raw.toLowerCase());
      var current = StringBuffer();
      for (final rune in word.runes) {
        final ch = String.fromCharCode(rune);
        if (rune < 128 ? _isAsciiPunctuation(rune) : _isPunctuation(rune, ch)) {
          if (current.isNotEmpty) out.add(current.toString());
          current = StringBuffer();
          out.add(ch);
        } else {
          current.write(ch);
        }
      }
      if (current.isNotEmpty) out.add(current.toString());
    }
    return out;
  }

  static bool _isAsciiPunctuation(int rune) =>
      (rune >= 33 && rune <= 47) ||
      (rune >= 58 && rune <= 64) ||
      (rune >= 91 && rune <= 96) ||
      (rune >= 123 && rune <= 126);

  static bool _isPunctuation(int rune, String ch) =>
      _isAsciiPunctuation(rune) || _punct.hasMatch(ch);

  static bool _isCjk(int r) =>
      (r >= 0x4E00 && r <= 0x9FFF) ||
      (r >= 0x3400 && r <= 0x4DBF) ||
      (r >= 0x20000 && r <= 0x2A6DF) ||
      (r >= 0x2A700 && r <= 0x2B73F) ||
      (r >= 0x2B740 && r <= 0x2B81F) ||
      (r >= 0x2B820 && r <= 0x2CEAF) ||
      (r >= 0xF900 && r <= 0xFAFF) ||
      (r >= 0x2F800 && r <= 0x2FA1F);

  /// Accented Latin letters without their accent, as Unicode decomposition
  /// (NFD) followed by dropping the marks would give. Dart has no NFD, so
  /// the common precomposed letters are listed here.
  static String stripAccents(String s) {
    if (s.codeUnits.every((c) => c < 0xC0)) return s;
    final out = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      final plain = _fold[ch];
      if (plain != null) {
        out.write(plain);
      } else if (!_marks.hasMatch(ch)) {
        out.write(ch);
      }
    }
    return out.toString();
  }

  static final Map<String, String> _fold = () {
    const groups = {
      'a': 'àáâãäåāăą',
      'c': 'çćĉċč',
      'd': 'ď',
      'e': 'èéêëēĕėęě',
      'g': 'ĝğġģ',
      'h': 'ĥ',
      'i': 'ìíîïĩīĭįı',
      'j': 'ĵ',
      'k': 'ķ',
      'l': 'ĺļľ',
      'n': 'ñńņňǹ',
      'o': 'òóôõöōŏő',
      'r': 'ŕŗř',
      's': 'śŝşšș',
      't': 'ţťț',
      'u': 'ùúûüũūŭůűų',
      'w': 'ŵ',
      'y': 'ýÿŷ',
      'z': 'źżž',
    };
    return {
      for (final MapEntry(:key, :value) in groups.entries)
        for (final rune in value.runes) String.fromCharCode(rune): key,
    };
  }();
}
