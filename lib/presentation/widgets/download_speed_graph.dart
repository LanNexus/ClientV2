import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

/// Displays a rolling download-speed area graph similar to Steam's download view.
///
/// [samples] is a list of MB/s values, oldest first, newest last.
/// The graph auto-scales vertically to the highest sample in the window.
class DownloadSpeedGraph extends StatelessWidget {
  final List<double> samples;
  final Color? color;

  const DownloadSpeedGraph({super.key, required this.samples, this.color});

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? Theme.of(context).colorScheme.primary;
    return CustomPaint(
      painter: _SpeedGraphPainter(
        samples: samples,
        lineColor: effectiveColor,
        fillColor: effectiveColor.withValues(alpha: 0.25),
        gridColor: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4),
      ),
    );
  }
}

class _SpeedGraphPainter extends CustomPainter {
  final List<double> samples;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;

  const _SpeedGraphPainter({
    required this.samples,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty || size.width == 0 || size.height == 0) return;

    final maxVal = samples.reduce(math.max);
    // Keep a sensible minimum axis max so the graph doesn't look crazy at low speeds
    final axisMax = math.max(maxVal * 1.15, 0.5); // at least 0.5 MB/s ceiling

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.5;

    // Draw horizontal grid lines at 25 %, 50 %, 75 % of axis max.
    for (final frac in [0.25, 0.50, 0.75]) {
      final y = size.height - (frac * size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Build the path.
    final path = Path();
    final fillPath = Path();

    final stepX = size.width / (samples.length - 1).clamp(1, double.infinity);

    for (int i = 0; i < samples.length; i++) {
      final x = i * stepX;
      final y = size.height - (samples[i] / axisMax * size.height);

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        // Smooth the path with cubic bezier segments.
        final prevX = (i - 1) * stepX;
        final prevY = size.height - (samples[i - 1] / axisMax * size.height);
        final cpX = (prevX + x) / 2;
        path.cubicTo(cpX, prevY, cpX, y, x, y);
        fillPath.cubicTo(cpX, prevY, cpX, y, x, y);
      }
    }

    // Close the fill path back to the bottom.
    fillPath.lineTo((samples.length - 1) * stepX, size.height);
    fillPath.close();

    // Clip so nothing draws outside the widget bounds.
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, linePaint);

    // Draw a small circle at the most recent data point.
    if (samples.isNotEmpty) {
      final lastX = (samples.length - 1) * stepX;
      final lastY = size.height - (samples.last / axisMax * size.height);
      canvas.drawCircle(
        Offset(lastX, lastY),
        3,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(_SpeedGraphPainter oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.lineColor != lineColor;
}

/// Compact speed label used alongside the graph, e.g. "12.3 MB/s"
class SpeedLabel extends StatelessWidget {
  final double speedBps;
  final Color? color;
  const SpeedLabel({super.key, required this.speedBps, this.color});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    String label;
    if (speedBps <= 0) {
      label = '— MB/s';
    } else if (speedBps < 1024 * 1024) {
      label = '${(speedBps / 1024).toStringAsFixed(0)} KB/s';
    } else {
      label = '${(speedBps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }

    return Text(
      label,
      style: tt.labelMedium?.copyWith(
        color: color ?? cs.primary,
        fontWeight: FontWeight.w600,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      ),
    );
  }
}
