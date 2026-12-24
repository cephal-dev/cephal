import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Scrolls a list while something is dragged near its top or bottom (FR-4.3):
/// without it, only the folders on the screen could take a tile.
///
/// The pointer is followed by itself, not through the tile dragged: that one
/// may scroll off the screen, and then tells nothing any more.
class DragAutoScroll extends StatefulWidget {
  const DragAutoScroll({
    super.key,
    required this.dragging,
    required this.start,
    required this.builder,
    this.bottomInset = 0,
    this.leftInset = 0,
  });

  /// Whether something is being dragged.
  final bool dragging;

  /// Where the drag began, on the screen.
  final Offset Function() start;

  /// What is at the bottom, or the left, of the list and takes the drag
  /// itself: it does not scroll there.
  final double bottomInset;
  final double leftInset;

  /// The list, which scrolls with the controller given.
  final Widget Function(ScrollController controller) builder;

  /// How far from an edge it starts to scroll.
  static const zone = 88.0;

  /// Its speed, in pixels a second: at the start of the zone, at the edge.
  static const slowest = 80.0;
  static const fastest = 1000.0;

  /// How far the pointer moves first: a tile taken near an edge stays there.
  static const slop = 12.0;

  @override
  State<DragAutoScroll> createState() => _DragAutoScrollState();
}

class _DragAutoScrollState extends State<DragAutoScroll>
    with SingleTickerProviderStateMixin {
  final _controller = ScrollController();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// The last move of the drag.
  PointerMoveEvent? _move;
  var _following = false;
  var _moved = false;

  @override
  void initState() {
    super.initState();
    if (widget.dragging) _follow();
  }

  @override
  void didUpdateWidget(DragAutoScroll old) {
    super.didUpdateWidget(old);
    if (widget.dragging != old.dragging) {
      widget.dragging ? _follow() : _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    _ticker.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _follow() {
    if (_following) return;
    _following = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  void _stop() {
    if (_following) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    }
    _following = _moved = false;
    _move = null;
    if (_ticker.isActive) _ticker.stop();
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerMoveEvent || event.synthesized) return;
    if (_move != null && event.pointer != _move!.pointer) return;
    _move = event;
    _moved |= (event.position - widget.start()).distance > DragAutoScroll.slop;
    if (_speed == 0) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Pixels a second, down when positive; 0 away from the edges, or at the
  /// end of the list.
  double get _speed {
    final move = _move;
    final box = context.findRenderObject();
    if (move == null ||
        !_moved ||
        box is! RenderBox ||
        !box.hasSize ||
        !_controller.hasClients) {
      return 0;
    }
    final at = box.globalToLocal(move.position);
    final height = box.size.height - widget.bottomInset;
    // Above the list is the path, whose folders take the tile.
    if (at.dy < 0 || at.dy > height) return 0;
    if (at.dx < widget.leftInset || at.dx > box.size.width) return 0;
    final zone = DragAutoScroll.zone.clamp(0.0, height / 3);
    final position = _controller.position;
    double pace(double depth) =>
        DragAutoScroll.slowest +
        (DragAutoScroll.fastest - DragAutoScroll.slowest) * depth * depth;
    if (at.dy < zone && position.extentBefore > 0) {
      return -pace(1 - at.dy / zone);
    }
    if (at.dy > height - zone && position.extentAfter > 0) {
      return pace(1 - (height - at.dy) / zone);
    }
    return 0;
  }

  void _tick(Duration elapsed) {
    final speed = _speed;
    if (speed == 0) return _ticker.stop();
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final position = _controller.position;
    _controller.jumpTo(
      (position.pixels + speed * seconds).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    // The list moved under a pointer that did not: what is dragged must see
    // the folder that is under it now, or it would go into the one before.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final move = _move;
      if (move == null || !_following) return;
      GestureBinding.instance.pointerRouter.route(
        move.copyWith(delta: Offset.zero, synthesized: true),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}
