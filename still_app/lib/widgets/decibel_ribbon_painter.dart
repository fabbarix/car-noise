import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../theme/still_theme.dart';

/// Live Passenger Mode Decibel Ribbon:
/// Draws a clean cabin acoustic trace plus dashed violet spikes whenever
/// spoken voices were detected and excluded from the measurement.
class DecibelRibbonPainter extends CustomPainter {
  DecibelRibbonPainter({
    required this.samples,
    required this.accentColor,
  });

  final List<AcousticSample> samples;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    const double minDb = 42.0;
    const double maxDb = 86.0;

    final gridPaint = Paint()
      ..color = StillColors.hairline
      ..strokeWidth = 1;

    // Horizontal reference lines at 55, 65, 75 dB
    for (final refDb in [55.0, 65.0, 75.0]) {
      final y = _yForDb(refDb, minDb, maxDb, size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (samples.length < 2) {
      final baseY = _yForDb(60.0, minDb, maxDb, size.height);
      final idlePaint = Paint()
        ..color = StillColors.hairlineStrong
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), idlePaint);
      return;
    }

    final stepX = size.width / (samples.length - 1).clamp(1, 100);

    // Subtle fill beneath clean cabin trace
    final fillPath = Path();
    final cleanPaint = Paint()
      ..color = accentColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final voicePaint = Paint()
      ..color = StillColors.voiceAccent
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;

    final voiceBgPaint = Paint()
      ..color = StillColors.voiceSoft.withValues(alpha: 0.75)
      ..style = PaintingStyle.fill;

    // Draw voice-excluded vertical bands first
    for (int i = 0; i < samples.length; i++) {
      if (samples[i].voiceExcluded) {
        final x = i * stepX;
        canvas.drawRect(
          Rect.fromLTWH(x - stepX * 0.5, 0, stepX, size.height),
          voiceBgPaint,
        );
      }
    }

    // Build line segments: solid for clean cabin, dashed/violet for voice-muted
    double lastCleanY = _yForDb(samples.first.dbA, minDb, maxDb, size.height);
    fillPath.moveTo(0, size.height);
    fillPath.lineTo(0, lastCleanY);

    for (int i = 1; i < samples.length; i++) {
      final prev = samples[i - 1];
      final curr = samples[i];
      final x0 = (i - 1) * stepX;
      final x1 = i * stepX;
      final y0 = _yForDb(prev.dbA, minDb, maxDb, size.height);
      final y1 = _yForDb(curr.dbA, minDb, maxDb, size.height);

      if (curr.voiceExcluded || prev.voiceExcluded) {
        // Dashed violet spike representing ignored speech
        _drawDashedSegment(canvas, Offset(x0, y0), Offset(x1, y1), voicePaint);
        fillPath.lineTo(x1, lastCleanY);
      } else {
        canvas.drawLine(Offset(x0, y0), Offset(x1, y1), cleanPaint);
        lastCleanY = y1;
        fillPath.lineTo(x1, y1);
      }
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accentColor.withValues(alpha: 0.16),
          accentColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    // Live dot at latest sample
    final last = samples.last;
    final lastY = _yForDb(last.dbA, minDb, maxDb, size.height);
    canvas.drawCircle(
      Offset(size.width - 2, lastY),
      3.5,
      Paint()
        ..color = last.voiceExcluded ? StillColors.voiceAccent : accentColor,
    );
  }

  double _yForDb(double db, double minDb, double maxDb, double height) {
    final t = ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
    return height - (t * (height - 14)) - 7;
  }

  void _drawDashedSegment(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const dashLen = 3.0;
    const gapLen = 2.5;
    final diff = p2 - p1;
    final dist = diff.distance;
    if (dist == 0) return;
    final dir = diff / dist;
    double d = 0;
    while (d < dist) {
      final end = (d + dashLen).clamp(0.0, dist);
      canvas.drawLine(p1 + dir * d, p1 + dir * end, paint);
      d += dashLen + gapLen;
    }
  }

  @override
  bool shouldRepaint(covariant DecibelRibbonPainter oldDelegate) => true;
}
