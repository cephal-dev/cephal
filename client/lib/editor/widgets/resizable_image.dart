import 'dart:math';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// An image of a note at the size the user gave it (FR-3.33), with what
/// changes it: two fingers on it, a grip in its corner to drag, a button that
/// lists a few sizes, and the cross that removes it.
///
/// The size is a share of the width of the text, so that it suits a phone and
/// a computer alike; the file is never touched, and an image is never drawn
/// larger than it is.
class ResizableImage extends StatefulWidget {
  const ResizableImage({
    super.key,
    required this.child,
    this.percent,
    this.onPercent,
    this.onRemove,
  });

  final Widget child;

  /// The most of the text's width it takes, in percent; null for all of it.
  final int? percent;

  /// Keeps another size; null where it cannot be changed.
  final ValueChanged<int?>? onPercent;
  final VoidCallback? onRemove;

  static const min = 10;

  /// The sizes of the button: small, medium, large, full width.
  static const choices = [25, 50, 75, 100];

  /// [percent] as kept: the full width is no size at all.
  static int? kept(int percent) =>
      percent >= 100 ? null : percent.clamp(min, 100);

  static const gripKey = ValueKey('image-grip');
  static const sizeKey = ValueKey('image-size');
  static const labelKey = ValueKey('image-size-label');

  /// The room of the two buttons.
  static const _buttons = 84.0;

  @override
  State<ResizableImage> createState() => _ResizableImageState();
}

class _ResizableImageState extends State<ResizableImage> {
  /// Around the image as it is drawn, which may be smaller than its share.
  final _image = GlobalKey();
  var _over = false;

  /// While the grip is dragged: the width at its start, how far it went, and
  /// the size it gives.
  double? _from;
  var _moved = 0.0;
  int? _dragged;

  static bool get _touch =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  void _start() {
    final box = _image.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    setState(() {
      _from = box.size.width;
      _moved = 0;
    });
  }

  void _update(DragUpdateDetails details, double room) {
    final from = _from;
    if (from == null || room <= 0) return;
    _moved += details.delta.dx;
    _to(from + _moved, room);
  }

  /// Draws it [width] wide, until the fingers leave.
  void _to(double width, double room) {
    var percent = (width / room * 100).round().clamp(ResizableImage.min, 100);
    // The sizes of the button are easy to come back to.
    for (final choice in ResizableImage.choices) {
      if ((percent - choice).abs() <= 1) percent = choice;
    }
    if (percent != _dragged) setState(() => _dragged = percent);
  }

  void _end() {
    final percent = _dragged;
    setState(() => _from = _dragged = null);
    if (percent == null) return;
    widget.onPercent?.call(ResizableImage.kept(percent));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canResize = widget.onPercent != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth;
        final percent = _dragged ?? widget.percent ?? 100;
        final width = room * percent / 100;
        // Beside a small image, so as not to hide it.
        final beside = room - width >= ResizableImage._buttons;
        final buttons = _buttons(l10n, percent);
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: max(1, width)),
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _over = true),
                      onExit: (_) => setState(() => _over = false),
                      child: Stack(
                        children: [
                          _pinched(
                            room,
                            KeyedSubtree(key: _image, child: widget.child),
                          ),
                          if (canResize && (_touch || _over || _from != null))
                            PositionedDirectional(
                              end: 0,
                              bottom: 0,
                              child: _grip(l10n, room),
                            ),
                          if (_dragged case final dragged?)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Center(child: _Label('$dragged %')),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (beside)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 4,
                        top: 8,
                      ),
                      child: buttons,
                    ),
                ],
              ),
              if (!beside)
                PositionedDirectional(top: 10, end: 2, child: buttons),
            ],
          ),
        );
      },
    );
  }

  /// Two fingers on [image], brought closer or apart, on a phone.
  Widget _pinched(double room, Widget image) {
    if (!_touch || widget.onPercent == null) return image;
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _PinchRecognizer:
            GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(
              _PinchRecognizer.new,
              (pinch) =>
                  pinch
                    ..onStart = (details) {
                      if (details.pointerCount > 1) _start();
                    }
                    ..onUpdate = (details) {
                      final from = _from;
                      if (from == null || details.pointerCount < 2) return;
                      _to(from * details.scale, room);
                    }
                    ..onEnd = (details) {
                      if (_from != null) _end();
                    },
            ),
      },
      child: image,
    );
  }

  Widget _grip(AppLocalizations l10n, double room) => MouseRegion(
    cursor: SystemMouseCursors.resizeUpLeftDownRight,
    child: Tooltip(
      message: l10n.imageResize,
      child: GestureDetector(
        key: ResizableImage.gripKey,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragStart: (_) => _start(),
        onHorizontalDragUpdate: (d) => _update(d, room),
        onHorizontalDragEnd: (_) => _end(),
        onHorizontalDragCancel: () => setState(() => _from = _dragged = null),
        // Not on the side: a computer has the handle that moves the block
        // there. A finger gets a larger place than what is drawn.
        child: Padding(
          padding: EdgeInsets.all(_touch ? 8 : 4),
          child: Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(
              color: Colors.black45,
              shape: BoxShape.circle,
            ),
            child: Transform.flip(
              flipX: true,
              child: const Icon(
                Icons.open_in_full,
                size: 15,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buttons(AppLocalizations l10n, int percent) {
    final style = IconButton.styleFrom(
      backgroundColor: Colors.black45,
      foregroundColor: Colors.white,
    );
    String name(int size) => switch (size) {
      25 => l10n.imageSmall,
      50 => l10n.imageMedium,
      75 => l10n.imageLarge,
      _ => l10n.imageFull,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onPercent != null)
          PopupMenuButton<int>(
            key: ResizableImage.sizeKey,
            tooltip: l10n.imageSize,
            icon: const Icon(Icons.photo_size_select_large, size: 16),
            style: style.copyWith(visualDensity: VisualDensity.compact),
            onOpened: HapticFeedback.selectionClick,
            onSelected: (size) => widget.onPercent!(ResizableImage.kept(size)),
            itemBuilder:
                (_) => [
                  for (final size in ResizableImage.choices)
                    CheckedPopupMenuItem(
                      key: ValueKey('image-size-$size'),
                      value: size,
                      checked: percent == size,
                      child: Text(name(size)),
                    ),
                ],
          ),
        if (!_touch) const SizedBox(width: 4),
        if (widget.onRemove != null)
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            tooltip: l10n.remove,
            visualDensity: VisualDensity.compact,
            style: style,
            onPressed: widget.onRemove,
          ),
      ],
    );
  }
}

/// A pinch, which takes the two fingers as soon as the second one is down:
/// the scroll of the note and the swipe that closes it would else win when
/// the fingers go apart up and down, or sideways. One finger is left to them.
class _PinchRecognizer extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (pointerCount == 2) resolve(GestureDisposition.accepted);
  }
}

/// The size while it is being changed.
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: ResizableImage.labelKey,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.black87,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: const TextStyle(color: Colors.white)),
  );
}
