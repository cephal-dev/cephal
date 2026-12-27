import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// The line at one end of a selection, on screen.
typedef RangeLineEnd = ({Offset top, Offset bottom});

/// The two handles of a selection over several blocks made with a finger
/// (FR-3.34), laid over the note. They look like the system's.
class RangeHandles extends LeafRenderObjectWidget {
  const RangeHandles({
    super.key,
    required this.repaint,
    required this.end,
    required this.onGrab,
  });

  /// Told when the selection or the scrolling of the note changes.
  final Listenable repaint;

  /// Where an end is, null when it is not on screen.
  final RangeLineEnd? Function({required bool start}) end;

  /// A finger is put on a handle.
  final void Function(PointerDownEvent event, {required bool start}) onGrab;

  /// How far under its line a handle goes.
  static const reach = 24.0;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderRangeHandles(
    repaint,
    end,
    onGrab,
    _colorOf(context),
    Theme.of(context).platform == TargetPlatform.iOS,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRangeHandles renderObject,
  ) {
    renderObject
      ..repaint = repaint
      ..end = end
      ..onGrab = onGrab
      ..color = _colorOf(context)
      ..sticks = Theme.of(context).platform == TargetPlatform.iOS;
  }

  static Color _colorOf(BuildContext context) =>
      TextSelectionTheme.of(context).selectionHandleColor ??
      Theme.of(context).colorScheme.primary;
}

class RenderRangeHandles extends RenderBox {
  RenderRangeHandles(
    this._repaint,
    this.end,
    this.onGrab,
    this._color,
    this._sticks,
  );

  RangeLineEnd? Function({required bool start}) end;
  void Function(PointerDownEvent event, {required bool start}) onGrab;

  Listenable _repaint;
  set repaint(Listenable value) {
    if (attached) {
      _repaint.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _repaint = value;
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  /// iOS draws a stick along the line with a ball at its end, Android a drop
  /// under the line.
  bool _sticks;
  set sticks(bool value) {
    if (value == _sticks) return;
    _sticks = value;
    markNeedsPaint();
  }

  static const _drop = 11.0;
  static const _ball = 6.0;

  // The finger moves a handle, never the page under it (a swipe to the right
  // closes the note).
  late EagerGestureRecognizer _eager;

  List<RangeLineEnd?> _painted = const [null, null];

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _eager = EagerGestureRecognizer();
    _repaint.addListener(markNeedsPaint);
    SchedulerBinding.instance.addPostFrameCallback(_follow);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    _eager.dispose();
    super.detach();
  }

  List<RangeLineEnd?> get _ends => [end(start: true), end(start: false)];

  /// The lines may have moved with no scrolling (the keyboard comes up, the
  /// screen turns): the handles go after them.
  void _follow(Duration _) {
    if (!attached) return;
    if (!listEquals(_painted, _ends)) markNeedsPaint();
    SchedulerBinding.instance.addPostFrameCallback(_follow);
  }

  /// The place of a handle in this box, null when its line is out of it.
  RangeLineEnd? _local(RangeLineEnd? end) {
    if (end == null) return null;
    final top = globalToLocal(end.top), bottom = globalToLocal(end.bottom);
    if (bottom.dy < 0 || bottom.dy > size.height + 1) return null;
    return (top: top, bottom: bottom);
  }

  Offset _center(RangeLineEnd line, {required bool start}) =>
      _sticks
          ? (start
              ? line.top - const Offset(0, _ball)
              : line.bottom + const Offset(0, _ball))
          : line.bottom + Offset(start ? -_drop : _drop, _drop);

  /// The handle at [position], the closest one when both are.
  bool? _handleAt(Offset position) {
    bool? found;
    var closest = double.infinity;
    for (final start in [true, false]) {
      final line = _local(end(start: start));
      if (line == null) continue;
      final center = _center(line, start: start);
      final reach = Rect.fromCircle(
        center: center,
        radius: kMinInteractiveDimension / 2,
      );
      final distance = (position - center).distance;
      if (!reach.contains(position) || distance >= closest) continue;
      closest = distance;
      found = start;
    }
    return found;
  }

  @override
  bool hitTestSelf(Offset position) => _handleAt(position) != null;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent) return;
    final start = _handleAt(entry.localPosition);
    if (start == null) return;
    _eager.addPointer(event);
    onGrab(event, start: start);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _painted = _ends;
    final paint = Paint()..color = _color;
    for (final start in [true, false]) {
      final line = _local(_painted[start ? 0 : 1]);
      if (line == null) continue;
      final center = _center(line, start: start) + offset;
      final top = line.top + offset, bottom = line.bottom + offset;
      if (_sticks) {
        context.canvas
          ..drawCircle(center, _ball, paint)
          ..drawRect(
            Rect.fromLTRB(top.dx - 1, top.dy, top.dx + 1, bottom.dy),
            paint,
          );
      } else {
        context.canvas
          ..drawCircle(center, _drop, paint)
          ..drawRect(Rect.fromPoints(center, bottom), paint);
      }
    }
  }
}
