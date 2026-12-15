import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../theme/still_theme.dart';

/// Scrubbable Multi-Car Speed Slope Curve Painter for Compare Screen.
class SlopeCurvePainter extends CustomPainter {
  SlopeCurvePainter({
    required this.cars,
    required this.road,
    required this.accelState,
    required this.inspectSpeedMph,
    required this.unit,
  });

  final List<CarProfile> cars;
  final RoadType? road;
  final AccelState accelState;
  final double inspectSpeedMph;
  final SpeedUnit unit;

  static const double minSpeed = 0.0;
  static const double maxSpeed = 85.0;
  static const double minDb = 40.0;
  static const double maxDb = 84.0;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 32.0;
    const rightPad = 12.0;
    const topPad = 12.0;
    const bottomPad = 24.0;

    final chartRect = Rect.fromLTWH(
      leftPad,
      topPad,
      size.width - leftPad - rightPad,
      size.height - topPad - bottomPad,
    );

    final gridPaint = Paint()
      ..color = StillColors.hairline
      ..strokeWidth = 1;

    // Horizontal dB gridlines (45, 55, 65, 75)
    for (final db in [45.0, 55.0, 65.0, 75.0]) {
      final y = _yForDb(db, chartRect);
      canvas.drawLine(
        Offset(chartRect.left, y),
        Offset(chartRect.right, y),
        gridPaint,
      );
      _drawLabel(
        canvas,
        db.toStringAsFixed(0),
        Offset(2, y - 6),
        StillColors.inkMuted,
      );
    }

    // Vertical speed ticks (0, 30, 50, 70, 85 mph)
    for (final spd in [0.0, 30.0, 50.0, 70.0, 85.0]) {
      final x = _xForSpeed(spd, chartRect);
      canvas.drawLine(
        Offset(x, chartRect.top),
        Offset(x, chartRect.bottom),
        gridPaint..color = StillColors.hairline.withValues(alpha: 0.55),
      );
      final disp = unit.convertFromMph(spd).round().toString();
      _drawLabel(
        canvas,
        disp,
        Offset(x - 8, chartRect.bottom + 6),
        StillColors.inkMuted,
      );
    }

    // Draw each selected car's smooth curve
    const steps = 34;
    for (final car in cars) {
      final path = Path();
      for (int i = 0; i <= steps; i++) {
        final spd = minSpeed + (maxSpeed - minSpeed) * (i / steps);
        final db = car.dbAt(road: road, speedMph: spd, accel: accelState);
        final pt = Offset(_xForSpeed(spd, chartRect), _yForDb(db, chartRect));
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = car.accentColor
          ..strokeWidth = 2.3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Vertical inspection scrubber line
    final scrubX = _xForSpeed(inspectSpeedMph, chartRect);
    canvas.drawLine(
      Offset(scrubX, chartRect.top),
      Offset(scrubX, chartRect.bottom),
      Paint()
        ..color = StillColors.ink.withValues(alpha: 0.45)
        ..strokeWidth = 1.2,
    );

    // Intersection dots at inspectSpeedMph
    for (final car in cars) {
      final db = car.dbAt(road: road, speedMph: inspectSpeedMph, accel: accelState);
      final y = _yForDb(db, chartRect);
      canvas.drawCircle(
        Offset(scrubX, y),
        4.8,
        Paint()..color = StillColors.surface,
      );
      canvas.drawCircle(
        Offset(scrubX, y),
        3.4,
        Paint()..color = car.accentColor,
      );
    }
  }

  static double speedFromLocalX(double localX, double totalWidth) {
    const leftPad = 32.0;
    const rightPad = 12.0;
    final chartWidth = (totalWidth - leftPad - rightPad).clamp(1.0, 2000.0);
    final t = ((localX - leftPad) / chartWidth).clamp(0.0, 1.0);
    return minSpeed + (maxSpeed - minSpeed) * t;
  }

  double _xForSpeed(double spd, Rect rect) {
    final t = ((spd - minSpeed) / (maxSpeed - minSpeed)).clamp(0.0, 1.0);
    return rect.left + t * rect.width;
  }

  double _yForDb(double db, Rect rect) {
    final t = ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
    return rect.bottom - t * rect.height;
  }

  void _drawLabel(Canvas canvas, String text, Offset pos, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: StillTheme.monoStyle.copyWith(fontSize: 9.5, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant SlopeCurvePainter oldDelegate) => true;
}
