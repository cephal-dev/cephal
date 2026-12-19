import 'package:material_ui/material_ui.dart';

/// The level of the voice in the last seconds while recording, newest at the
/// right (FR-9.7): the voice note sheet and the recorder panel of the tray.
class LiveWave extends StatelessWidget {
  const LiveWave({
    super.key,
    required this.levels,
    this.height = 48,
    this.color,
  });

  /// From 0 to 1, oldest first; only the last [LivePainter.bars] are drawn.
  final List<double> levels;
  final double height;

  /// The primary color of the theme when null.
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: CustomPaint(
      size: Size(double.infinity, height),
      painter: LivePainter(
        List.of(levels),
        color ?? Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// Draws [levels] as bars, newest at the right.
class LivePainter extends CustomPainter {
  LivePainter(this.levels, this.color);

  static const bars = 60;

  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / bars;
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = (step * 0.6).clamp(1.5, 4.0)
          ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars; i++) {
      final at = levels.length - bars + i;
      final level = at < 0 ? 0.0 : levels[at];
      final h = (level * size.height).clamp(paint.strokeWidth, size.height);
      final x = step * (i + 0.5);
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(LivePainter old) => true;
}
