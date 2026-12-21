import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// An image file decoded about as large as it is drawn, not as large as it
/// was taken: a 12-megapixel photo takes 49 MB of memory whole, and two of
/// them fill Flutter's image cache.
class ScaledFileImage extends StatelessWidget {
  const ScaledFileImage(
    this.file, {
    super.key,
    this.cropped = false,
    required this.errorBuilder,
  });

  final File file;

  /// Whether the image fills a box and is cut at its edges (a tile): a wide
  /// one is then drawn wider than the box.
  final bool cropped;

  final ImageErrorWidgetBuilder errorBuilder;

  /// Decoded widths go by steps, so that resizing the window does not decode
  /// the image again at each pixel.
  static const _step = 256;

  /// The width to decode for a box of [size], in pixels of the screen.
  @visibleForTesting
  static int decodeWidth(Size size, double pixelRatio, {bool cropped = false}) {
    // Up to twice as wide as high, a cropped image stays sharp.
    final width = cropped ? max(size.width, size.height * 2) : size.width;
    return max(1, (width * pixelRatio / _step).ceil()) * _step;
  }

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final known = size.width.isFinite && (!cropped || size.height.isFinite);
        return Image.file(
          file,
          fit: BoxFit.cover,
          // A smaller image is never enlarged.
          cacheWidth:
              known ? decodeWidth(size, pixelRatio, cropped: cropped) : null,
          // The image stays while it is decoded at another size.
          gaplessPlayback: true,
          errorBuilder: errorBuilder,
        );
      },
    );
  }
}
