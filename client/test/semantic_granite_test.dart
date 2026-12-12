import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/unigram.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:flutter_test/flutter_test.dart';

/// granite-embedding with its vocabulary cut to French and English, the
/// semantic model since bge-micro (FR-7.8). The tokenizer is in the
/// fixtures, so its tests always run; the weights are not in the
/// repository: the tests that need them run when CEPHAL_GRANITE_DIR names a
/// folder holding `model.safetensors` and `tokenizer.json` (made by
/// `ia/embeddings/granite_fr_en.py`).
final graniteDir = Platform.environment['CEPHAL_GRANITE_DIR'];
final hasGranite =
    graniteDir != null && File('$graniteDir/model.safetensors').existsSync();

String _gunzip(String path) =>
    utf8.decode(gzip.decode(File(path).readAsBytesSync()));

void main() {
  final tokenizer = Unigram.fromJson(
    _gunzip('test/fixtures/granite_tokenizer.json.gz'),
  );
  final reference =
      jsonDecode(_gunzip('test/fixtures/granite_reference.json.gz'))
          as Map<String, dynamic>;

  group('Unigram', () {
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

    test('keeps accents and case, and splits French words sensibly', () {
      expect(tokenizer.pieces('Café crème'), ['▁Café', '▁crème']);
      expect(tokenizer.pieces('ÉCOLE'), isNot(contains('<unk>')));
    });

    test('a character no piece covers is one unknown piece', () {
      final ids = tokenizer.encode('漢字とかな');
      expect(ids.first, tokenizer.bos);
      expect(ids.last, tokenizer.eos);
      expect(ids.where((id) => id == tokenizer.unk), isNotEmpty);
    });

    test('a long text is cut to the limit, start and end tokens kept', () {
      final ids = tokenizer.encode('mot ' * 500, maxLength: 128);
      expect(ids, hasLength(128));
      expect(ids.first, tokenizer.bos);
      expect(ids.last, tokenizer.eos);
    });

    test('an empty text is the start and end tokens only', () {
      expect(tokenizer.encode(''), [tokenizer.bos, tokenizer.eos]);
    });

    test('a tokenizer of another kind is refused', () {
      expect(
        () => Unigram.fromJson('{"model": {"type": "BPE"}}'),
        throwsFormatException,
      );
      expect(() => Unigram.fromJson('not json'), throwsFormatException);
    });
  });

  group('granite in Dart', () {
    test('gives the same vectors as sentence-transformers', () async {
      final embedder = await LocalEmbedder.load(graniteDir!);
      for (final item in reference['items'] as List) {
        final expected = Float32List.fromList([
          for (final x in item['vector'] as List) (x as num).toDouble(),
        ]);
        final got = embedder.embedOne(item['text'] as String);
        expect(
          Vectors.dot(got, expected),
          greaterThan(0.99999),
          reason: item['text'] as String,
        );
      }
    }, skip: hasGranite ? false : 'set CEPHAL_GRANITE_DIR to run with it');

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
    }, skip: hasGranite ? false : 'set CEPHAL_GRANITE_DIR to run with it');

    test('time per block, one thread', () async {
      final e = await LocalEmbedder.load(graniteDir!);
      final text =
          'Le théorème de Pythagore relie les longueurs des côtés '
              'd’un triangle rectangle. ' *
          8;
      for (var i = 0; i < 3; i++) {
        e.embedOne(text);
      }
      const runs = 20;
      final watch = Stopwatch()..start();
      for (var i = 0; i < runs; i++) {
        e.embedOne(text);
      }
      // ignore: avoid_print
      print('granite: ${watch.elapsedMilliseconds / runs} ms per block');
    }, skip: hasGranite ? false : 'set CEPHAL_GRANITE_DIR to run with it');
  });
}
