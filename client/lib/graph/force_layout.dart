import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/native/kernels.dart';

/// What [ForceLayout.run] places: nodes 0 to [count] - 1 and the edges
/// between them, by index, so that it can be sent to an isolate as is.
class LayoutInput {
  LayoutInput({
    required this.count,
    required this.edgesA,
    required this.edgesB,
    this.start,
    this.fixed,
    this.iterations,
  });

  final int count;
  final Int32List edgesA;
  final Int32List edgesB;

  /// Where to start from, `x0, y0, x1, y1…`; NaN for a node to place. A
  /// graph drawn again (another centre, another filter) moves from where it
  /// was instead of jumping.
  final Float32List? start;

  /// A node held at (0, 0): the centre of the local graph.
  final int? fixed;

  /// Steps of the simulation; by default fewer for bigger graphs.
  final int? iterations;
}

/// A force-directed layout (FR-8.5), drawn by the app: every pair of nodes
/// pushes apart, every edge pulls its ends together, and a weak pull to the
/// middle keeps the parts that are not joined in sight (Fruchterman and
/// Reingold, with a cooling step). The same input gives the same result.
class ForceLayout {
  ForceLayout._();

  /// The length an edge settles at, in logical pixels.
  static const edgeLength = 70.0;

  /// The layout, off the UI thread (FR-8.5).
  static Future<Float32List> compute(LayoutInput input) =>
      Isolate.run(() => run(input));

  /// Positions `x0, y0, x1, y1…`, around (0, 0).
  static Float32List run(LayoutInput input) {
    final n = input.count;
    final pos = Float32List(n * 2);
    if (n == 0) return pos;

    // Nodes with no start go on a sunflower spiral: spread, no two at the
    // same place, and the first ones (the centre, the most linked) inside.
    const golden = 2.399963229728653;
    final start = input.start;
    for (var i = 0; i < n; i++) {
      final sx = start == null ? double.nan : start[i * 2];
      final sy = start == null ? double.nan : start[i * 2 + 1];
      if (sx.isFinite && sy.isFinite) {
        pos[i * 2] = sx;
        pos[i * 2 + 1] = sy;
      } else {
        final r = edgeLength * 0.6 * math.sqrt(i + 0.5);
        pos[i * 2] = r * math.cos(i * golden);
        pos[i * 2 + 1] = r * math.sin(i * golden);
      }
    }
    final fixed = input.fixed;
    if (fixed != null && fixed < n) {
      pos[fixed * 2] = 0;
      pos[fixed * 2 + 1] = 0;
    }
    if (n == 1) return pos;

    // Pairs times steps stays near 150 million: about a second for 500
    // nodes, still bearable for a big local graph.
    final iterations =
        input.iterations ?? (1.5e8 / (n * n)).round().clamp(40, 300);
    // A graph started from known places only settles: no big moves.
    final placed = start != null;
    var temperature = edgeLength * (placed ? 0.6 : 3.0);
    final cooling = temperature / iterations;

    const k = edgeLength;
    const k2 = k * k;
    final x = Float32List(n);
    final y = Float32List(n);
    for (var i = 0; i < n; i++) {
      x[i] = pos[i * 2];
      y[i] = pos[i * 2 + 1];
    }
    final dx = Float32List(n);
    final dy = Float32List(n);
    final a = input.edgesA;
    final b = input.edgesB;
    // Heavier pull to the middle for crowded graphs, so they stay round.
    final gravity = 0.02 + 0.03 * math.min(1, n / 500);

    for (var it = 0; it < iterations; it++) {
      dx.fillRange(0, n, 0);
      dy.fillRange(0, n, 0);

      repel(x, y, dx, dy, k2: k2);

      for (var e = 0; e < a.length; e++) {
        final i = a[e];
        final j = b[e];
        if (i == j) continue;
        final ex = x[i] - x[j];
        final ey = y[i] - y[j];
        final d = math.sqrt(ex * ex + ey * ey);
        if (d < 1e-6) continue;
        final f = d / k;
        dx[i] -= ex * f;
        dy[i] -= ey * f;
        dx[j] += ex * f;
        dy[j] += ey * f;
      }

      for (var i = 0; i < n; i++) {
        if (i == fixed) continue;
        var fx = dx[i] - gravity * x[i] * k / edgeLength;
        var fy = dy[i] - gravity * y[i] * k / edgeLength;
        final d = math.sqrt(fx * fx + fy * fy);
        if (d < 1e-9) continue;
        final step = math.min(d, temperature) / d;
        x[i] += fx * step;
        y[i] += fy * step;
      }
      temperature = math.max(temperature - cooling, edgeLength * 0.02);
    }
    for (var i = 0; i < n; i++) {
      pos[i * 2] = x[i];
      pos[i * 2 + 1] = y[i];
    }
    return pos;
  }
}
