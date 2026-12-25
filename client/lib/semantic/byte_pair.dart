import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/semantic/piece_tokenizer.dart';

/// The byte-level BPE tokenizer of granite-embedding R2 (FR-7.8), derived
/// from that of GPT-OSS and read from the Hugging Face `tokenizer.json`. It
/// gives the ids of the `tokenizers` library, and so the vectors the model
/// was trained with:
///
/// 1. the text is cut into words, runs of signs, numbers of up to three
///    digits and runs of spaces, a word keeping the space before it;
/// 2. a part that is a piece is that piece; another starts as its UTF-8
///    bytes, and the two neighbours that make the piece with the lowest id
///    are merged, again and again until no two make one.
///
/// The merges listed in the file are not read: they are, in the same order,
/// the pairs that make a piece (`granite_r2_fr_en.py` checks it). A special
/// token written in a note (`<|return|>`) is text like any other.
class BytePair implements PieceTokenizer {
  BytePair._(this._ids, this.start, this.end);

  /// Throws [FormatException] when [json] is not a tokenizer of this kind.
  factory BytePair.fromJson(String json) {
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
    if (model is! Map<String, dynamic> || model['type'] != 'BPE') {
      throw const FormatException('tokenizer: not a BPE model');
    }
    final ids = (model['vocab'] as Map<String, dynamic>).cast<String, int>();
    final added = {
      for (final t in root['added_tokens'] as List)
        (t as Map<String, dynamic>)['content'] as String: t['id'] as int,
    };
    int special(String piece) =>
        added[piece] ?? (throw FormatException('tokenizer: no $piece'));
    return BytePair._(
      Map.of(ids),
      special('<|startoftext|>'),
      special('<|return|>'),
    );
  }

  final Map<String, int> _ids;

  /// The token that starts every text (its vector is the text's).
  final int start;

  /// The one that ends it.
  final int end;

  /// The character the vocabulary writes each byte with (GPT-2's table): the
  /// printable ones are themselves, the others are taken from U+0100 up.
  static final List<String> _charOf = () {
    var next = 256;
    return [
      for (var b = 0; b < 256; b++)
        String.fromCharCode(
          b >= 33 && b < 127 || b >= 161 && b < 173 || b >= 174 ? b : next++,
        ),
    ];
  }();

  /// Unicode's white space, which is not quite what `\s` is in Dart.
  static const _s =
      r'\t-\r \u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000';

  /// Step 1, the pattern of the file written for Dart: `(?i:'s|…)` letter by
  /// letter, `ſ` being an `s` too, and the white space spelled out.
  static final _parts = () {
    const upper = r'\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}';
    const lower = r'\p{Ll}\p{Lm}\p{Lo}\p{M}';
    const before = r'[^\r\n\p{L}\p{N}]?';
    const ending =
        r"(?:'(?:[sS\u017f]|[tT]|[rR][eE]|[vV][eE]|[mM]|[lL][lL]|[dD]))?";
    return RegExp(
      '$before[$upper]*[$lower]+$ending'
      '|$before[$upper]+[$lower]*$ending'
      r'|\p{N}{1,3}'
      '| ?[^$_s\\p{L}\\p{N}]+[\\r\\n/]*'
      '|[$_s]*[\\r\\n]+'
      '|[$_s]+(?![^$_s])'
      '|[$_s]+',
      unicode: true,
    );
  }();

  /// The ids of [text] between the start and end tokens, at most [maxLength]
  /// in all (the end of a long text is left out, as `tokenizers` truncates).
  @override
  List<int> encode(String text, {int maxLength = 256}) {
    final out = <int>[start];
    for (final part in _parts.allMatches(text)) {
      if (out.length >= maxLength - 1) break;
      _encodePart(part[0]!, out);
    }
    if (out.length > maxLength - 1) out.length = maxLength - 1;
    out.add(end);
    return out;
  }

  /// A longer part (a file pasted in base64) is read in slices of this many
  /// bytes: merging takes the square of the length.
  static const _longest = 512;

  void _encodePart(String part, List<int> out) {
    final chars = [for (final b in utf8.encode(part)) _charOf[b]];
    final whole = _ids[chars.join()];
    if (whole != null) {
      out.add(whole);
      return;
    }
    // A few bytes have no piece (control characters, and what starts none of
    // the characters in use): left out, as `tokenizers` does.
    chars.removeWhere((c) => !_ids.containsKey(c));
    for (var i = 0; i < chars.length; i += _longest) {
      final end = i + _longest < chars.length ? i + _longest : chars.length;
      _merge(chars.sublist(i, end), out);
    }
  }

  /// Step 2. [parts] is used up.
  void _merge(List<String> parts, List<int> out) {
    // The id of what parts i and i + 1 make, or -1.
    int pair(int i) => _ids[parts[i] + parts[i + 1]] ?? -1;
    var n = parts.length;
    final made = Int32List(n);
    for (var i = 0; i + 1 < n; i++) {
      made[i] = pair(i);
    }
    while (n > 1) {
      var best = -1;
      for (var i = 0; i + 1 < n; i++) {
        if (made[i] < 0) continue;
        if (best < 0 ||
            made[i] < made[best] ||
            // The same piece from two pairs: the lowest left part first.
            made[i] == made[best] && _ids[parts[i]]! < _ids[parts[best]]!) {
          best = i;
        }
      }
      if (best < 0) break;
      parts[best] += parts[best + 1];
      for (var i = best + 1; i + 1 < n; i++) {
        parts[i] = parts[i + 1];
        made[i] = made[i + 1];
      }
      n--;
      if (best + 1 < n) made[best] = pair(best);
      if (best > 0) made[best - 1] = pair(best - 1);
    }
    for (var i = 0; i < n; i++) {
      out.add(_ids[parts[i]]!);
    }
  }
}
