import 'dart:math' as math;

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A row of the home list that slides under the finger (FR-4.16): to the
/// right it is pinned, or its pin taken away; to the left, nearly all the way,
/// it goes to the trash. What letting go would do is shown in the room the row
/// leaves, and takes its full color once the finger is far enough.
///
/// It is a horizontal drag in the gesture arena: the scroll of the list and a
/// row held to be moved (FR-4.3) keep their gesture.
class TileSwipe extends StatefulWidget {
  /// Pins the row or takes its pin away; null (a file, a link) leaves the
  /// swipe to the right to what is around it.
  final VoidCallback? onTogglePin;
  final bool isPinned;

  /// Ends once the row is deleted, or kept when that was called off.
  final Future<void> Function() onDelete;

  /// The left edge of the screen goes back to the folder above (FR-4.4): a
  /// swipe that begins there is not for the row.
  final bool leavesEdge;
  final Widget child;

  const TileSwipe({
    super.key,
    required this.onTogglePin,
    required this.isPinned,
    required this.onDelete,
    required this.leavesEdge,
    required this.child,
  });

  /// The width of the edge kept with [leavesEdge].
  static const edge = 40.0;

  /// How far to the right the row goes to be pinned; a quick flick counts
  /// from [flickDistance], at [flickVelocity] (pixels / s).
  static const pinDistance = 80.0;
  static const flickDistance = 32.0;
  static const flickVelocity = 600.0;

  /// How far to the left the row goes to be deleted, on a row this [width]:
  /// a long way, never a flick, and within reach of a thumb on a tablet.
  static double deleteDistance(double width) => math.min(width * 0.6, 320);

  @override
  State<TileSwipe> createState() => _TileSwipeState();
}

class _TileSwipeState extends State<TileSwipe>
    with SingleTickerProviderStateMixin {
  /// Where the row is, in pixels from its place.
  late final AnimationController _dx = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  /// Letting go now would act.
  bool _armed = false;

  /// The row is on its way to the trash.
  bool _deleting = false;

  double get _width => context.size?.width ?? 0;

  @override
  void dispose() {
    _dx.dispose();
    super.dispose();
  }

  void _onUpdate(DragUpdateDetails details) {
    if (_deleting) return;
    var to = _dx.value + (details.primaryDelta ?? 0);
    if (widget.onTogglePin == null) to = math.min(to, 0);
    _dx.value = to.clamp(-_width, _width);
    final armed =
        to >= TileSwipe.pinDistance || -to >= TileSwipe.deleteDistance(_width);
    if (armed == _armed) return;
    if (armed) HapticFeedback.mediumImpact();
    setState(() => _armed = armed);
  }

  Future<void> _onEnd(DragEndDetails details) async {
    if (_deleting) return;
    final at = _dx.value;
    final velocity = details.primaryVelocity ?? 0;
    // Flicked back towards its place: called off.
    final back = at > 0 ? velocity : -velocity;
    final calledOff = back <= -TileSwipe.flickVelocity;
    if (at < 0 && _armed && !calledOff) return _delete();
    final pinned =
        at > 0 &&
        !calledOff &&
        (_armed ||
            (at >= TileSwipe.flickDistance &&
                velocity >= TileSwipe.flickVelocity));
    final toggle = pinned ? widget.onTogglePin : null;
    // First back in its place: the pinned section above moves the list.
    await _backInPlace();
    toggle?.call();
  }

  Future<void> _delete() async {
    _deleting = true;
    await _moveTo(-_width);
    if (!mounted) return;
    try {
      await widget.onDelete();
    } finally {
      // Still there: the deletion was called off, or it failed.
      if (mounted) {
        _deleting = false;
        await _backInPlace();
      }
    }
  }

  Future<void> _backInPlace() async {
    await _moveTo(0);
    if (mounted && _armed && _dx.value == 0) setState(() => _armed = false);
  }

  /// Ends early, without a word, when a finger takes the row again.
  Future<void> _moveTo(double to) => _dx
      .animateTo(
        to,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      )
      .orCancel
      .catchError((Object _) {}, test: (e) => e is TickerCanceled);

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    // The buttons of the row do the same for assistive tools.
    excludeFromSemantics: true,
    gestures: {
      _RowDrag: GestureRecognizerFactoryWithHandlers<_RowDrag>(
        () => _RowDrag(debugOwner: this),
        (drag) =>
            drag
              ..from = widget.leavesEdge ? TileSwipe.edge : 0
              ..right = widget.onTogglePin != null
              ..onUpdate = _onUpdate
              ..onEnd = _onEnd
              ..onCancel = _backInPlace,
      ),
    },
    child: AnimatedBuilder(
      animation: _dx,
      child: widget.child,
      builder: (context, row) {
        final dx = _dx.value;
        return Stack(
          // The row keeps the width of the list.
          fit: StackFit.passthrough,
          children: [
            // Always there: the row keeps its place among the children, and
            // so its state, when the slide begins.
            Positioned.fill(
              child:
                  dx == 0
                      ? const SizedBox.shrink()
                      : _Action(
                        pin: dx > 0,
                        isPinned: widget.isPinned,
                        width: dx.abs(),
                        armed: _armed,
                      ),
            ),
            Transform.translate(offset: Offset(dx, 0), child: row),
          ],
        );
      },
    ),
  );
}

/// What letting go would do, in the [width] the row has left.
class _Action extends StatelessWidget {
  final bool pin;
  final bool isPinned;
  final double width;
  final bool armed;

  const _Action({
    required this.pin,
    required this.isPinned,
    required this.width,
    required this.armed,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final (back, front) = switch ((pin, armed)) {
      (true, true) => (scheme.primary, scheme.onPrimary),
      (true, false) => (scheme.primaryContainer, scheme.onPrimaryContainer),
      (false, true) => (scheme.error, scheme.onError),
      (false, false) => (scheme.errorContainer, scheme.onErrorContainer),
    };
    final side = pin ? Alignment.centerLeft : Alignment.centerRight;
    return Align(
      alignment: side,
      child: AnimatedContainer(
        key: ValueKey(pin ? 'swipe-pin' : 'swipe-delete'),
        duration: const Duration(milliseconds: 120),
        width: width,
        margin: const EdgeInsets.symmetric(vertical: 1),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: back,
          borderRadius: BorderRadius.circular(12),
        ),
        // The label stays at the edge, uncovered as the row goes.
        child: OverflowBox(
          alignment: side,
          minWidth: 0,
          maxWidth: TileSwipe.pinDistance,
          child: SizedBox(
            width: TileSwipe.pinDistance,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      !pin
                          ? Icons.delete_outline
                          : isPinned
                          ? Icons.push_pin_outlined
                          : Icons.push_pin,
                      size: 22,
                      color: front,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !pin
                          ? l10n.delete
                          : isPinned
                          ? l10n.unpin
                          : l10n.pinShort,
                      style: Theme.of(
                        context,
                      ).textTheme.labelMedium?.copyWith(color: front),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A horizontal drag of a finger on a row: not from the edge of the screen,
/// and to the right only when that does something.
class _RowDrag extends HorizontalDragGestureRecognizer {
  _RowDrag({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
        },
      );

  double from = 0;
  bool right = true;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.position.dx >= from && super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      (right || globalDistanceMoved < 0) &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
}
