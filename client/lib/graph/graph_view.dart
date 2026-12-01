import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/graph/graph_model.dart';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// The graph drawn by the app (FR-8.5): pan with a drag, zoom with a pinch or
/// the mouse wheel, tap a node to select it (FR-8.3). A new layout moves the
/// nodes from where they were to where they go, and fits the view.
class GraphView extends StatefulWidget {
  const GraphView({
    super.key,
    required this.graph,
    required this.positions,
    required this.onSelect,
    this.centerId,
    this.selectedId,
    this.semanticLabel,
  });

  final NoteGraph graph;

  /// `x0, y0, x1, y1…` in the order of [NoteGraph.nodes].
  final Float32List positions;

  /// A tap on a node gives its id; a tap elsewhere gives null.
  final ValueChanged<String?> onSelect;

  /// Drawn larger, with its label always shown.
  final String? centerId;
  final String? selectedId;

  /// What a screen reader says of the drawing.
  final String? semanticLabel;

  @override
  State<GraphView> createState() => GraphViewState();
}

class GraphViewState extends State<GraphView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  )..addListener(() => setState(() {}));

  /// Where each node comes from and goes to, by id.
  Map<String, Offset> _from = {};
  Map<String, Offset> _to = {};

  double _scale = 1;
  Offset _offset = Offset.zero;
  double _fromScale = 1;
  Offset _fromOffset = Offset.zero;
  double _toScale = 1;
  Offset _toOffset = Offset.zero;

  Size? _size;
  bool _needsFit = true;
  String? _hovered;

  double _gestureScale = 1;
  Offset _gestureFocus = Offset.zero;

  @override
  void initState() {
    super.initState();
    _to = _positionsOf(widget.graph, widget.positions);
    _from = _to;
  }

  @override
  void didUpdateWidget(GraphView old) {
    super.didUpdateWidget(old);
    if (!identical(old.positions, widget.positions) ||
        !identical(old.graph, widget.graph)) {
      final now = _current();
      final next = _positionsOf(widget.graph, widget.positions);
      // A node that was not there comes from its first neighbour still on
      // screen, or from where it goes.
      _from = {
        for (final e in next.entries)
          e.key: now[e.key] ?? _origin(e.key, now) ?? e.value,
      };
      _to = next;
      _fromScale = _scale;
      _fromOffset = _offset;
      _needsFit = true;
      _fit(animate: true);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  Offset? _origin(String id, Map<String, Offset> now) {
    for (final other in widget.graph.neighbours(id)) {
      final at = now[other];
      if (at != null) return at;
    }
    return null;
  }

  static Map<String, Offset> _positionsOf(NoteGraph graph, Float32List p) => {
    for (var i = 0; i < graph.nodes.length && i * 2 + 1 < p.length; i++)
      graph.nodes[i].id: Offset(p[i * 2], p[i * 2 + 1]),
  };

  double get _t => Curves.easeOutCubic.transform(_motion.value);

  Map<String, Offset> _current() {
    if (!_motion.isAnimating) return _to;
    final t = _t;
    return {
      for (final e in _to.entries)
        e.key: Offset.lerp(_from[e.key] ?? e.value, e.value, t)!,
    };
  }

  /// The scale and offset that show every node, with a margin.
  void _fit({required bool animate}) {
    final size = _size;
    if (size == null || !_needsFit) return;
    _needsFit = false;
    var scale = 1.0;
    var offset = Offset(size.width / 2, size.height / 2);
    if (_to.isNotEmpty) {
      var minX = double.infinity, minY = double.infinity;
      var maxX = -double.infinity, maxY = -double.infinity;
      for (final p in _to.values) {
        minX = math.min(minX, p.dx);
        minY = math.min(minY, p.dy);
        maxX = math.max(maxX, p.dx);
        maxY = math.max(maxY, p.dy);
      }
      const margin = 48.0;
      final w = math.max(maxX - minX, 1.0);
      final h = math.max(maxY - minY, 1.0);
      scale = math
          .min((size.width - margin * 2) / w, (size.height - margin * 2) / h)
          .clamp(0.05, 1.6);
      final middle = Offset((minX + maxX) / 2, (minY + maxY) / 2);
      offset = Offset(size.width / 2, size.height / 2) - middle * scale;
    }
    _toScale = scale;
    _toOffset = offset;
    if (animate) {
      _motion.forward(from: 0);
    } else {
      _scale = scale;
      _offset = offset;
      _fromScale = scale;
      _fromOffset = offset;
      _from = _to;
    }
  }

  void _stepTransform() {
    if (_motion.isAnimating) {
      final t = _t;
      _scale = _fromScale + (_toScale - _fromScale) * t;
      _offset = Offset.lerp(_fromOffset, _toOffset, t)!;
    } else if (_motion.status == AnimationStatus.completed && _from != _to) {
      _scale = _toScale;
      _offset = _toOffset;
      _from = _to;
    }
  }

  Offset _toScreen(Offset world) => world * _scale + _offset;

  /// Where node [id] is drawn, for tests.
  @visibleForTesting
  Offset? screenPositionOf(String id) {
    final p = _current()[id];
    return p == null ? null : _toScreen(p);
  }

  String? _hit(Offset screen) {
    final positions = _current();
    String? best;
    var bestD = double.infinity;
    for (final n in widget.graph.nodes) {
      final p = positions[n.id];
      if (p == null) continue;
      final d = (_toScreen(p) - screen).distance;
      final reach =
          _GraphPainter.screenRadius(n, _scale, n.id == widget.centerId) + 10;
      if (d <= reach && d < bestD) {
        bestD = d;
        best = n.id;
      }
    }
    return best;
  }

  void _stopMotion() {
    if (_motion.isAnimating) {
      _motion.stop();
      _from = _to;
    }
  }

  void _zoomAt(Offset focus, double factor) {
    final scale = (_scale * factor).clamp(0.05, 6.0);
    final world = (focus - _offset) / _scale;
    setState(() {
      _scale = scale;
      _offset = focus - world * scale;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (_size != size) {
          _size = size;
          _needsFit = true;
          _fit(animate: false);
        }
        _stepTransform();
        final selected = widget.selectedId ?? _hovered;
        return Semantics(
          label: widget.semanticLabel,
          child: MouseRegion(
            onHover: (e) {
              final id = _hit(e.localPosition);
              if (id != _hovered) setState(() => _hovered = id);
            },
            onExit: (_) => setState(() => _hovered = null),
            cursor:
                _hovered != null ? SystemMouseCursors.click : MouseCursor.defer,
            child: Listener(
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  _stopMotion();
                  _zoomAt(
                    e.localPosition,
                    math.pow(0.998, e.scrollDelta.dy).toDouble(),
                  );
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => widget.onSelect(_hit(d.localPosition)),
                onScaleStart: (d) {
                  _stopMotion();
                  _gestureScale = 1;
                  _gestureFocus = d.localFocalPoint;
                },
                onScaleUpdate: (d) {
                  setState(() {
                    _offset += d.localFocalPoint - _gestureFocus;
                    _gestureFocus = d.localFocalPoint;
                  });
                  if (d.scale != _gestureScale) {
                    _zoomAt(d.localFocalPoint, d.scale / _gestureScale);
                    _gestureScale = d.scale;
                  }
                },
                child: CustomPaint(
                  size: size,
                  painter: _GraphPainter(
                    graph: widget.graph,
                    positions: _current(),
                    scale: _scale,
                    offset: _offset,
                    centerId: widget.centerId,
                    selectedId: selected,
                    highlight:
                        selected == null
                            ? const {}
                            : widget.graph.neighbours(selected),
                    scheme: scheme,
                    textStyle:
                        Theme.of(context).textTheme.labelSmall ??
                        const TextStyle(fontSize: 11),
                    textDirection: Directionality.of(context),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.graph,
    required this.positions,
    required this.scale,
    required this.offset,
    required this.centerId,
    required this.selectedId,
    required this.highlight,
    required this.scheme,
    required this.textStyle,
    required this.textDirection,
  });

  final NoteGraph graph;
  final Map<String, Offset> positions;
  final double scale;
  final Offset offset;
  final String? centerId;
  final String? selectedId;
  final Set<String> highlight;
  final ColorScheme scheme;
  final TextStyle textStyle;
  final TextDirection textDirection;

  /// The radius of a node on screen: bigger for the most linked notes.
  static double screenRadius(GraphNode n, double scale, bool center) {
    final world =
        n.isTag
            ? 4.5
            : math.min(5 + 1.6 * math.sqrt(n.degree.toDouble()), 16.0) +
                (center ? 4 : 0);
    return math.max(world * scale, center ? 5 : 2.5);
  }

  Offset _screen(Offset world) => world * scale + offset;

  @override
  void paint(Canvas canvas, Size size) {
    final focus = selectedId;
    final area = (Offset.zero & size).inflate(40);

    final edgePaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
    for (final e in graph.edges) {
      final a = positions[e.source];
      final b = positions[e.target];
      if (a == null || b == null) continue;
      final sa = _screen(a);
      final sb = _screen(b);
      if (!area.contains(sa) && !area.contains(sb)) {
        // Both ends off screen: the edge may still cross it, rarely worth it.
        if (!Rect.fromPoints(sa, sb).overlaps(area)) continue;
      }
      final touches = focus != null && (e.source == focus || e.target == focus);
      final Color color = switch (e.kind) {
        GraphEdgeKind.link => scheme.outline,
        GraphEdgeKind.reference => scheme.tertiary,
        GraphEdgeKind.tag => scheme.secondary,
      };
      final alpha =
          focus == null
              ? (e.kind == GraphEdgeKind.tag ? 0.35 : 0.6)
              : touches
              ? 0.95
              : 0.12;
      edgePaint
        ..color = (touches ? scheme.primary : color).withValues(alpha: alpha)
        ..strokeWidth =
            (e.kind == GraphEdgeKind.tag ? 0.8 : 1.2) *
            (touches ? 1.8 : 1) *
            math.sqrt(scale.clamp(0.3, 2.0));
      canvas.drawLine(sa, sb, edgePaint);
    }

    // Labels for the nodes that matter most when zoomed out, all of them
    // when zoomed in.
    final byDegree = [...graph.nodes]
      ..sort((a, b) => b.degree.compareTo(a.degree));
    final labelled = <String>{
      if (centerId != null) centerId!,
      if (focus != null) focus,
      ...highlight,
      if (scale >= 1.1)
        ...graph.nodes.map((n) => n.id)
      else if (scale >= 0.45)
        ...byDegree.take(scale >= 0.8 ? 40 : 15).map((n) => n.id),
    };

    final fill = Paint();
    final ring =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
    var labels = 0;
    for (final n in graph.nodes) {
      final p = positions[n.id];
      if (p == null) continue;
      final s = _screen(p);
      if (!area.contains(s)) continue;
      final isCenter = n.id == centerId;
      final r = screenRadius(n, scale, isCenter);
      final dim = focus != null && n.id != focus && !highlight.contains(n.id);
      final base = n.isTag ? scheme.secondary : scheme.primary;
      fill.color = base.withValues(alpha: dim ? 0.3 : 1);
      if (n.isTag) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: s, radius: r),
            Radius.circular(r * 0.35),
          ),
          fill,
        );
      } else {
        canvas.drawCircle(s, r, fill);
      }
      if (isCenter || n.id == focus) {
        ring.color = isCenter ? scheme.tertiary : scheme.primary;
        canvas.drawCircle(s, r + 3, ring);
      }

      if (labels < 250 && labelled.contains(n.id)) {
        labels++;
        final painter = TextPainter(
          text: TextSpan(
            text: n.isTag ? '#${n.label}' : _short(n.label),
            style: textStyle.copyWith(
              color: scheme.onSurface.withValues(alpha: dim ? 0.45 : 0.9),
              fontWeight:
                  isCenter || n.id == focus ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          textDirection: textDirection,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: 180);
        final at = s + Offset(-painter.width / 2, r + 3);
        // A halo of the background behind the text, over the edges.
        final box = (at & painter.size).inflate(2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(3)),
          Paint()..color = scheme.surface.withValues(alpha: 0.75),
        );
        painter.paint(canvas, at);
      }
    }
  }

  static String _short(String label) {
    final t = label.trim();
    return t.isEmpty ? '·' : t;
  }

  @override
  bool shouldRepaint(_GraphPainter old) => true;
}
