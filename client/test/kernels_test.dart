import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/native/kernels.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List _random(Random r, int n) =>
    Float32List.fromList([for (var i = 0; i < n; i++) r.nextDouble() * 2 - 1]);

/// The heavy loops, of the semantic model (FR-7.8) and of the graph (FR-8.5),
/// in C and in Dart.
void main() {
  tearDown(() => useDart = false);

  test('the C library is there', () {
    matmul(Float32List(8), Float32List(32), tokens: 1, inputs: 8, outputs: 4);
    expect(useDart, isFalse);
  });

  for (final dart in [false, true]) {
    test('every shape gives the sums (${dart ? 'Dart' : 'C'})', () {
      useDart = dart;
      final r = Random(3);
      for (final (tokens, inputs, outputs) in [
        (1, 8, 4),
        (2, 16, 8),
        (3, 24, 12),
        (4, 8, 132),
        (5, 384, 300),
        (7, 40, 128),
        (0, 8, 4),
      ]) {
        final x = _random(r, tokens * inputs);
        final w = _random(r, outputs * inputs);
        final y = matmul(
          x,
          w,
          tokens: tokens,
          inputs: inputs,
          outputs: outputs,
        );
        expect(y, hasLength(tokens * outputs));
        for (var t = 0; t < tokens; t++) {
          for (var o = 0; o < outputs; o++) {
            var sum = 0.0;
            for (var j = 0; j < inputs; j++) {
              sum += x[t * inputs + j] * w[o * inputs + j];
            }
            expect(y[t * outputs + o], closeTo(sum, 1e-4));
          }
        }
      }
    });
  }

  test('nodes push each other alike in C and in Dart, some at one place', () {
    final r = Random(11);
    for (final n in [1, 2, 5, 130, 400]) {
      final x = Float32List.fromList([
        for (final v in _random(r, n)) v * 300,
      ]);
      final y = Float32List.fromList([
        for (final v in _random(r, n)) v * 300,
      ]);
      if (n > 5) {
        for (final i in [4, n - 1]) {
          x[i] = x[2];
          y[i] = y[2];
        }
      }
      Float32List pushed(bool dart) {
        useDart = dart;
        final fx = Float32List(n), fy = Float32List(n);
        repel(x, y, fx, fy, k2: 4900);
        return Float32List.fromList([...fx, ...fy]);
      }

      final c = pushed(false), dart = pushed(true);
      for (var i = 0; i < c.length; i++) {
        expect(c[i], closeTo(dart[i], 0.02 + dart[i].abs() * 1e-4));
      }
    }
  });

  test('the other loops are the same in C and in Dart', () {
    final r = Random(5);
    for (final (tokens, window) in [(1, 64), (9, 100), (40, 7), (40, 0)]) {
      const heads = 3, size = 8, h = heads * size;
      final qkv = _random(r, tokens * 3 * h);
      final cosines = _random(r, tokens * size ~/ 2);
      final sines = _random(r, tokens * size ~/ 2);
      final weight = _random(r, h);
      // Some large values, where the exponential reaches its ends.
      final x = _random(r, tokens * 2 * h);
      for (var i = 0; i < x.length; i += 5) {
        x[i] *= 200;
      }
      List<Float32List> all() {
        final normed = Float32List(tokens * h);
        normalize(x, weight, normed, tokens: tokens, eps: 1e-5);
        final turned = Float32List.fromList(qkv);
        rotate(
          turned,
          cosines,
          sines,
          tokens: tokens,
          at: h,
          stride: 3 * h,
          heads: heads,
          size: size,
        );
        // The queries before and the values after are left alone.
        for (var i = 0; i < turned.length; i++) {
          if (i % (3 * h) ~/ h != 1) expect(turned[i], qkv[i]);
        }
        return [
          attend(qkv, tokens: tokens, heads: heads, size: size, window: window),
          gatedSilu(x, tokens: tokens, size: h),
          normed,
          turned,
        ];
      }

      useDart = false;
      final inC = all();
      expect(useDart, isFalse);
      useDart = true;
      final inDart = all();
      for (var part = 0; part < inC.length; part++) {
        for (var i = 0; i < inC[part].length; i++) {
          final want = inDart[part][i];
          expect(inC[part][i], closeTo(want, 1e-5 + want.abs() * 1e-5));
        }
      }
      // With no window but itself, a token keeps its own value.
      if (window == 0) {
        for (var i = 0; i < inC[0].length; i++) {
          expect(inC[0][i], closeTo(qkv[i ~/ h * 3 * h + 2 * h + i % h], 1e-6));
        }
      }
    }
  });

  test('lists too short are refused, not read past their end', () {
    expect(
      () => matmul(
        Float32List(8),
        Float32List(8),
        tokens: 1,
        inputs: 8,
        outputs: 4,
      ),
      throwsArgumentError,
    );
  });
}
