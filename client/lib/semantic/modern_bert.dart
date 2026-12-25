import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/semantic/bert.dart';
import 'package:Cephal/semantic/kernels.dart';
import 'package:Cephal/semantic/safetensors.dart';

/// The shape of a ModernBERT encoder.
class ModernBertConfig {
  const ModernBertConfig({
    this.hidden = 384,
    this.layers = 12,
    this.heads = 12,
    this.intermediate = 1536,
    this.globalEvery = 3,
    this.window = 64,
    this.globalTheta = 150000,
    this.localTheta = 160000,
    this.normEps = 1e-5,
  });

  /// granite-embedding-97m-multilingual-r2 (IBM), the model of FR-7.8, cut to
  /// French and English by `ia/embeddings/granite_r2_fr_en.py`.
  static const graniteR2 = ModernBertConfig();

  final int hidden;
  final int layers;
  final int heads;
  final int intermediate;

  /// One layer in [globalEvery], from the first, looks at every token; the
  /// others at the [window] tokens on each side.
  final int globalEvery;
  final int window;

  /// The base of the rotary positions, in the global and the local layers.
  final double globalTheta;
  final double localTheta;
  final double normEps;
}

class _Layer {
  _Layer(SafeTensors t, String p, ModernBertConfig c, {required bool first})
    : attentionNorm = first ? null : t.floats('$p.attn_norm.weight'),
      qkv = t.floats('$p.attn.Wqkv.weight', [3 * c.hidden, c.hidden]),
      attentionOut = t.floats('$p.attn.Wo.weight', [c.hidden, c.hidden]),
      mlpNorm = t.floats('$p.mlp_norm.weight', [c.hidden]),
      up = t.floats('$p.mlp.Wi.weight', [2 * c.intermediate, c.hidden]),
      down = t.floats('$p.mlp.Wo.weight', [c.hidden, c.intermediate]);

  /// None in the first layer: the embeddings are normalized just before.
  final Float32List? attentionNorm;
  final Float32List qkv, attentionOut, mlpNorm, up, down;
}

/// A ModernBERT encoder (FR-7.8): rotary positions, layers that look around
/// and layers that look everywhere, a gated activation, no bias. The heavy
/// loops are in `kernels.dart`.
class ModernBertModel implements SentenceModel {
  ModernBertModel._(
    this.config,
    this._words,
    this._embeddingNorm,
    this._layers,
    this._finalNorm,
  );

  /// Reads the weights of a Hugging Face `ModernBertModel` checkpoint.
  factory ModernBertModel.fromSafeTensors(
    SafeTensors t, {
    ModernBertConfig config = ModernBertConfig.graniteR2,
  }) {
    final size = config.hidden ~/ config.heads;
    if (config.hidden % 8 != 0 ||
        config.intermediate % 8 != 0 ||
        config.hidden % config.heads != 0 ||
        size % 4 != 0) {
      throw ArgumentError('unsupported ModernBERT shape');
    }
    final words = t.rows('embeddings.tok_embeddings.weight');
    if (words.width != config.hidden) {
      throw FormatException('unexpected piece table: ${words.width} wide');
    }
    return ModernBertModel._(
      config,
      words,
      t.floats('embeddings.norm.weight', [config.hidden]),
      [
        for (var i = 0; i < config.layers; i++)
          _Layer(t, 'layers.$i', config, first: i == 0),
      ],
      t.floats('final_norm.weight', [config.hidden]),
    );
  }

  final ModernBertConfig config;
  final TensorRows _words;
  final Float32List _embeddingNorm;
  final List<_Layer> _layers;
  final Float32List _finalNorm;

  int get vocabSize => _words.length;

  @override
  int get dimension => config.hidden;

  /// The vector of [ids] (one text, not normalized): that of its first
  /// token.
  @override
  Float32List embed(List<int> ids) =>
      Float32List.fromList(tokenVectors(ids).sublist(0, config.hidden));

  /// The vectors of [ids], one row of [ModernBertConfig.hidden] per token.
  Float32List tokenVectors(List<int> ids) {
    final h = config.hidden;
    final n = ids.length;
    final size = h ~/ config.heads;
    final eps = config.normEps;
    final x = Float32List(n * h);
    for (var t = 0; t < n; t++) {
      _words.read(ids[t], x, t * h);
    }
    normalize(x, _embeddingNorm, x, tokens: n, eps: eps);
    final everywhere = _Rotary(n, size, config.globalTheta);
    final around = _Rotary(n, size, config.localTheta);
    final normed = Float32List(n * h);

    for (var i = 0; i < _layers.length; i++) {
      final layer = _layers[i];
      final global = i % config.globalEvery == 0;

      final norm = layer.attentionNorm;
      if (norm != null) normalize(x, norm, normed, tokens: n, eps: eps);
      final qkv = matmul(
        norm == null ? x : normed,
        layer.qkv,
        tokens: n,
        inputs: h,
        outputs: 3 * h,
      );
      // The queries and the keys turn, the values do not.
      final turn = global ? everywhere : around;
      for (final at in [0, h]) {
        rotate(
          qkv,
          turn.cosines,
          turn.sines,
          tokens: n,
          at: at,
          stride: 3 * h,
          heads: config.heads,
          size: size,
        );
      }
      _add(
        x,
        matmul(
          attend(
            qkv,
            tokens: n,
            heads: config.heads,
            size: size,
            window: global ? n : config.window,
          ),
          layer.attentionOut,
          tokens: n,
          inputs: h,
          outputs: h,
        ),
      );

      normalize(x, layer.mlpNorm, normed, tokens: n, eps: eps);
      _add(
        x,
        matmul(
          gatedSilu(
            matmul(
              normed,
              layer.up,
              tokens: n,
              inputs: h,
              outputs: 2 * config.intermediate,
            ),
            tokens: n,
            size: config.intermediate,
          ),
          layer.down,
          tokens: n,
          inputs: config.intermediate,
          outputs: h,
        ),
      );
    }
    normalize(x, _finalNorm, x, tokens: n, eps: eps);
    return x;
  }

  static void _add(Float32List x, Float32List y) {
    final x4 = Float32x4List.sublistView(x), y4 = Float32x4List.sublistView(y);
    for (var i = 0; i < x4.length; i++) {
      x4[i] += y4[i];
    }
  }
}

/// The angles of the rotary positions ([rotate]): each pair of values of a
/// head turns at its own speed as the tokens go by.
class _Rotary {
  _Rotary(int tokens, int size, double theta)
    : cosines = Float32List(tokens * (size ~/ 2)),
      sines = Float32List(tokens * (size ~/ 2)) {
    final half = size ~/ 2;
    for (var i = 0; i < half; i++) {
      final speed = 1 / math.pow(theta, 2 * i / size);
      for (var t = 0; t < tokens; t++) {
        cosines[t * half + i] = math.cos(t * speed);
        sines[t * half + i] = math.sin(t * speed);
      }
    }
  }

  final Float32List cosines;
  final Float32List sines;
}
