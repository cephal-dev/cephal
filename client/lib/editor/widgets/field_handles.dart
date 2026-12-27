import 'package:Cephal/editor/editor_block.dart';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoTextSelectionControls;
import 'package:material_ui/material_ui.dart';

/// The handles of the field of [block] on phones, as the system draws them;
/// null where fields have none.
///
/// While a selection goes over several blocks (FR-3.34) they are not seen: the
/// editor draws its own. They stay there, since the finger that made the
/// selection may still be on one: a handle taken away under it leaves the field
/// waiting for the end of the gesture.
TextSelectionControls? fieldHandlesOf(
  EditorBlock block,
  BuildContext context,
) => switch (Theme.of(context).platform) {
  TargetPlatform.iOS => block.iosHandles ??= _IosHandles(block),
  TargetPlatform.android ||
  TargetPlatform.fuchsia => block.androidHandles ??= _AndroidHandles(block),
  _ => null,
};

Widget _unlessInRange(EditorBlock block, Widget handle) =>
    ValueListenableBuilder(
      valueListenable: block.rangePart,
      child: handle,
      builder:
          (context, part, handle) =>
              Opacity(opacity: part == null ? 1 : 0, child: handle),
    );

class _AndroidHandles extends MaterialTextSelectionControls
    with TextSelectionHandleControls {
  _AndroidHandles(this.block);

  final EditorBlock block;

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textHeight, [
    VoidCallback? onTap,
  ]) => _unlessInRange(
    block,
    super.buildHandle(context, type, textHeight, onTap),
  );
}

class _IosHandles extends CupertinoTextSelectionControls
    with TextSelectionHandleControls {
  _IosHandles(this.block);

  final EditorBlock block;

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) => _unlessInRange(
    block,
    super.buildHandle(context, type, textLineHeight, onTap),
  );
}
