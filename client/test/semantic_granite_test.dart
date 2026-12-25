import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/semantic/byte_pair.dart';
import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/kernels.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:flutter_test/flutter_test.dart';

/// granite-embedding R2 with its vocabulary cut to French and English, the
/// semantic model (FR-7.8). The tokenizer is in the fixtures (without the
/// merges, which the app does not read), so its tests always run; the
/// weights are not in the repository: the tests that need them run when
/// CEPHAL_GRANITE_DIR names a folder holding `model.safetensors` and
/// `tokenizer.json` (the `app/` folder made by
/// `ia/embeddings/granite_r2_fr_en.py`).
final graniteDir = Platform.environment['CEPHAL_GRANITE_DIR'];
final skip =
    graniteDir != null && File('$graniteDir/model.safetensors').existsSync()
        ? false
        : 'set CEPHAL_GRANITE_DIR to run with it';

String _gunzip(String path) =>
    utf8.decode(gzip.decode(File(path).readAsBytesSync()));

void main() {
  final tokenizer = BytePair.fromJson(
    _gunzip('test/fixtures/granite_r2_tokenizer.json.gz'),
  );
  final reference =
      jsonDecode(_gunzip('test/fixtures/granite_r2_reference.json.gz'))
          as Map<String, dynamic>;

  tearDown(() => useDart = false);

  group('BytePair', () {
    test('gives the ids of the tokenizers library, text after text', () {
      final cases = reference['tokens'] as List;
      expect(cases.length, greaterThan(600));
      for (final c in cases) {
        final text = c['text'] as String;
        expect(
          tokenizer.encode(text, maxLength: 128),
          (c['ids'] as List).cast<int>(),
          reason: jsonEncode(text),
        );
      }
    });

    test('everyday words are one piece each', () {
      // An encyclopedia has few of them: `variants` in granite_r2_fr_en.py.
      for (final word in ['bonjour', 'Bonjour', ' iphone', ' usb', ' merci']) {
        expect(tokenizer.encode(word), hasLength(3), reason: word);
      }
    });

    test('a long text is cut to the limit, start and end tokens kept', () {
      final ids = tokenizer.encode('mot ' * 500, maxLength: 128);
      expect(ids, hasLength(128));
      expect(ids.first, tokenizer.start);
      expect(ids.last, tokenizer.end);
    });

    test('an empty text is the start and end tokens only', () {
      expect(tokenizer.encode(''), [tokenizer.start, tokenizer.end]);
    });

    test('a special token in a note is text like any other', () {
      final ids = tokenizer.encode('a <|return|> b');
      expect(ids.where((id) => id == tokenizer.end), hasLength(1));
      expect(ids.length, greaterThan(6));
    });

    test('a very long word is read in good time', () {
      final watch = Stopwatch()..start();
      final ids = tokenizer.encode('xK9' * 20000, maxLength: 1 << 30);
      expect(ids.length, greaterThan(1000));
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('a tokenizer of another kind is refused', () {
      expect(
        () => BytePair.fromJson('{"model": {"type": "Unigram"}}'),
        throwsFormatException,
      );
      expect(() => BytePair.fromJson('not json'), throwsFormatException);
    });
  });

  group('granite in the app', () {
    for (final dart in [false, true]) {
      test(
        'gives the vectors of sentence-transformers (${dart ? 'Dart' : 'C'})',
        () async {
          final embedder = await LocalEmbedder.load(graniteDir!);
          useDart = dart;
          for (final item in reference['items'] as List) {
            final expected = Float32List.fromList([
              for (final x in item['vector'] as List) (x as num).toDouble(),
            ]);
            expect(
              Vectors.dot(embedder.embedOne(item['text'] as String), expected),
              greaterThan(0.99999),
              reason: item['text'] as String,
            );
          }
        },
        skip: skip,
      );
    }

    test('a French question is close to an English answer', () async {
      final e = await LocalEmbedder.load(graniteDir!);
      final question = e.embedOne('Comment faire du pain au levain ?');
      final answer = e.embedOne(
        'Knead the dough, let it rise overnight, then bake it in a hot oven',
      );
      final stars = e.embedOne(
        'Neutron stars are the collapsed cores of massive stars',
      );
      expect(
        Vectors.dot(question, answer),
        greaterThan(Vectors.dot(question, stars) + 0.1),
      );
    }, skip: skip);
  });
}
