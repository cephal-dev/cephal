import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/semantic/piece_tokenizer.dart';
import 'package:characters/characters.dart';

/// The SentencePiece "unigram" tokenizer of granite-embedding (FR-7.8), read
/// from the Hugging Face `tokenizer.json` of an XLM-RoBERTa model, and
/// computed as the `tokenizers` library does, so that the ids, and so the
/// vectors, are the ones the model was trained with:
///
/// 1. the text is normalized by SentencePiece's precompiled table (NFKC and
///    a few more rules), then runs of spaces become one;
/// 2. each space becomes `▁`, one is put in front, and the text is cut
///    before each `▁` into words;
/// 3. each word is cut into the pieces whose scores add up to the most
///    (Viterbi); a character no piece covers is `<unk>`, and unknown
///    characters in a row make one `<unk>`.
///
/// Special tokens written in the text (`<s>`, `<mask>`…) are those tokens,
/// as in `tokenizers`; the text between them is read as above.
class Unigram implements PieceTokenizer {
  Unigram._(
    this._ids,
    this._scores,
    this._maxPieceLength,
    this._unkScore,
    this._normalizer,
    this.bos,
    this.eos,
    this.unk,
    this._added,
  );

  /// Throws [FormatException] when [json] is not a tokenizer of this kind.
  factory Unigram.fromJson(String json) {
    final Object? root;
    try {
      root = jsonDecode(json);
    } on FormatException {
      throw const FormatException('tokenizer: not JSON');
    }
    if (root is! Map<String, dynamic>) {
      throw const FormatException('tokenizer: not an object');
    }
    final model = root['model'];
    if (model is! Map<String, dynamic> || model['type'] != 'Unigram') {
      throw const FormatException('tokenizer: not a Unigram model');
    }
    final vocab = model['vocab'] as List;
    final ids = <String, int>{};
    final scores = Float64List(vocab.length);
    var maxLength = 1;
    var minScore = double.infinity;
    for (var i = 0; i < vocab.length; i++) {
      final entry = vocab[i] as List;
      final piece = entry[0] as String;
      final score = (entry[1] as num).toDouble();
      ids[piece] = i;
      scores[i] = score;
      if (score < minScore) minScore = score;
      final length = piece.runes.length;
      if (length > maxLength) maxLength = length;
    }
    final unk = model['unk_id'] as int;
    // The special tokens, found in the text before anything else; `lstrip`
    // and `rstrip` take the spaces beside them.
    final added = <String>[];
    for (final token in (root['added_tokens'] as List? ?? const [])) {
      final t = token as Map<String, dynamic>;
      final content = t['content'] as String;
      if (!ids.containsKey(content)) continue;
      added.add(
        '${t['lstrip'] == true ? r'\s*' : ''}${RegExp.escape(content)}'
        '${t['rstrip'] == true ? r'\s*' : ''}',
      );
    }
    int special(String piece) =>
        ids[piece] ?? (throw FormatException('tokenizer: no $piece'));
    return Unigram._(
      ids,
      scores,
      maxLength,
      // As `tokenizers`: the lowest score minus 10.
      minScore - 10,
      _Normalizer.fromJson(root['normalizer']),
      special('<s>'),
      special('</s>'),
      unk,
      added.isEmpty ? null : RegExp(added.join('|')),
    );
  }

  final Map<String, int> _ids;
  final Float64List _scores;
  final int _maxPieceLength;
  final double _unkScore;
  final _Normalizer _normalizer;
  final RegExp? _added;

  /// `<s>`, which starts every sequence (its vector is the sentence's).
  final int bos;

  /// `</s>`, which ends it.
  final int eos;
  final int unk;

  int get vocabSize => _scores.length;

  static const _space = '▁';

  /// The ids of [text] between `<s>` and `</s>`, at most [maxLength] in all
  /// (the end of a long text is left out, as `tokenizers` truncates).
  @override
  List<int> encode(String text, {int maxLength = 256}) {
    final out = <int>[bos];
    for (final id in _encode(text)) {
      if (out.length >= maxLength - 1) break;
      out.add(id);
    }
    out.add(eos);
    return out;
  }

  /// The pieces of [text], without `<s>` and `</s>`: for tests and tools.
  List<String> pieces(String text) {
    final byId = {for (final e in _ids.entries) e.value: e.key};
    return [for (final id in _encode(text)) byId[id]!];
  }

  /// The ids of [text], lazily: a long text is only read as far as needed.
  Iterable<int> _encode(String text) sync* {
    final added = _added;
    var start = 0;
    if (added != null) {
      for (final m in added.allMatches(text)) {
        for (final word in words(text.substring(start, m.start))) {
          yield* _encodeWord(word);
        }
        yield _ids[m[0]!.trim()]!;
        start = m.end;
      }
    }
    for (final word in words(text.substring(start))) {
      yield* _encodeWord(word);
    }
  }

  /// Steps 1 and 2: the normalized text cut into words, each starting with
  /// `▁` (Metaspace, `add_prefix_space`).
  Iterable<String> words(String text) sync* {
    var normalized = _normalizer.normalize(text).replaceAll(' ', _space);
    if (normalized.isEmpty) return;
    if (!normalized.startsWith(_space)) normalized = '$_space$normalized';
    var start = 0;
    for (var i = 1; i <= normalized.length; i++) {
      if (i == normalized.length || normalized.startsWith(_space, i)) {
        yield normalized.substring(start, i);
        start = i;
      }
    }
  }

  /// Step 3, the best split of one word, as `Unigram::encode_optimized`.
  List<int> _encodeWord(String word) {
    final chars = word.runes.toList();
    final n = chars.length;
    final best = Float64List(n + 1);
    final from = Int32List(n + 1)..fillRange(0, n + 1, -1);
    final ids = Int32List(n + 1);
    from[0] = 0;
    for (var start = 0; start < n; start++) {
      if (from[start] < 0) continue;
      final before = best[start];
      var single = false;
      final longest = n - start < _maxPieceLength ? n - start : _maxPieceLength;
      for (var length = 1; length <= longest; length++) {
        final id = _ids[String.fromCharCodes(chars, start, start + length)];
        if (id == null) continue;
        final end = start + length;
        final score = before + _scores[id];
        if (from[end] < 0 || score > best[end]) {
          best[end] = score;
          from[end] = start;
          ids[end] = id;
        }
        if (length == 1) single = true;
      }
      if (!single) {
        final end = start + 1;
        final score = before + _unkScore;
        if (from[end] < 0 || score > best[end]) {
          best[end] = score;
          from[end] = start;
          ids[end] = unk;
        }
      }
    }
    final out = <int>[];
    for (var end = n; end > 0; end = from[end]) {
      final id = ids[end];
      // Unknown characters in a row make one `<unk>`.
      if (id == unk && out.isNotEmpty && out.last == unk) continue;
      out.add(id);
    }
    return out.reversed.toList();
  }
}

/// SentencePiece's precompiled normalization (`Precompiled` in `tokenizers`)
/// followed by `Replace(" {2,}", " ")`.
class _Normalizer {
  _Normalizer(this._trie, this._normalized);

  factory _Normalizer.fromJson(Object? json) {
    if (json is! Map<String, dynamic> || json['type'] != 'Sequence') {
      throw const FormatException('tokenizer: unexpected normalizer');
    }
    Uint32List? trie;
    Uint8List? normalized;
    var spaces = false;
    for (final step in json['normalizers'] as List) {
      final s = step as Map<String, dynamic>;
      switch (s['type']) {
        case 'Precompiled':
          final bytes = base64.decode(s['precompiled_charsmap'] as String);
          final data = ByteData.sublistView(bytes);
          final trieBytes = data.getUint32(0, Endian.little);
          final units = trieBytes ~/ 4;
          trie = Uint32List(units);
          for (var i = 0; i < units; i++) {
            trie[i] = data.getUint32(4 + i * 4, Endian.little);
          }
          normalized = Uint8List.sublistView(bytes, 4 + trieBytes);
        case 'Replace':
          final pattern = s['pattern'] as Map<String, dynamic>;
          if (pattern['Regex'] != ' {2,}' || s['content'] != ' ') {
            throw const FormatException('tokenizer: unexpected Replace');
          }
          spaces = true;
        default:
          throw FormatException('tokenizer: unexpected ${s['type']}');
      }
    }
    if (trie == null || normalized == null || !spaces) {
      throw const FormatException('tokenizer: unexpected normalizer');
    }
    return _Normalizer(trie, normalized);
  }

  final Uint32List _trie;
  final Uint8List _normalized;

  static final _spaces = RegExp(' {2,}');

  String normalize(String text) {
    final out = StringBuffer();
    // By grapheme, as `tokenizers` does: a grapheme shorter than six bytes
    // is looked up whole, else (or when it has no rule) each character.
    for (final grapheme in text.characters) {
      final bytes = utf8.encode(grapheme);
      if (bytes.length < 6) {
        final rule = _transform(bytes);
        if (rule != null) {
          out.write(rule);
          continue;
        }
      }
      for (final rune in grapheme.runes) {
        final char = String.fromCharCode(rune);
        out.write(_transform(utf8.encode(char)) ?? char);
      }
    }
    return out.toString().replaceAll(_spaces, ' ');
  }

  /// The replacement of the first (shortest) key that starts [bytes], as
  /// `Precompiled::transform`; null when no key does.
  String? _transform(List<int> bytes) {
    final value = _firstPrefix(bytes);
    if (value == null) return null;
    var end = value;
    while (end < _normalized.length && _normalized[end] != 0) {
      end++;
    }
    return utf8.decode(
      Uint8List.sublistView(_normalized, value, end),
      allowMalformed: true,
    );
  }

  /// darts-clone's `commonPrefixSearch`, stopped at the first match.
  int? _firstPrefix(List<int> key) {
    var pos = 0;
    var unit = _trie[pos];
    pos ^= _offset(unit);
    for (final c in key) {
      if (c == 0) break;
      pos ^= c;
      if (pos >= _trie.length) return null;
      unit = _trie[pos];
      if (_label(unit) != c) return null;
      pos ^= _offset(unit);
      if (_hasLeaf(unit)) return _trie[pos] & 0x7fffffff;
    }
    return null;
  }

  static bool _hasLeaf(int unit) => (unit >> 8) & 1 == 1;
  static int _label(int unit) => unit & (0x80000000 | 0xff);
  static int _offset(int unit) => (unit >> 10) << ((unit & (1 << 9)) >> 6);
}
