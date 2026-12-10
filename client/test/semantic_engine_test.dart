import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/safetensors.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/semantic/wordpiece.dart';
import 'package:flutter_test/flutter_test.dart';

/// The real model is not in the repository (FR-7.8). Tests that need it run
/// when CEPHAL_MODEL_DIR names a folder holding `model.safetensors` and
/// `vocab.txt`, and are skipped otherwise (in CI).
final modelDir = Platform.environment['CEPHAL_MODEL_DIR'];
final hasModel =
    modelDir != null && File('$modelDir/model.safetensors').existsSync();

void main() {
  group('WordPiece', () {
    // The vocabulary is the one of bert-base-uncased, also in ia/.
    final vocab = WordPiece.fromVocabText(
      File('../ia/embeddings/bge-micro-onnx/vocab.txt').readAsStringSync(),
    );

    test('known words and punctuation', () {
      expect(vocab.encode('Hello, world!'), [101, 7592, 1010, 2088, 999, 102]);
    });

    test('lowercase, accents taken away, unknown words in pieces', () {
      expect(WordPiece.basicTokens('Café CRÈME, déjà-vu!'), [
        'cafe',
        'creme',
        ',',
        'deja',
        '-',
        'vu',
        '!',
      ]);
      final ids = vocab.encode('unaffable');
      // un ##aff ##able in BERT's own example.
      expect(ids.length, greaterThan(3));
      expect(ids.first, vocab.cls);
      expect(ids.last, vocab.sep);
      expect(ids, isNot(contains(vocab.unk)));
    });

    test('control characters go, CJK ideographs are words of their own', () {
      expect(WordPiece.basicTokens('a\u0000b\tc​d'), ['ab', 'cd']);
      expect(WordPiece.basicTokens('漢字'), ['漢', '字']);
    });

    test('long texts are cut, keeping [SEP] last', () {
      final ids = vocab.encode('word ' * 500, maxLength: 16);
      expect(ids, hasLength(16));
      expect(ids.last, vocab.sep);
    });
  });

  group('SafeTensors', () {
    Uint8List file(Map<String, Object> header, List<int> data) {
      final h = utf8.encode(jsonEncode(header));
      final bytes =
          BytesBuilder()
            ..add(
              Uint8List(8)
                ..buffer.asByteData().setUint64(0, h.length, Endian.little),
            )
            ..add(h)
            ..add(data);
      return bytes.toBytes();
    }

    test('reads F16 and F32 tensors', () {
      final f32 = Float32List.fromList([1.5, -2.25]).buffer.asUint8List();
      // 1.0, -2.0, 0.5 as half floats.
      final f16 =
          Uint16List.fromList([0x3C00, 0xC000, 0x3800]).buffer.asUint8List();
      final t = SafeTensors.parse(
        file(
          {
            'a': {
              'dtype': 'F32',
              'shape': [2],
              'data_offsets': [0, 8],
            },
            'b': {
              'dtype': 'F16',
              'shape': [3],
              'data_offsets': [8, 14],
            },
            '__metadata__': {'format': 'pt'},
          },
          [...f32, ...f16],
        ),
      );
      expect(t.floats('a'), [1.5, -2.25]);
      expect(t.floats('b', [3]), [1.0, -2.0, 0.5]);
      expect(() => t.floats('b', [2]), throwsFormatException);
      expect(() => t.floats('c'), throwsFormatException);
    });

    test('refuses what is not a safetensors file', () {
      expect(() => SafeTensors.parse(Uint8List(4)), throwsFormatException);
      expect(
        () => SafeTensors.parse(
          Uint8List.fromList(utf8.encode('not a model file')),
        ),
        throwsFormatException,
      );
    });

    test('half floats', () {
      expect(SafeTensors.halfToFloat(0x0000), 0.0);
      expect(SafeTensors.halfToFloat(0x7BFF), 65504.0);
      expect(SafeTensors.halfToFloat(0x0001), closeTo(5.96e-8, 1e-10));
      expect(SafeTensors.halfToFloat(0xFC00), double.negativeInfinity);
    });
  });

  group('Vectors', () {
    test('a quantized unit vector keeps its cosine', () {
      final a = Vectors.normalize(
        Float32List.fromList([
          for (var i = 0; i < 384; i++) (i % 7) - 3.0 + i / 100,
        ]),
      );
      final b = Vectors.normalize(
        Float32List.fromList([for (var i = 0; i < 384; i++) (i % 5) - 2.0]),
      );
      final qa = Vectors.quantize(a);
      expect(qa.bytes, hasLength(384));
      final back = Vectors.dequantize(qa.bytes, qa.scale);
      expect(Vectors.dot(a, a), closeTo(1, 1e-5));
      expect(Vectors.dot(back, b), closeTo(Vectors.dot(a, b), 0.01));
    });
  });

  group('bge-micro in Dart', () {
    test('gives the same vectors as onnxruntime', () async {
      final embedder = await LocalEmbedder.load(modelDir!);
      final reference =
          jsonDecode(
                File(
                  'test/fixtures/bge_micro_reference.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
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
    }, skip: hasModel ? false : 'set CEPHAL_MODEL_DIR to run with the model');

    test('similar sentences are closer than unrelated ones', () async {
      final e = await LocalEmbedder.load(modelDir!);
      final bread = e.embedOne('How to bake sourdough bread at home');
      final oven = e.embedOne(
        'Knead the dough, let it rise, then put it in a hot oven',
      );
      final stars = e.embedOne(
        'Neutron stars are the collapsed cores of massive stars',
      );
      expect(
        Vectors.dot(bread, oven),
        greaterThan(Vectors.dot(bread, stars) + 0.1),
      );
    }, skip: hasModel ? false : 'set CEPHAL_MODEL_DIR to run with the model');

    test('the background isolate gives the same vectors', () async {
      final local = await LocalEmbedder.load(modelDir!);
      final isolate = await IsolateEmbedder.start(modelDir!);
      try {
        final texts = ['first text', 'a second, longer text about cats'];
        final got = await isolate.embed(texts);
        expect(got, hasLength(2));
        for (var i = 0; i < texts.length; i++) {
          expect(
            Vectors.dot(got[i], local.embedOne(texts[i])),
            closeTo(1, 1e-6),
          );
        }
      } finally {
        await isolate.close();
      }
    }, skip: hasModel ? false : 'set CEPHAL_MODEL_DIR to run with the model');

    test('a missing model fails to start, it does not hang', () async {
      await expectLater(
        IsolateEmbedder.start('/nonexistent-model-dir'),
        throwsStateError,
      );
    });
  });
}
