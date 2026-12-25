import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

/// `y = x wᵀ`, the product most of the time of an embedding goes to
/// (FR-7.8). [x] holds [tokens] rows of [inputs] floats, [w] rows of [inputs]
/// floats, one per output; the result has [outputs] floats per token.
/// [inputs] is a multiple of 8, [outputs] of 4.
///
/// In C (`native/kernels.c`, built by `hook/build.dart`), about eight times
/// faster than the same in Dart, which runs where the library is missing.
Float32List matmul(
  Float32List x,
  Float32List w, {
  required int tokens,
  required int inputs,
  required int outputs,
}) {
  assert(inputs % 8 == 0 && outputs % 4 == 0);
  // The C code trusts these.
  RangeError.checkNotNegative(tokens, 'tokens');
  if (x.length < tokens * inputs || w.length < outputs * inputs) {
    throw ArgumentError('matmul: too few values');
  }
  final y = Float32List(tokens * outputs);
  if (tokens == 0) return y;
  final done = _inC(() {
    // A slice at a time: the garbage collector of the whole app waits for
    // the end of a leaf call.
    for (var o = 0; o < outputs; o += _slice) {
      final end = math.min(o + _slice, outputs);
      _matmul(
        x.address,
        Float32List.sublistView(w, o * inputs, end * inputs).address,
        Float32List.sublistView(y, o).address,
        tokens,
        inputs,
        end - o,
        outputs,
      );
    }
  });
  if (done) return y;
  final x4 = Float32x4List.sublistView(x);
  final w4 = Float32x4List.sublistView(w);
  final n4 = inputs ~/ 4;
  // The outputs outside: four rows of w stay in the processor's cache while
  // every token goes by.
  for (var o = 0; o < outputs; o += 4) {
    for (var t = 0; t < tokens; t += 2) {
      _pair(
        x4,
        w4,
        y,
        xa: t * n4,
        // An odd last token is worked out twice, to the same place.
        xb: (t + 1 < tokens ? t + 1 : t) * n4,
        w0: o * n4,
        n4: n4,
        ya: t * outputs + o,
        yb: (t + 1 < tokens ? t + 1 : t) * outputs + o,
      );
    }
  }
  return y;
}

/// The attention of every head (FR-7.8). Each of the [tokens] rows of [qkv]
/// holds the queries, the keys and the values, `heads * size` floats each. A
/// token looks at those at most [window] away.
Float32List attend(
  Float32List qkv, {
  required int tokens,
  required int heads,
  required int size,
  required int window,
}) {
  assert(size % 4 == 0);
  final h = heads * size;
  RangeError.checkNotNegative(tokens, 'tokens');
  RangeError.checkNotNegative(window, 'window');
  if (qkv.length < tokens * 3 * h) {
    throw ArgumentError('attend: too few values');
  }
  final y = Float32List(tokens * h);
  if (tokens == 0) return y;
  final scale = 1 / math.sqrt(size);
  final scratch = Float32List(tokens * (size + 1));
  final done = _inC(() {
    for (var head = 0; head < heads; head++) {
      final at = head * size;
      _attend(
        Float32List.sublistView(qkv, at).address,
        Float32List.sublistView(qkv, h + at).address,
        Float32List.sublistView(qkv, 2 * h + at).address,
        Float32List.sublistView(y, at).address,
        scratch.address,
        tokens,
        3 * h,
        h,
        size,
        window,
        scale,
      );
    }
  });
  if (done) return y;
  final in4 = Float32x4List.sublistView(qkv);
  final y4 = Float32x4List.sublistView(y);
  final h4 = h ~/ 4, d4 = size ~/ 4;
  for (var head = 0; head < heads; head++) {
    final at = head * d4;
    final keys = h4 + at, values = 2 * h4 + at;
    for (var t = 0; t < tokens; t++) {
      final from = math.max(0, t - window);
      final to = math.min(tokens, t + window + 1);
      var max = double.negativeInfinity;
      for (var s = from; s < to; s++) {
        var acc = Float32x4.zero();
        for (var i = 0; i < d4; i++) {
          acc += in4[3 * t * h4 + at + i] * in4[3 * s * h4 + keys + i];
        }
        final score = (acc.x + acc.y + acc.z + acc.w) * scale;
        scratch[s] = score;
        if (score > max) max = score;
      }
      var sum = 0.0;
      for (var s = from; s < to; s++) {
        sum += scratch[s] = math.exp(scratch[s] - max);
      }
      for (var s = from; s < to; s++) {
        final p = Float32x4.splat(scratch[s] / sum);
        for (var i = 0; i < d4; i++) {
          y4[t * h4 + at + i] += p * in4[3 * s * h4 + values + i];
        }
      }
    }
  }
  return y;
}

/// `silu(a) * b`, where each of the [tokens] rows of [x] is `a` then `b`, of
/// [size] floats each: the activation of ModernBERT.
Float32List gatedSilu(Float32List x, {required int tokens, required int size}) {
  RangeError.checkNotNegative(tokens, 'tokens');
  if (x.length < tokens * 2 * size) {
    throw ArgumentError('gatedSilu: too few values');
  }
  final y = Float32List(tokens * size);
  if (tokens == 0) return y;
  if (_inC(() => _gatedSilu(x.address, y.address, tokens, size))) return y;
  for (var t = 0; t < tokens; t++) {
    final at = t * 2 * size;
    for (var i = 0; i < size; i++) {
      final a = x[at + i];
      y[t * size + i] = a / (1 + math.exp(-a)) * x[at + size + i];
    }
  }
  return y;
}

/// Layer normalization without a bias, from [x] to [out], which may be [x]:
/// each of the [tokens] rows, as long as [weight], is brought to a mean of 0
/// and a variance of 1, then scaled by [weight].
void normalize(
  Float32List x,
  Float32List weight,
  Float32List out, {
  required int tokens,
  required double eps,
}) {
  final h = weight.length;
  assert(h % 8 == 0);
  RangeError.checkNotNegative(tokens, 'tokens');
  if (math.min(x.length, out.length) < tokens * h) {
    throw ArgumentError('normalize: too few values');
  }
  if (_inC(
    () => _normalize(x.address, weight.address, out.address, tokens, h, eps),
  )) {
    return;
  }
  for (var base = 0; base < tokens * h; base += h) {
    var mean = 0.0;
    for (var i = 0; i < h; i++) {
      mean += x[base + i];
    }
    mean /= h;
    var variance = 0.0;
    for (var i = 0; i < h; i++) {
      final d = x[base + i] - mean;
      variance += d * d;
    }
    final inv = 1 / math.sqrt(variance / h + eps);
    for (var i = 0; i < h; i++) {
      out[base + i] = (x[base + i] - mean) * inv * weight[i];
    }
  }
}

/// Rotary positions, in place, for the [heads] heads of [size] floats found
/// at [at] in each of the rows of [x], [stride] floats apart. The pair of
/// values `i` and `i + size / 2` of a head turns by an angle whose cosine and
/// sine are at `t * size / 2 + i`.
void rotate(
  Float32List x,
  Float32List cosines,
  Float32List sines, {
  required int tokens,
  required int at,
  required int stride,
  required int heads,
  required int size,
}) {
  final half = size ~/ 2;
  RangeError.checkNotNegative(tokens, 'tokens');
  if (at < 0 ||
      at + heads * size > stride ||
      x.length < tokens * stride ||
      math.min(cosines.length, sines.length) < tokens * half) {
    throw ArgumentError('rotate: too few values');
  }
  if (tokens == 0) return;
  if (_inC(
    () => _rotate(
      Float32List.sublistView(x, at).address,
      cosines.address,
      sines.address,
      tokens,
      stride,
      heads,
      size,
    ),
  )) {
    return;
  }
  for (var t = 0; t < tokens; t++) {
    for (var head = 0; head < heads; head++) {
      final from = t * stride + at + head * size;
      for (var i = 0; i < half; i++) {
        final a = x[from + i], b = x[from + half + i];
        final c = cosines[t * half + i], s = sines[t * half + i];
        x[from + i] = a * c - b * s;
        x[from + half + i] = b * c + a * s;
      }
    }
  }
}

/// How the nodes of a graph at ([x], [y]) push each other apart (FR-8.5),
/// added to ([fx], [fy]): [k2] over their distance, along the line between
/// them. Two nodes at one place go apart in a fixed direction.
void repel(
  Float32List x,
  Float32List y,
  Float32List fx,
  Float32List fy, {
  required double k2,
}) {
  final n = x.length;
  if (y.length < n || fx.length < n || fy.length < n) {
    throw ArgumentError('repel: too few values');
  }
  final done = _inC(() {
    // About 100 000 pairs at a time, for the garbage collector.
    final rows = math.max(1, 100000 ~/ math.max(1, n));
    for (var i = 0; i < n; i += rows) {
      _repel(
        x.address,
        y.address,
        fx.address,
        fy.address,
        n,
        i,
        math.min(i + rows, n),
        k2,
      );
    }
  });
  if (done) return;
  for (var i = 0; i < n; i++) {
    var sx = 0.0, sy = 0.0;
    for (var j = i + 1; j < n; j++) {
      var ex = x[i] - x[j], ey = y[i] - y[j];
      var d2 = ex * ex + ey * ey;
      if (d2 < 0.01) {
        ex = 0.1 * ((i - j) % 7 - 3);
        ey = 0.1 * ((i + j) % 5 - 2) + 0.05;
        d2 = ex * ex + ey * ey;
      }
      final f = k2 / d2;
      sx += ex * f;
      sy += ey * f;
      fx[j] -= ex * f;
      fy[j] -= ey * f;
    }
    fx[i] += sx;
    fy[i] += sy;
  }
}

/// The loops in Dart: set by tests, and here when the library is missing.
bool useDart = false;

/// Runs [call], which goes to the C library; false when it is not there.
bool _inC(void Function() call) {
  if (useDart) return false;
  try {
    call();
    return true;
  } on ArgumentError catch (e) {
    // No such library or function: only looked for once.
    developer.log('The heavy loops run in Dart: $e', name: 'native');
    useDart = true;
    return false;
  }
}

/// The outputs of one call to C, about half a millisecond on a phone.
const _slice = 128;

typedef _Floats = Pointer<Float>;

@Native<Void Function(_Floats, _Floats, _Floats, Int32, Int32, Int32, Int32)>(
  symbol: 'cephal_matmul',
  isLeaf: true,
)
external void _matmul(
  _Floats x,
  _Floats w,
  _Floats y,
  int tokens,
  int inputs,
  int outputs,
  int stride,
);

@Native<
  Void Function(
    _Floats,
    _Floats,
    _Floats,
    _Floats,
    _Floats,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    Float,
  )
>(symbol: 'cephal_attend', isLeaf: true)
external void _attend(
  _Floats q,
  _Floats k,
  _Floats v,
  _Floats y,
  _Floats scratch,
  int tokens,
  int stride,
  int outStride,
  int size,
  int window,
  double scale,
);

@Native<Void Function(_Floats, _Floats, Int32, Int32)>(
  symbol: 'cephal_gated_silu',
  isLeaf: true,
)
external void _gatedSilu(_Floats x, _Floats y, int tokens, int size);

@Native<Void Function(_Floats, _Floats, _Floats, Int32, Int32, Float)>(
  symbol: 'cephal_normalize',
  isLeaf: true,
)
external void _normalize(
  _Floats x,
  _Floats weight,
  _Floats y,
  int tokens,
  int size,
  double eps,
);

@Native<Void Function(_Floats, _Floats, _Floats, Int32, Int32, Int32, Int32)>(
  symbol: 'cephal_rotate',
  isLeaf: true,
)
external void _rotate(
  _Floats x,
  _Floats cosines,
  _Floats sines,
  int tokens,
  int stride,
  int heads,
  int size,
);

@Native<
  Void Function(
    _Floats,
    _Floats,
    _Floats,
    _Floats,
    Int32,
    Int32,
    Int32,
    Float,
  )
>(symbol: 'cephal_repel', isLeaf: true)
external void _repel(
  _Floats x,
  _Floats y,
  _Floats fx,
  _Floats fy,
  int n,
  int from,
  int to,
  double k2,
);

/// Two tokens by four outputs. Its reads are not checked: [matmul] checked
/// the lengths.
@pragma('vm:never-inline')
@pragma('vm:unsafe:no-bounds-checks')
void _pair(
  Float32x4List x,
  Float32x4List w,
  Float32List y, {
  required int xa,
  required int xb,
  required int w0,
  required int n4,
  required int ya,
  required int yb,
}) {
  var a0 = Float32x4.zero(), a1 = Float32x4.zero();
  var a2 = Float32x4.zero(), a3 = Float32x4.zero();
  var b0 = Float32x4.zero(), b1 = Float32x4.zero();
  var b2 = Float32x4.zero(), b3 = Float32x4.zero();
  final w1 = w0 + n4, w2 = w1 + n4, w3 = w2 + n4;
  for (var j = 0; j < n4; j++) {
    final p = x[xa + j], q = x[xb + j];
    final c0 = w[w0 + j], c1 = w[w1 + j];
    final c2 = w[w2 + j], c3 = w[w3 + j];
    a0 += p * c0;
    a1 += p * c1;
    a2 += p * c2;
    a3 += p * c3;
    b0 += q * c0;
    b1 += q * c1;
    b2 += q * c2;
    b3 += q * c3;
  }
  y[ya] = a0.x + a0.y + a0.z + a0.w;
  y[ya + 1] = a1.x + a1.y + a1.z + a1.w;
  y[ya + 2] = a2.x + a2.y + a2.z + a2.w;
  y[ya + 3] = a3.x + a3.y + a3.z + a3.w;
  y[yb] = b0.x + b0.y + b0.z + b0.w;
  y[yb + 1] = b1.x + b1.y + b1.z + b1.w;
  y[yb + 2] = b2.x + b2.y + b2.z + b2.w;
  y[yb + 3] = b3.x + b3.y + b3.z + b3.w;
}
