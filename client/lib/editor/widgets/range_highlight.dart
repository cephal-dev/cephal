import 'package:Cephal/editor/editor_block.dart';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The colour text fields draw their selection with.
Color rangeColorOf(BuildContext context) =>
    TextSelectionTheme.of(context).selectionColor ??
    Theme.of(context).colorScheme.primary.withValues(alpha: 0.4);

/// Draws, behind the text field of [block], its part of a selection over
/// several blocks (FR-3.34): a field draws its own selection only while it has
/// the focus, and only one field has it.
class RangeHighlight extends SingleChildRenderObjectWidget {
  const RangeHighlight({super.key, required this.block, required super.child});

  final EditorBlock block;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRangeHighlight(block, rangeColorOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderRangeHighlight)
      ..block = block
      ..color = rangeColorOf(context);
  }
}

/// The row of [block] in the note: tells where it is on screen, and draws over
/// a block with no text (an image, a table) that it is selected (FR-3.34).
class RangeRow extends SingleChildRenderObjectWidget {
  const RangeRow({
    super.key,
    required this.block,
    required this.whole,
    required super.child,
  });

  final EditorBlock block;

  /// Whether the block is selected whole or not at all.
  final bool whole;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRangeRow(block, rangeColorOf(context), whole);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderRangeRow)
      ..block = block
      ..whole = whole
      ..color = rangeColorOf(context);
  }
}

abstract class _RenderRange extends RenderProxyBox {
  _RenderRange(this._block, this._color);

  EditorBlock _block;
  EditorBlock get block => _block;
  set block(EditorBlock value) {
    if (identical(value, _block)) return;
    if (attached) stopListening();
    _block = value;
    if (attached) listen();
    markNeedsPaint();
  }

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  void listen() => _block.rangePart.addListener(markNeedsPaint);
  void stopListening() => _block.rangePart.removeListener(markNeedsPaint);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    listen();
  }

  @override
  void detach() {
    stopListening();
    super.detach();
  }
}

class _RenderRangeHighlight extends _RenderRange {
  _RenderRangeHighlight(super.block, super.color);

  /// The width drawn for an empty line, so that it shows as selected.
  static const _emptyLine = 6.0;

  // The field takes over, or stops, with the focus and its own selection.
  void _fieldChanged() {
    if (block.rangePart.value != null) markNeedsPaint();
  }

  @override
  void listen() {
    super.listen();
    block.focusNode.addListener(_fieldChanged);
    block.controller.addListener(_fieldChanged);
  }

  @override
  void stopListening() {
    block.focusNode.removeListener(_fieldChanged);
    block.controller.removeListener(_fieldChanged);
    super.stopListening();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final part = block.rangePart.value;
    final render = part == null ? null : block.renderEditable;
    if (part != null && render != null) {
      final own = block.selection;
      final byField =
          block.focusNode.hasFocus &&
          !own.isCollapsed &&
          own.start == part.start &&
          own.end == part.end;
      if (!byField) {
        final paint = Paint()..color = color;
        final at =
            offset +
            MatrixUtils.transformPoint(
              render.getTransformTo(this),
              Offset.zero,
            );
        if (block.text.isEmpty) {
          context.canvas.drawRect(
            at & Size(_emptyLine, render.size.height),
            paint,
          );
        } else if (!part.isCollapsed) {
          for (final box in render.getBoxesForSelection(
            TextSelection(baseOffset: part.start, extentOffset: part.end),
          )) {
            context.canvas.drawRect(box.toRect().shift(at), paint);
          }
        }
      }
    }
    super.paint(context, offset);
  }

  /// A field scrolls the note to its own caret. While the selection goes over
  /// other blocks, that would take the note back from under the mouse.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (block.inRange?.call() ?? false) return;
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }
}

class _RenderRangeRow extends _RenderRange {
  _RenderRangeRow(super.block, super.color, this._whole);

  bool _whole;
  set whole(bool value) {
    if (value == _whole) return;
    _whole = value;
    markNeedsPaint();
  }

  @override
  void listen() {
    super.listen();
    block.rowBox = this;
  }

  @override
  void stopListening() {
    if (identical(block.rowBox, this)) block.rowBox = null;
    super.stopListening();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_whole && block.rangePart.value != null) {
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(offset & size, const Radius.circular(4)),
        Paint()..color = color.withValues(alpha: color.a * 0.6),
      );
    }
  }
}
