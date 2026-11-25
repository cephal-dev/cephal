// Tokenizes the notes of the benchmark with the app's tokenizer: see README.md.
import 'dart:convert';
import 'dart:io';
import 'package:Cephal/semantic/semantic_text.dart';
import 'package:Cephal/semantic/wordpiece.dart';

// notes.jsonl -> ids.txt: one line per block (title first, then blocks), space-separated ids;
// an empty line for a block not worth a vector.
void main(List<String> a) {
  final tok = WordPiece.fromVocabText(
    File('${a[0]}/vocab.txt').readAsStringSync(),
  );
  final out = File(a[2]).openWrite();
  var n = 0;
  for (final line in File(a[1]).readAsLinesSync()) {
    final note = jsonDecode(line) as Map<String, dynamic>;
    for (final text in [
      note['title'] as String,
      ...(note['blocks'] as List).cast<String>(),
    ]) {
      final p = SemanticText.prepare(text);
      out.writeln(
        SemanticText.worthEmbedding(p)
            ? tok.encode(p, maxLength: 128).join(' ')
            : '',
      );
      n++;
    }
  }
  out.close();
  print('blocks $n');
}
