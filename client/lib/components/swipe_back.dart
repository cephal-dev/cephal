import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// A swipe to the right over [child] calls [onBack] (FR-4.4): with a finger,
/// or with two fingers on a trackpad (the system's pan gesture).
///
/// It is a horizontal drag in the gesture arena, so a vertical scroll, a
/// horizontal list under the pointer and a tile held to be dragged keep
/// their gesture. The mouse is left out: dragging with it moves tiles.
class SwipeBack extends StatefulWidget {
  /// Null when there is nowhere to go back to: no gesture is taken.
  final VoidCallback? onBack;
  final Widget child;

  const SwipeBack({super.key, required this.onBack, required this.child});

  /// How far to the right a slow swipe goes before it counts.
  static const distance = 80.0;

  /// A quick flick counts from this distance, at this speed (pixels / s).
  static const flickDistance = 32.0;
  static const flickVelocity = 600.0;

  static const _devices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };

  @override
  State<SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<SwipeBack> {
  Offset? _start;
  Offset _moved = Offset.zero;

  void _onStart(DragStartDetails details) {
    _start = details.globalPosition;
    _moved = Offset.zero;
  }

  void _onUpdate(DragUpdateDetails details) {
    final start = _start;
    if (start != null) _moved = details.globalPosition - start;
  }

  /// Decided once, when the fingers leave: one swipe goes up one folder, and
  /// a swipe brought back to where it began does nothing.
  void _onEnd(DragEndDetails details) {
    if (_start == null) return;
    _start = null;
    // Alone in the arena (an empty folder), the drag also gets movements that
    // are mostly vertical.
    if (_moved.dx < _moved.dy.abs() * 1.5) return;
    final velocity = details.primaryVelocity ?? 0;
    // Flicked back to the left: the swipe is called off.
    if (velocity <= -SwipeBack.flickVelocity) return;
    if (_moved.dx >= SwipeBack.distance ||
        (_moved.dx >= SwipeBack.flickDistance &&
            velocity >= SwipeBack.flickVelocity)) {
      widget.onBack?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.onBack != null;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      supportedDevices: SwipeBack._devices,
      // The back button of the bar already does this for assistive tools.
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: active ? _onStart : null,
      onHorizontalDragUpdate: active ? _onUpdate : null,
      onHorizontalDragEnd: active ? _onEnd : null,
      onHorizontalDragCancel: active ? () => _start = null : null,
      child: widget.child,
    );
  }
}
