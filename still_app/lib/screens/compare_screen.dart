import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';
import '../widgets/comfort_quadrant_painter.dart';
import '../widgets/editorial_widgets.dart';
import '../widgets/slope_curve_painter.dart';
import 'garage_screen.dart';

enum _CompareTab { loudness, map, psycho, breakdown }

class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required this.store,
  });

  final StillStore store;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  _CompareTab _activeTab = _CompareTab.loudness;
  bool _useSones = true;
  RoadType? _selectedRoad; // null = All Roads
  AccelState _curveAccel = AccelState.cruise;
  double _inspectSpeedMph = 70.0;
  final Set<String> _expandedCarIds = {};

  void _onScrub(double localX, double width) {
    setState(() {
      _inspectSpeedMph = SlopeCurvePainter.speedFromLocalX(localX, width);
    });
  }

  Widget _buildSpeedPresets(SpeedUnit unit) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [0.0, 30.0, 50.0, 70.0, 85.0].map((spd) {
        final active = (_inspectSpeedMph - spd).abs() < 4;
        return GestureDetector(
          onTap: () => setState(() => _inspectSpeedMph = spd),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: active ? StillColors.ink : StillColors.well,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${unit.convertFromMph(spd).round()} ${unit.label}',
              style: StillTheme.monoStyle.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: active ? StillColors.surface : StillColors.inkSecondary,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cars = widget.store.compareCars;
    final allCars = widget.store.cars;
    final unit = widget.store.speedUnit;

    if (allCars.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EditorialCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.show_chart_rounded,
                  size: 38,
                  color: StillColors.inkMuted,
                ),
                const SizedBox(height: 12),
                const Text(
                  'No vehicles to compare yet',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Add vehicles to your garage and log drives to compare cabin noise side by side.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: StillColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () =>
                      showAddCarDialog(context, widget.store, isFirstCar: true),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Car'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StillColors.ink,
                    foregroundColor: StillColors.surface,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Sort selected cars by quietest at the currently inspected speed & accel
    // (cars without real recorded data at this point appear at the bottom)
    final ranked = List<CarProfile>.from(cars)
      ..sort((a, b) {
        final da = a.dbAt(
          road: _selectedRoad,
          speedMph: _inspectSpeedMph,
          accel: _curveAccel,
        );
        final db = b.dbAt(
          road: _selectedRoad,
          speedMph: _inspectSpeedMph,
          accel: _curveAccel,
        );
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });

    final quietestDb = ranked.isNotEmpty
        ? ranked.first.dbAt(
            road: _selectedRoad,
            speedMph: _inspectSpeedMph,
            accel: _curveAccel,
          )
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        // Header + Unit Switch
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('COMPARE CABINS', style: StillTheme.sectionTitle()),
                  const SizedBox(height: 2),
                  const Text(
                    'Select 2–4 vehicles · apples-to-apples by road',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: StillColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TactileSegmented<SpeedUnit>(
              value: unit,
              compact: true,
              options: const [(SpeedUnit.mph, 'mph'), (SpeedUnit.kmh, 'km/h')],
              onChanged: widget.store.setSpeedUnit,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 2-4 Car Toggle Chips
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: allCars.map((car) {
            final active = widget.store.compareCarIds.contains(car.id);
            return GestureDetector(
              onTap: () {
                final msg = widget.store.toggleCompareCar(car.id);
                if (msg != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
                decoration: BoxDecoration(
                  color: active
                      ? StillColors.softFor(car.accentColor)
                      : StillColors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? car.accentColor : StillColors.hairline,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: active ? car.accentColor : StillColors.hairlineStrong,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      car.shortName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? StillColors.ink : StillColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        // Road Type Filter Strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _RoadFilterPill(
                label: 'All Roads',
                active: _selectedRoad == null,
                onTap: () => setState(() => _selectedRoad = null),
              ),
              ...RoadType.values.map(
                (r) => _RoadFilterPill(
                  label: r.label,
                  active: _selectedRoad == r,
                  onTap: () => setState(() => _selectedRoad = r),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Sub-Tab Switcher: Loudness | Comfort Map | Psycho | Mix
        TactileSegmented<_CompareTab>(
          value: _activeTab,
          compact: true,
          options: const [
            (_CompareTab.loudness, 'Loudness'),
            (_CompareTab.map, 'Comfort Map'),
            (_CompareTab.psycho, 'Psycho'),
            (_CompareTab.breakdown, 'Mix'),
          ],
          onChanged: (tab) => setState(() => _activeTab = tab),
        ),
        const SizedBox(height: 12),

        if (_activeTab == _CompareTab.loudness) ...[
          // 1. Perceived Loudness Leaderboard (Human Delta + Linear Sone Bars)
          EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'PERCEIVED LOUDNESS RANKING',
                        overflow: TextOverflow.ellipsis,
                        style: StillTheme.eyebrow(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${unit.convertFromMph(_inspectSpeedMph).round()} ${unit.label} · ${_curveAccel.label}',
                      style: StillTheme.monoStyle.copyWith(
                        fontSize: 10.5,
                        color: StillColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...() {
                  // Max Sones across compared cars for proportional linear bar scaling
                  double maxSones = 8.0;
                  for (final c in ranked) {
                    final d = c.dbAt(
                      road: _selectedRoad,
                      speedMph: _inspectSpeedMph,
                      accel: _curveAccel,
                    );
                    if (d != null) {
                      final s = SoundAnchor.dbToSones(d);
                      if (s > maxSones) maxSones = s;
                    }
                  }
                  return ranked.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final car = entry.value;
                    final db = car.dbAt(
                      road: _selectedRoad,
                      speedMph: _inspectSpeedMph,
                      accel: _curveAccel,
                    );
                    final sones = db != null ? SoundAnchor.dbToSones(db) : null;
                    final delta = (db != null && quietestDb != null)
                        ? db - quietestDb
                        : null;
                    final loudMult = delta != null
                        ? SoundAnchor.loudnessRatio(delta)
                        : null;
                    final energyMult = delta != null
                        ? SoundAnchor.energyRatio(delta)
                        : null;

                    return Padding(
                      padding: EdgeInsets.only(
                          bottom: idx == ranked.length - 1 ? 0 : 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 18,
                                child: Text(
                                  '${idx + 1}',
                                  style: StillTheme.monoStyle.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: StillColors.inkMuted,
                                  ),
                                ),
                              ),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: car.accentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  car.shortName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                db != null
                                    ? '${db.toStringAsFixed(1)} dB'
                                    : '--.- dB',
                                style: StillTheme.monoStyle.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: db != null
                                      ? StillColors.ink
                                      : StillColors.inkMuted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                sones != null
                                    ? '${sones.toStringAsFixed(1)} sones'
                                    : '-- sones',
                                style: StillTheme.monoStyle.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: StillColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          // Linear Sone bar: 2x bar length = 2x perceived loudness!
                          Row(
                            children: [
                              const SizedBox(width: 18),
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: sones != null
                                        ? (sones / maxSones).clamp(0.0, 1.0)
                                        : 0.0,
                                    minHeight: 6,
                                    backgroundColor: StillColors.well,
                                    valueColor: AlwaysStoppedAnimation(
                                      car.accentColor,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(left: 18),
                            child: Text(
                              db == null
                                  ? 'No recorded data at this speed'
                                  : (idx == 0 || (delta != null && delta < 0.15)
                                      ? 'Quietest baseline · linear loudness bar'
                                      : '+${delta!.toStringAsFixed(1)} dB · ${loudMult!.toStringAsFixed(2)}× louder (${energyMult!.toStringAsFixed(1)}× sound energy)'),
                              style: StillTheme.monoStyle.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: db == null
                                    ? StillColors.inkMuted
                                    : (idx == 0
                                        ? StillColors.sage
                                        : StillColors.terracotta),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  });
                }(),
                if (quietestDb != null) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: StillColors.hairline),
                  const SizedBox(height: 10),
                  PerceptualAnchorRuler(
                    currentDb: quietestDb,
                    accentColor: ranked.first.accentColor,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Interactive Multi-Car Speed Slope Curves (dB(A) <-> Sones Toggle)
          EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _useSones
                                ? 'PERCEIVED LOUDNESS CURVES'
                                : 'DECIBEL SLOPE CURVES',
                            style: StillTheme.eyebrow(),
                          ),
                          Text(
                            _useSones
                                ? 'Linear Sones · 2× height = 2× louder'
                                : 'Logarithmic dB(A) · drag to inspect',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: StillColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TactileSegmented<bool>(
                      value: _useSones,
                      compact: true,
                      options: const [
                        (true, 'Sones'),
                        (false, 'dB(A)'),
                      ],
                      onChanged: (v) => setState(() => _useSones = v),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TactileSegmented<AccelState>(
                    value: _curveAccel,
                    compact: true,
                    options: const [
                      (AccelState.cruise, 'Cruise'),
                      (AccelState.hardAccel, 'Hard Accel'),
                    ],
                    onChanged: (v) => setState(() => _curveAccel = v),
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) =>
                          _onScrub(d.localPosition.dx, constraints.maxWidth),
                      onHorizontalDragUpdate: (d) =>
                          _onScrub(d.localPosition.dx, constraints.maxWidth),
                      child: SizedBox(
                        height: 185,
                        width: constraints.maxWidth,
                        child: CustomPaint(
                          painter: SlopeCurvePainter(
                            cars: cars,
                            road: _selectedRoad,
                            accelState: _curveAccel,
                            inspectSpeedMph: _inspectSpeedMph,
                            unit: unit,
                            useSones: _useSones,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                _buildSpeedPresets(unit),
              ],
            ),
          ),
        ] else if (_activeTab == _CompareTab.map) ...[
          // 2D Loudness vs. Harshness Comfort Quadrant
          EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('LOUDNESS VS. HARSHNESS MAP',
                              style: StillTheme.eyebrow()),
                          const Text(
                            'Bottom-left is quiet & smooth · top-right is fatiguing',
                            style: TextStyle(
                              fontSize: 11,
                              color: StillColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TactileSegmented<AccelState>(
                      value: _curveAccel,
                      compact: true,
                      options: const [
                        (AccelState.cruise, 'Cruise'),
                        (AccelState.hardAccel, 'Hard'),
                      ],
                      onChanged: (v) => setState(() => _curveAccel = v),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...() {
                  final plotPoints = <ComfortPlotPoint>[];
                  for (final car in ranked) {
                    final db = car.dbAt(
                      road: _selectedRoad,
                      speedMph: _inspectSpeedMph,
                      accel: _curveAccel,
                    );
                    if (db == null) continue;
                    final psycho = car.psychoAt(
                          road: _selectedRoad,
                          speedMph: _inspectSpeedMph,
                          accel: _curveAccel,
                        ) ??
                        PsychoacousticMetrics.zero;
                    plotPoints.add(
                      ComfortPlotPoint(
                        car: car,
                        sones: SoundAnchor.dbToSones(db),
                        harshness: SoundAnchor.harshnessScore(psycho),
                        dbA: db,
                      ),
                    );
                  }
                  return [
                    SizedBox(
                      height: 220,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: ComfortQuadrantPainter(points: plotPoints),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildSpeedPresets(unit),
                    if (plotPoints.isEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Record drives at this speed to plot vehicles on the Comfort Map.',
                        style: TextStyle(
                          fontSize: 12,
                          color: StillColors.inkMuted,
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: StillColors.hairline),
                      const SizedBox(height: 8),
                      ...plotPoints.map((pt) {
                        final quad = SoundAnchor.comfortQuadrantLabel(
                          pt.sones,
                          pt.harshness,
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: pt.car.accentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  pt.car.shortName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${pt.sones.toStringAsFixed(1)}s · H ${pt.harshness.round()}',
                                style: StillTheme.monoStyle.copyWith(
                                  fontSize: 11,
                                  color: StillColors.inkSecondary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: quad == 'Library-Calm'
                                      ? StillColors.sage.withValues(alpha: 0.14)
                                      : (quad == 'Fatiguing'
                                          ? StillColors.terracottaSoft
                                          : StillColors.well),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  quad,
                                  style: StillTheme.monoStyle.copyWith(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: quad == 'Library-Calm'
                                        ? StillColors.sage
                                        : (quad == 'Fatiguing'
                                            ? StillColors.terracotta
                                            : StillColors.inkSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ];
                }(),
              ],
            ),
          ),
        ] else if (_activeTab == _CompareTab.psycho) ...[
          // Zwicker-Inspired Cabin Comfort Score + 4-Axis Character Strip
          EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PSYCHOACOUSTIC COMFORT SCORE',
                              style: StillTheme.eyebrow()),
                          const Text(
                            'Weights Loudness (65%), Warmth (15%), Calmness (10%), Smoothness (10%)',
                            style: TextStyle(
                              fontSize: 11,
                              color: StillColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _buildSpeedPresets(unit),
              ],
            ),
          ),
          const SizedBox(height: 10),
          ...ranked.map((car) {
            final db = car.dbAt(
              road: _selectedRoad,
              speedMph: _inspectSpeedMph,
              accel: _curveAccel,
            );
            final psycho = car.psychoAt(
              road: _selectedRoad,
              speedMph: _inspectSpeedMph,
              accel: _curveAccel,
            );
            final comfort = db != null
                ? SoundAnchor.comfortScore(dbA: db, psycho: psycho)
                : null;
            final sones = db != null ? SoundAnchor.dbToSones(db) : null;
            final quietPct = sones != null
                ? (100.0 - ((sones - 1.5) / 12.5) * 90.0).clamp(10.0, 100.0)
                : 0.0;
            final warmthPct = psycho != null
                ? (100.0 -
                    ((psycho.sharpness - 0.5) / 1.7).clamp(0.0, 1.0) * 100.0)
                : 0.0;
            final calmPct = psycho != null
                ? (100.0 - (psycho.tonality / 0.55).clamp(0.0, 1.0) * 100.0)
                : 0.0;
            final smoothPct = psycho != null
                ? (100.0 -
                    (psycho.impulsiveness / 8.0).clamp(0.0, 1.0) * 100.0)
                : 0.0;

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: EditorialCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: car.accentColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                car.fullName,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                psycho != null
                                    ? '${psycho.characterLabel} · ${db!.toStringAsFixed(1)} dB (${sones!.toStringAsFixed(1)} sones)'
                                    : 'No psychoacoustic data at this speed',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: StillColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: StillColors.softFor(car.accentColor),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            comfort != null ? 'COMFORT $comfort' : '--',
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: car.accentColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (db != null && psycho != null) ...[
                      const SizedBox(height: 12),
                      _FrequencyBarRow(
                        label: 'Quietness (Sones)',
                        pct: quietPct,
                        color: car.accentColor,
                      ),
                      const SizedBox(height: 6),
                      _FrequencyBarRow(
                        label: 'Warmth (Low Hiss)',
                        pct: warmthPct,
                        color: StillColors.sage,
                      ),
                      const SizedBox(height: 6),
                      _FrequencyBarRow(
                        label: 'Calm (No Whine)',
                        pct: calmPct,
                        color: StillColors.cobalt,
                      ),
                      const SizedBox(height: 6),
                      _FrequencyBarRow(
                        label: 'Smooth (No Bumps)',
                        pct: smoothPct,
                        color: StillColors.terracotta,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Tonality ${(psycho.tonality * 100).round()}% · Sharpness ${psycho.sharpness.toStringAsFixed(2)} · Harshness ${psycho.impulsiveness.toStringAsFixed(1)} dB',
                        style: StillTheme.monoStyle.copyWith(
                          fontSize: 10,
                          color: StillColors.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ] else ...[
          // Tab 4: Acceleration Delta Matrix + Expandable Sound Profile Breakdown
          EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'ACCELERATION DELTA MATRIX',
                        overflow: TextOverflow.ellipsis,
                        style: StillTheme.eyebrow(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'AT ${unit.convertFromMph(_inspectSpeedMph).round()} ${unit.label.toUpperCase()}',
                      style: StillTheme.eyebrow(color: StillColors.inkSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text('VEHICLE', style: StillTheme.eyebrow()),
                    ),
                    _MatrixHeader('CRUISE'),
                    _MatrixHeader('LIGHT'),
                    _MatrixHeader('HARD'),
                    _MatrixHeader('+ΔdB'),
                  ],
                ),
                const Divider(height: 14, color: StillColors.hairline),
                ...ranked.map((car) {
                  final cruise = car.dbAt(
                    road: _selectedRoad,
                    speedMph: _inspectSpeedMph,
                    accel: AccelState.cruise,
                  );
                  final light = car.dbAt(
                    road: _selectedRoad,
                    speedMph: _inspectSpeedMph,
                    accel: AccelState.lightAccel,
                  );
                  final hard = car.dbAt(
                    road: _selectedRoad,
                    speedMph: _inspectSpeedMph,
                    accel: AccelState.hardAccel,
                  );
                  final penalty =
                      (hard != null && cruise != null) ? hard - cruise : null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: car.accentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  car.shortName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _MatrixCell(cruise?.toStringAsFixed(1) ?? '--'),
                        _MatrixCell(light?.toStringAsFixed(1) ?? '--'),
                        _MatrixCell(hard?.toStringAsFixed(1) ?? '--'),
                        Expanded(
                          child: Text(
                            penalty != null
                                ? '+${penalty.toStringAsFixed(1)}'
                                : '--',
                            textAlign: TextAlign.right,
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: penalty == null
                                  ? StillColors.inkMuted
                                  : (penalty <= 1.5
                                      ? StillColors.sage
                                      : (penalty >= 5.0
                                          ? StillColors.terracotta
                                          : StillColors.ink)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 10),
                _buildSpeedPresets(unit),
              ],
            ),
          ),
          const SizedBox(height: 14),

          Text('SOUND PROFILE BREAKDOWN (TAP TO EXPAND)',
              style: StillTheme.sectionTitle()),
          const SizedBox(height: 8),
          ...ranked.map((car) {
            final expanded = _expandedCarIds.contains(car.id);
            final b = car.breakdownAt(
              road: _selectedRoad,
              speedMph: _inspectSpeedMph,
              accel: _curveAccel,
            );
            final psycho = car.psychoAt(
              road: _selectedRoad,
              speedMph: _inspectSpeedMph,
              accel: _curveAccel,
            );
            final db = car.dbAt(
              road: _selectedRoad,
              speedMph: _inspectSpeedMph,
              accel: _curveAccel,
            );

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: EditorialCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() {
                          if (expanded) {
                            _expandedCarIds.remove(car.id);
                          } else {
                            _expandedCarIds.add(car.id);
                          }
                        });
                      },
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: car.accentColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  car.fullName,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  b != null
                                      ? 'Dominant: ${b.dominantSource}'
                                      : 'No recorded data at this speed',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: StillColors.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            db != null ? '${db.toStringAsFixed(1)} dB' : '--.- dB',
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: db != null
                                  ? StillColors.ink
                                  : StillColors.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            expanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: StillColors.inkMuted,
                          ),
                        ],
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: StillColors.hairline),
                      const SizedBox(height: 10),
                      if (b != null) ...[
                        _FrequencyBarRow(
                          label: 'Tire / Road Rumble',
                          pct: b.tireRoadPct,
                          color: StillColors.cobalt,
                        ),
                        const SizedBox(height: 6),
                        _FrequencyBarRow(
                          label: car.isEv
                              ? 'EV Motor / Whine'
                              : 'Engine / Drivetrain',
                          pct: b.enginePct,
                          color: StillColors.terracotta,
                        ),
                        const SizedBox(height: 6),
                        _FrequencyBarRow(
                          label: 'Wind / Aero',
                          pct: b.windPct,
                          color: StillColors.sage,
                        ),
                        if (psycho != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: StillColors.well,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Tonality ${(psycho.tonality * 100).round()}%',
                                  style: StillTheme.monoStyle.copyWith(
                                    fontSize: 10.5,
                                    color: StillColors.inkSecondary,
                                  ),
                                ),
                                Text(
                                  'Sharp ${psycho.sharpness.toStringAsFixed(2)}',
                                  style: StillTheme.monoStyle.copyWith(
                                    fontSize: 10.5,
                                    color: StillColors.inkSecondary,
                                  ),
                                ),
                                Text(
                                  'Harsh ${psycho.impulsiveness.toStringAsFixed(1)} dB',
                                  style: StillTheme.monoStyle.copyWith(
                                    fontSize: 10.5,
                                    color: StillColors.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ] else
                        const Text(
                          'Record a drive at this speed and road surface to view frequency breakdown.',
                          style: TextStyle(
                            fontSize: 12,
                            color: StillColors.inkMuted,
                          ),
                        ),
                      if (car.editorialNote.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          car.editorialNote,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: StillColors.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _RoadFilterPill extends StatelessWidget {
  const _RoadFilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active ? StillColors.ink : StillColors.well,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: active ? StillColors.surface : StillColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MatrixHeader extends StatelessWidget {
  const _MatrixHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: StillTheme.eyebrow().copyWith(fontSize: 9.5),
      ),
    );
  }
}

class _MatrixCell extends StatelessWidget {
  const _MatrixCell(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: StillTheme.monoStyle.copyWith(
          fontSize: 12,
          color: StillColors.inkSecondary,
        ),
      ),
    );
  }
}

class _FrequencyBarRow extends StatelessWidget {
  const _FrequencyBarRow({
    required this.label,
    required this.pct,
    required this.color,
  });

  final String label;
  final double pct;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 122,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: StillColors.inkSecondary,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (pct / 100.0).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: StillColors.well,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 32,
          child: Text(
            '${pct.round()}%',
            textAlign: TextAlign.right,
            style: StillTheme.monoStyle.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
