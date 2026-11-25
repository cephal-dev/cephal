import 'dart:math' as math;
import 'dart:typed_data';

/// Vector helpers of the semantic index (FR-7.8). Vectors are kept unit
/// length, so the dot product is the cosine similarity.
class Vectors {
  Vectors._();

  /// [v] scaled to length 1, in place. A zero vector stays zero.
  static Float32List normalize(Float32List v) {
    var sum = 0.0;
    for (final x in v) {
      sum += x * x;
    }
    if (sum == 0) return v;
    final inv = 1 / math.sqrt(sum);
    for (var i = 0; i < v.length; i++) {
      v[i] *= inv;
    }
    return v;
  }

  /// Dot product of two vectors of the same length (a multiple of four).
  static double dot(Float32List a, Float32List b) {
    final a4 = Float32x4List.view(a.buffer, a.offsetInBytes, a.length ~/ 4);
    final b4 = Float32x4List.view(b.buffer, b.offsetInBytes, b.length ~/ 4);
    var acc = Float32x4.zero();
    for (var i = 0; i < a4.length; i++) {
      acc += a4[i] * b4[i];
    }
    return acc.x + acc.y + acc.z + acc.w;
  }

  /// Stored form of a unit vector: one signed byte per value and the scale
  /// that turns the bytes back into floats. 384 bytes instead of 1536, for a
  /// cosine off by about 0.001.
  static ({Uint8List bytes, double scale}) quantize(Float32List v) {
    var max = 0.0;
    for (final x in v) {
      if (x.abs() > max) max = x.abs();
    }
    final scale = max == 0 ? 1.0 : max / 127;
    final out = Int8List(v.length);
    for (var i = 0; i < v.length; i++) {
      out[i] = (v[i] / scale).round().clamp(-127, 127);
    }
    return (bytes: Uint8List.view(out.buffer), scale: scale);
  }

  /// The floats of a [quantize]d vector.
  static Float32List dequantize(Uint8List bytes, double scale) {
    final q = Int8List.view(bytes.buffer, bytes.offsetInBytes, bytes.length);
    final out = Float32List(q.length);
    for (var i = 0; i < q.length; i++) {
      out[i] = q[i] * scale;
    }
    return out;
  }

  /// The unit mean of [vectors]: what a note is about, as a whole.
  static Float32List mean(Iterable<Float32List> vectors, int dimension) {
    final out = Float32List(dimension);
    for (final v in vectors) {
      for (var i = 0; i < dimension; i++) {
        out[i] += v[i];
      }
    }
    return normalize(out);
  }
}
