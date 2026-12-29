import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../theme/still_theme.dart';

class ComfortPlotPoint {
  const ComfortPlotPoint({
    required this.car,
    required this.sones,
    required this.harshness,
    required this.dbA,
  });

  final CarProfile car;
  final double sones;
  final double harshness;
  final double dbA;
}

/// 2D Loudness (Sones) vs. Perceived Harshness (0–100) Comfort Quadrant Chart.
/// Bottom-left = Library-Calm (quiet & smooth); Top-right = Fatiguing (loud & harsh).
class ComfortQuadrantPainter extends CustomPainter {
  ComfortQuadrantPainter({required this.points});

  final List<ComfortPlotPoint> points;

  static const double minSones = 1.5;
  static const double maxSones = 14.0;
  static const double midSones = 6.0; // ~66 dB(A)
  static const double minHarsh = 0.0;
  static const double maxHarsh = 100.0;
  static const double midHarsh = 45.0;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 34.0;
    const rightPad = 14.0;
    const topPad = 14.0;
    const bottomPad = 28.0;

    final rect = Rect.fromLTWH(
      leftPad,
      topPad,
      size.width - leftPad - rightPad,
      size.height - topPad - bottomPad,
    );

    final midX = _xForSones(midSones, rect);
    final midY = _yForHarsh(midHarsh, rect);

    // Subtle quadrant tints (bottom-left sage calm, top-right terracotta fatigue)
    canvas.drawRect(
      Rect.fromLTRB(rect.left, midY, midX, rect.bottom),
      Paint()..color = StillColors.sage.withValues(alpha: 0.08),
    );
    canvas.drawRect(
      Rect.fromLTRB(midX, rect.top, rect.right, midY),
      Paint()..color = StillColors.terracotta.withValues(alpha: 0.08),
    );

    // Outer frame & quadrant crosshairs
    final borderPaint = Paint()
      ..color = StillColors.hairlineStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      borderPaint,
    );

    final crossPaint = Paint()
      ..color = StillColors.hairlineStrong.withValues(alpha: 0.8)
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(midX, rect.top), Offset(midX, rect.bottom), crossPaint);
    canvas.drawLine(Offset(rect.left, midY), Offset(rect.right, midY), crossPaint);

    // Quadrant labels
    _drawText(
      canvas,
      'QUIET · SHARP/WHINY',
      Offset(rect.left + 6, rect.top + 5),
      StillColors.inkMuted,
      size: 8.5,
      weight: FontWeight.w700,
    );
    _drawText(
      canvas,
      'FATIGUING',
      Offset(rect.right - 56, rect.top + 5),
      StillColors.terracotta.withValues(alpha: 0.85),
      size: 8.5,
      weight: FontWeight.w700,
    );
    _drawText(
      canvas,
      'LIBRARY-CALM',
      Offset(rect.left + 6, rect.bottom - 14),
      StillColors.sage,
      size: 8.5,
      weight: FontWeight.w700,
    );
    _drawText(
      canvas,
      'LOUD · WARM',
      Offset(rect.right - 66, rect.bottom - 14),
      StillColors.inkMuted,
      size: 8.5,
      weight: FontWeight.w700,
    );

    // Axis ticks
    for (final s in [2.0, 6.0, 10.0, 14.0]) {
      final x = _xForSones(s, rect);
      _drawText(
        canvas,
        '${s.toStringAsFixed(0)}s',
        Offset(x - 7, rect.bottom + 6),
        StillColors.inkMuted,
        size: 9.0,
      );
    }
    _drawText(
      canvas,
      'LOUDNESS (SONES) →',
      Offset(rect.center.dx - 52, rect.bottom + 16),
      StillColors.inkSecondary,
      size: 8.5,
      weight: FontWeight.w600,
    );

    for (final h in [0.0, 50.0, 100.0]) {
      final y = _yForHarsh(h, rect);
      _drawText(
        canvas,
        h.toStringAsFixed(0),
        Offset(4, y - 5),
        StillColors.inkMuted,
        size: 9.0,
      );
    }

    // Plot vehicle dots & labels
    for (final pt in points) {
      final x = _xForSones(pt.sones, rect);
      final y = _yForHarsh(pt.harshness, rect);
      final center = Offset(x, y);

      canvas.drawCircle(
        center,
        9.0,
        Paint()..color = pt.car.accentColor.withValues(alpha: 0.18),
      );
      canvas.drawCircle(center, 6.0, Paint()..color = StillColors.surface);
      canvas.drawCircle(center, 4.4, Paint()..color = pt.car.accentColor);

      // Keep label inside chart bounds
      final label = pt.car.shortName;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: StillTheme.monoStyle.copyWith(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: StillColors.ink,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      double lx = x + 9;
      if (lx + tp.width > rect.right - 4) {
        lx = x - 9 - tp.width;
      }
      double ly = (y - tp.height / 2).clamp(rect.top + 16, rect.bottom - 26);

      // Pill backdrop for legibility
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(lx - 4, ly - 2, tp.width + 8, tp.height + 4),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = StillColors.surface.withValues(alpha: 0.9),
      );
      tp.paint(canvas, Offset(lx, ly));
    }
  }

  double _xForSones(double sones, Rect rect) {
    final t = ((sones - minSones) / (maxSones - minSones)).clamp(0.0, 1.0);
    return rect.left + t * rect.width;
  }

  double _yForHarsh(double harsh, Rect rect) {
    final t = ((harsh - minHarsh) / (maxHarsh - minHarsh)).clamp(0.0, 1.0);
    return rect.bottom - t * rect.height;
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos,
    Color color, {
    double size = 9.0,
    FontWeight weight = FontWeight.w500,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: StillTheme.monoStyle.copyWith(
          fontSize: size,
          fontWeight: weight,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant ComfortQuadrantPainter oldDelegate) => true;
}
