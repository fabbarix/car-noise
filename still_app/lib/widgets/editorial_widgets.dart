import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';

class EditorialCard extends StatelessWidget {
  const EditorialCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 12,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? StillColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? StillColors.hairline, width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F171715),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

class TactileSegmented<T> extends StatelessWidget {
  const TactileSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.compact = false,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: StillColors.well,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: StillColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final selected = opt.$1 == value;
          return GestureDetector(
            onTap: () => onChanged(opt.$1),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 4.5 : 5.5,
              ),
              decoration: BoxDecoration(
                color: selected ? StillColors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                boxShadow: selected
                    ? const [
                        BoxShadow(
                          color: Color(0x14171715),
                          blurRadius: 2,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                opt.$2,
                style: TextStyle(
                  fontSize: compact ? 11 : 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? StillColors.ink : StillColors.inkSecondary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class QuietnessPill extends StatelessWidget {
  const QuietnessPill({
    super.key,
    required this.score,
    this.accent,
  });

  final int score;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = accent ??
        (score >= 70
            ? StillColors.sage
            : score >= 52
                ? StillColors.cobalt
                : score >= 38
                    ? StillColors.ochre
                    : StillColors.terracotta);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: StillColors.softFor(c),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'QUIETNESS ',
            style: StillTheme.eyebrow(color: c).copyWith(fontSize: 9.5),
          ),
          Text(
            '$score',
            style: StillTheme.monoStyle.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

class PerceptualAnchorRuler extends StatelessWidget {
  const PerceptualAnchorRuler({
    super.key,
    required this.currentDb,
    this.accentColor = StillColors.terracotta,
  });

  final double currentDb;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    const minDb = 42.0;
    const maxDb = 84.0;
    final pct = ((currentDb - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return SizedBox(
              height: 22,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 4,
                    width: width,
                    decoration: BoxDecoration(
                      color: StillColors.wellDeep,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  ...SoundAnchor.benchmarks.map((anchor) {
                    final pos = ((anchor.db - minDb) / (maxDb - minDb))
                        .clamp(0.0, 1.0);
                    return Positioned(
                      left: (pos * width) - 0.5,
                      child: Container(
                        width: 1,
                        height: 10,
                        color: StillColors.hairlineStrong,
                      ),
                    );
                  }),
                  Positioned(
                    left: (pct * (width - 12)).clamp(0.0, width - 12),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: StillColors.surface, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x28171715),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: SoundAnchor.benchmarks.map((a) {
            return Column(
              children: [
                Text(
                  a.db.toStringAsFixed(0),
                  style: StillTheme.monoStyle.copyWith(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: StillColors.inkSecondary,
                  ),
                ),
                Text(
                  a.shortLabel,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: StillColors.inkMuted,
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }
}

class ShareSpecModal extends StatefulWidget {
  const ShareSpecModal({
    super.key,
    required this.car,
    required this.store,
  });

  final CarProfile car;
  final StillStore store;

  @override
  State<ShareSpecModal> createState() => _ShareSpecModalState();
}

class _ShareSpecModalState extends State<ShareSpecModal> {
  bool _darkPreview = false;

  Future<void> _copySummary() async {
    final text = widget.store.buildTextSummary(widget.car);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Acoustic spec summary copied to clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _shareCsv() async {
    final csv = widget.store.buildCsvForCar(widget.car);
    final slug = widget.car.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    try {
      final file = XFile.fromData(
        Uint8List.fromList(utf8.encode(csv)),
        mimeType: 'text/csv',
        name: 'still_$slug.csv',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          text: widget.store.buildTextSummary(widget.car),
          subject: 'Car Noise — ${widget.car.fullName}',
        ),
      );
    } catch (_) {
      await Clipboard.setData(
        ClipboardData(text: '${widget.store.buildTextSummary(widget.car)}\n\n$csv'),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('CSV & summary copied to clipboard.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final car = widget.car;
    final bg = _darkPreview ? const Color(0xFF1A1A18) : StillColors.canvas;
    final fg = _darkPreview ? const Color(0xFFF6F4EF) : StillColors.ink;
    final muted = _darkPreview ? const Color(0xFFA7A39A) : StillColors.inkSecondary;
    final border = _darkPreview ? const Color(0xFF33322E) : StillColors.hairlineStrong;

    final city = car.dbAt(road: RoadType.city, speedMph: 30);
    final hwy = car.dbAt(road: RoadType.highway, speedMph: 70);
    final dirt = car.dbAt(road: RoadType.dirt, speedMph: 30);
    final avg = car.overallAvgDb();
    final qScore = car.quietnessScore();
    final b = car.breakdownAt(road: RoadType.highway, speedMph: 70);

    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        14,
        18,
        18 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: const BoxDecoration(
        color: StillColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('SHARE ACOUSTIC SPEC', style: StillTheme.sectionTitle()),
                TactileSegmented<bool>(
                  value: _darkPreview,
                  compact: true,
                  options: const [(false, 'Light'), (true, 'Dark')],
                  onChanged: (v) => setState(() => _darkPreview = v),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'CAR NOISE · CABIN ACOUSTICS',
                        style: StillTheme.eyebrow(color: muted),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: car.accentColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          qScore != null ? 'INDEX $qScore' : 'NO DATA',
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: car.accentColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    car.fullName,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: fg,
                    ),
                  ),
                  Text(
                    '${car.powertrain} · ${car.recordedRoads.length}/5 road surfaces · ${car.sessionCount} drives',
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: border),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _SpecMetric(
                        label: 'OVERALL',
                        value: avg != null ? '${avg.toStringAsFixed(1)} dB' : '--.- dB',
                        fg: fg,
                        muted: muted,
                      ),
                      _SpecMetric(
                        label: 'CITY 30',
                        value: city != null ? '${city.toStringAsFixed(1)} dB' : '--.- dB',
                        fg: fg,
                        muted: muted,
                      ),
                      _SpecMetric(
                        label: 'HWY 70',
                        value: hwy != null ? '${hwy.toStringAsFixed(1)} dB' : '--.- dB',
                        fg: fg,
                        muted: muted,
                      ),
                      _SpecMetric(
                        label: 'DIRT 30',
                        value: dirt != null ? '${dirt.toStringAsFixed(1)} dB' : '--.- dB',
                        fg: fg,
                        muted: muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    b != null
                        ? '70 MPH MIX: Tire ${b.tireRoadPct.round()}% · Engine ${b.enginePct.round()}% · Wind ${b.windPct.round()}%'
                        : '70 MPH MIX: No highway data recorded yet',
                    style: StillTheme.monoStyle.copyWith(
                      fontSize: 10.5,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copySummary,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Summary'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: StillColors.ink,
                      side: const BorderSide(color: StillColors.hairlineStrong),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _shareCsv,
                    icon: const Icon(Icons.ios_share_rounded, size: 16),
                    label: const Text('Share CSV & Card'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StillColors.ink,
                      foregroundColor: StillColors.surface,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SpecMetric extends StatelessWidget {
  const _SpecMetric({
    required this.label,
    required this.value,
    required this.fg,
    required this.muted,
  });

  final String label;
  final String value;
  final Color fg;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: StillTheme.eyebrow(color: muted).copyWith(fontSize: 9)),
          const SizedBox(height: 2),
          Text(
            value,
            style: StillTheme.monoStyle.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
