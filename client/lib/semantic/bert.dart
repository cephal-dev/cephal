import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/semantic/safetensors.dart';

/// How the sentence vector is made from the token vectors.
enum Pooling {
  /// The mean of every token's vector (bge-micro).
  mean,

  /// The first token's vector (granite-embedding).
  first,
}

/// The shape of a BERT encoder.
class BertConfig {
  const BertConfig({
    this.vocabSize = 30522,
    this.hidden = 384,
    this.layers = 3,
    this.heads = 12,
    this.intermediate = 1536,
    this.maxPositions = 512,
    this.typeVocab = 2,
    this.layerNormEps = 1e-12,
    this.positionOffset = 0,
    this.pooling = Pooling.mean,
  });

  /// bge-micro-v2 (TaylorAI), the first model of FR-7.8, English only.
  static const bgeMicro = BertConfig();

  /// granite-embedding-107m-multilingual (IBM) with its vocabulary cut to
  /// French and English (`ia/embeddings/granite_fr_en.py`), the model of
  /// FR-7.8 since bge-micro. An XLM-RoBERTa: a BERT whose positions start at
  /// 2, read from its first token.
  static const graniteFrEn = BertConfig(
    vocabSize: graniteVocabSize,
    layers: 6,
    maxPositions: 514,
    positionOffset: 2,
    pooling: Pooling.first,
  );

  /// The pieces kept by `granite_fr_en.py --min-count 3`.
  static const graniteVocabSize = 53643;

  final int vocabSize;
  final int hidden;
  final int layers;
  final int heads;
  final int intermediate;
  final int maxPositions;
  final int typeVocab;
  final double layerNormEps;

  /// The position of the first token (XLM-RoBERTa counts from the padding
  /// id plus one).
  final int positionOffset;
  final Pooling pooling;
}

class _Layer {
  _Layer(SafeTensors t, String p, BertConfig c)
    : q = _Linear(t, '$p.attention.self.query', c.hidden, c.hidden),
      k = _Linear(t, '$p.attention.self.key', c.hidden, c.hidden),
      v = _Linear(t, '$p.attention.self.value', c.hidden, c.hidden),
      attentionOut = _Linear(
        t,
        '$p.attention.output.dense',
        c.hidden,
        c.hidden,
      ),
      attentionNorm = _Norm(t, '$p.attention.output.LayerNorm', c.hidden),
      up = _Linear(t, '$p.intermediate.dense', c.intermediate, c.hidden),
      down = _Linear(t, '$p.output.dense', c.hidden, c.intermediate),
      outputNorm = _Norm(t, '$p.output.LayerNorm', c.hidden);

  final _Linear q, k, v, attentionOut, up, down;
  final _Norm attentionNorm, outputNorm;
}

/// `y = x Wᵀ + b`, W stored as `[out, in]` rows, read four floats at a time.
class _Linear {
  _Linear(SafeTensors t, String name, this.outputs, this.inputs)
    : weight = Float32x4List.view(
        t.floats('$name.weight', [outputs, inputs]).buffer,
      ),
      bias = t.floats('$name.bias', [outputs]);

  final int outputs;
  final int inputs;
  final Float32x4List weight;
  final Float32List bias;

  /// [x] holds [tokens] rows of [inputs] floats. Two tokens and four outputs
  /// are worked out together, so each value read is used several times: about
  /// three times faster than one dot product at a time.
  Float32List apply(Float32List x, int tokens) {
    final out = Float32List(tokens * outputs);
    final x4 = Float32x4List.view(x.buffer, x.offsetInBytes, x.length ~/ 4);
    final w4 = weight;
    final n4 = inputs ~/ 4;
    var t = 0;
    for (; t + 1 < tokens; t += 2) {
      final xa = t * n4;
      final xb = xa + n4;
      for (var o = 0; o < outputs; o += 4) {
        var a0 = Float32x4.zero(), a1 = Float32x4.zero();
        var a2 = Float32x4.zero(), a3 = Float32x4.zero();
        var b0 = Float32x4.zero(), b1 = Float32x4.zero();
        var b2 = Float32x4.zero(), b3 = Float32x4.zero();
        final w0 = o * n4, w1 = w0 + n4, w2 = w1 + n4, w3 = w2 + n4;
        for (var j = 0; j < n4; j++) {
          final p = x4[xa + j], q = x4[xb + j];
          final c0 = w4[w0 + j], c1 = w4[w1 + j];
          final c2 = w4[w2 + j], c3 = w4[w3 + j];
          a0 += p * c0;
          a1 += p * c1;
          a2 += p * c2;
          a3 += p * c3;
          b0 += q * c0;
          b1 += q * c1;
          b2 += q * c2;
          b3 += q * c3;
        }
        final oa = t * outputs + o;
        final ob = oa + outputs;
        out[oa] = bias[o] + a0.x + a0.y + a0.z + a0.w;
        out[oa + 1] = bias[o + 1] + a1.x + a1.y + a1.z + a1.w;
        out[oa + 2] = bias[o + 2] + a2.x + a2.y + a2.z + a2.w;
        out[oa + 3] = bias[o + 3] + a3.x + a3.y + a3.z + a3.w;
        out[ob] = bias[o] + b0.x + b0.y + b0.z + b0.w;
        out[ob + 1] = bias[o + 1] + b1.x + b1.y + b1.z + b1.w;
        out[ob + 2] = bias[o + 2] + b2.x + b2.y + b2.z + b2.w;
        out[ob + 3] = bias[o + 3] + b3.x + b3.y + b3.z + b3.w;
      }
    }
    // An odd last token.
    for (; t < tokens; t++) {
      final xa = t * n4;
      for (var o = 0; o < outputs; o++) {
        final wBase = o * n4;
        var acc = Float32x4.zero();
        for (var j = 0; j < n4; j++) {
          acc += x4[xa + j] * w4[wBase + j];
        }
        out[t * outputs + o] = bias[o] + acc.x + acc.y + acc.z + acc.w;
      }
    }
    return out;
  }
}

class _Norm {
  _Norm(SafeTensors t, String name, int size)
    : weight = t.floats('$name.weight', [size]),
      bias = t.floats('$name.bias', [size]);

  final Float32List weight;
  final Float32List bias;

  /// In place, row by row.
  void apply(Float32List x, int tokens, double eps) {
    final n = weight.length;
    for (var t = 0; t < tokens; t++) {
      final base = t * n;
      var mean = 0.0;
      for (var i = 0; i < n; i++) {
        mean += x[base + i];
      }
      mean /= n;
      var variance = 0.0;
      for (var i = 0; i < n; i++) {
        final d = x[base + i] - mean;
        variance += d * d;
      }
      final inv = 1 / math.sqrt(variance / n + eps);
      for (var i = 0; i < n; i++) {
        x[base + i] = (x[base + i] - mean) * inv * weight[i] + bias[i];
      }
    }
  }
}

/// A BERT encoder run in plain Dart (FR-7.8): no native library, so it runs
/// on every platform and in tests. The models are small (3 or 6 layers of
/// 384), which keeps a paragraph to tens of milliseconds.
class BertModel {
  BertModel._(
    this.config,
    this._words,
    this._positions,
    this._types,
    this._embeddingNorm,
    this._layers,
  );

  /// Reads the weights of a Hugging Face `BertModel` checkpoint.
  factory BertModel.fromSafeTensors(
    SafeTensors t, {
    BertConfig config = BertConfig.bgeMicro,
  }) {
    if (config.hidden % 4 != 0 ||
        config.intermediate % 4 != 0 ||
        config.hidden % config.heads != 0) {
      throw ArgumentError('unsupported BERT shape');
    }
    return BertModel._(
      config,
      t.floats('embeddings.word_embeddings.weight', [
        config.vocabSize,
        config.hidden,
      ]),
      t.floats('embeddings.position_embeddings.weight', [
        config.maxPositions,
        config.hidden,
      ]),
      t.floats('embeddings.token_type_embeddings.weight', [
        config.typeVocab,
        config.hidden,
      ]),
      _Norm(t, 'embeddings.LayerNorm', config.hidden),
      [
        for (var i = 0; i < config.layers; i++)
          _Layer(t, 'encoder.layer.$i', config),
      ],
    );
  }

  final BertConfig config;
  final Float32List _words;
  final Float32List _positions;
  final Float32List _types;
  final _Norm _embeddingNorm;
  final List<_Layer> _layers;

  /// The token vectors of [ids] (one sequence, no padding), [ids.length]
  /// rows of [BertConfig.hidden] floats.
  Float32List tokenVectors(List<int> ids) {
    final h = config.hidden;
    final n = math.min(ids.length, config.maxPositions - config.positionOffset);
    final p0 = config.positionOffset;
    var x = Float32List(n * h);
    for (var t = 0; t < n; t++) {
      final id = ids[t];
      if (id < 0 || id >= config.vocabSize) {
        throw RangeError.range(id, 0, config.vocabSize - 1, 'token id');
      }
      for (var i = 0; i < h; i++) {
        x[t * h + i] =
            _words[id * h + i] + _positions[(p0 + t) * h + i] + _types[i];
      }
    }
    _embeddingNorm.apply(x, n, config.layerNormEps);

    for (final layer in _layers) {
      final attended = layer.attentionOut.apply(
        _attention(
          layer.q.apply(x, n),
          layer.k.apply(x, n),
          layer.v.apply(x, n),
          n,
        ),
        n,
      );
      for (var i = 0; i < attended.length; i++) {
        attended[i] += x[i];
      }
      layer.attentionNorm.apply(attended, n, config.layerNormEps);

      final up = layer.up.apply(attended, n);
      for (var i = 0; i < up.length; i++) {
        up[i] = _gelu(up[i]);
      }
      final down = layer.down.apply(up, n);
      for (var i = 0; i < down.length; i++) {
        down[i] += attended[i];
      }
      layer.outputNorm.apply(down, n, config.layerNormEps);
      x = down;
    }
    return x;
  }

  /// The sentence vector of [ids] (not normalized): the mean of the token
  /// vectors, or the first one, as [BertConfig.pooling] says.
  Float32List embed(List<int> ids) {
    final h = config.hidden;
    final x = tokenVectors(ids);
    if (config.pooling == Pooling.first) {
      return Float32List.fromList(x.sublist(0, h));
    }
    final n = x.length ~/ h;
    final out = Float32List(h);
    for (var t = 0; t < n; t++) {
      for (var i = 0; i < h; i++) {
        out[i] += x[t * h + i];
      }
    }
    for (var i = 0; i < h; i++) {
      out[i] /= n;
    }
    return out;
  }

  /// Self-attention of every head. A head's slice of a row is `d` floats
  /// (32 for bge-micro), read four at a time.
  Float32List _attention(Float32List q, Float32List k, Float32List v, int n) {
    final h = config.hidden;
    final heads = config.heads;
    final d = h ~/ heads;
    final h4 = h ~/ 4;
    final d4 = d ~/ 4;
    final scale = 1 / math.sqrt(d);
    final out = Float32List(n * h);
    final q4 = Float32x4List.view(q.buffer, q.offsetInBytes, q.length ~/ 4);
    final k4 = Float32x4List.view(k.buffer, k.offsetInBytes, k.length ~/ 4);
    final v4 = Float32x4List.view(v.buffer, v.offsetInBytes, v.length ~/ 4);
    final o4 = Float32x4List.view(out.buffer, 0, out.length ~/ 4);
    final scores = Float32List(n);
    final simd = d % 4 == 0;
    for (var head = 0; head < heads; head++) {
      final off = head * d;
      final off4 = head * d4;
      for (var t = 0; t < n; t++) {
        var max = double.negativeInfinity;
        for (var s = 0; s < n; s++) {
          double dot;
          if (simd) {
            var acc = Float32x4.zero();
            final qb = t * h4 + off4, kb = s * h4 + off4;
            for (var i = 0; i < d4; i++) {
              acc += q4[qb + i] * k4[kb + i];
            }
            dot = acc.x + acc.y + acc.z + acc.w;
          } else {
            dot = 0.0;
            for (var i = 0; i < d; i++) {
              dot += q[t * h + off + i] * k[s * h + off + i];
            }
          }
          dot *= scale;
          scores[s] = dot;
          if (dot > max) max = dot;
        }
        var sum = 0.0;
        for (var s = 0; s < n; s++) {
          final e = math.exp(scores[s] - max);
          scores[s] = e;
          sum += e;
        }
        if (simd) {
          final ob = t * h4 + off4;
          for (var s = 0; s < n; s++) {
            final p = Float32x4.splat(scores[s] / sum);
            final vb = s * h4 + off4;
            for (var i = 0; i < d4; i++) {
              o4[ob + i] += p * v4[vb + i];
            }
          }
        } else {
          for (var s = 0; s < n; s++) {
            final p = scores[s] / sum;
            for (var i = 0; i < d; i++) {
              out[t * h + off + i] += p * v[s * h + off + i];
            }
          }
        }
      }
    }
    return out;
  }

  /// The exact GELU, `x Φ(x)`, as BERT uses.
  static double _gelu(double x) => 0.5 * x * (1 + _erf(x / math.sqrt2));

  /// The error function, to about 1e-7 (Numerical Recipes, `erfc` by
  /// Chebyshev fitting).
  static double _erf(double x) {
    final z = x.abs();
    final t = 1 / (1 + 0.5 * z);
    final r =
        t *
        math.exp(
          -z * z -
              1.26551223 +
              t *
                  (1.00002368 +
                      t *
                          (0.37409196 +
                              t *
                                  (0.09678418 +
                                      t *
                                          (-0.18628806 +
                                              t *
                                                  (0.27886807 +
                                                      t *
                                                          (-1.13520398 +
                                                              t *
                                                                  (1.48851587 +
                                                                      t *
                                                                          (-0.82215223 +
                                                                              t * 0.17087277)))))))),
        );
    return x >= 0 ? 1 - r : r - 1;
  }
}
