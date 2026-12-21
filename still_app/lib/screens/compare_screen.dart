import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';
import '../widgets/editorial_widgets.dart';
import '../widgets/slope_curve_painter.dart';
import 'garage_screen.dart';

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
  RoadType? _selectedRoad; // null = All Roads
  AccelState _curveAccel = AccelState.cruise;
  double _inspectSpeedMph = 70.0;
  final Set<String> _expandedCarIds = {};

  void _onScrub(double localX, double width) {
    setState(() {
      _inspectSpeedMph = SlopeCurvePainter.speedFromLocalX(localX, width);
    });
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
        const SizedBox(height: 14),

        // 1. Quietness Index Leaderboard + Perceptual Anchors
        EditorialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'QUIETNESS INDEX LEADERBOARD',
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
              ...ranked.asMap().entries.map((entry) {
                final idx = entry.key;
                final car = entry.value;
                final db = car.dbAt(
                  road: _selectedRoad,
                  speedMph: _inspectSpeedMph,
                  accel: _curveAccel,
                );
                final delta = (db != null && quietestDb != null)
                    ? db - quietestDb
                    : null;
                final qScore =
                    db != null ? SoundAnchor.quietnessIndex(db) : null;
                return Padding(
                  padding: EdgeInsets.only(bottom: idx == ranked.length - 1 ? 0 : 10),
                  child: Column(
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
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            db != null ? '${db.toStringAsFixed(1)} dB' : '--.- dB',
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: db != null ? StillColors.ink : StillColors.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 58,
                            child: Text(
                              db == null
                                  ? 'NO DATA'
                                  : (idx == 0
                                      ? 'QUIETEST'
                                      : '+${delta!.toStringAsFixed(1)} dB'),
                              textAlign: TextAlign.right,
                              style: StillTheme.monoStyle.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: db == null
                                    ? StillColors.inkMuted
                                    : (idx == 0
                                        ? StillColors.sage
                                        : StillColors.inkSecondary),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const SizedBox(width: 18),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: qScore != null
                                    ? (qScore / 100.0).clamp(0.0, 1.0)
                                    : 0.0,
                                minHeight: 5,
                                backgroundColor: StillColors.well,
                                valueColor: AlwaysStoppedAnimation(car.accentColor),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            qScore != null ? 'IDX $qScore' : 'IDX --',
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 10,
                              color: StillColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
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

        // 2. Interactive Multi-Car Speed Slope Curves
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
                        Text('SPEED SLOPE CURVES', style: StillTheme.eyebrow()),
                        const Text(
                          'Drag chart to inspect any speed',
                          overflow: TextOverflow.ellipsis,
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
                      (AccelState.hardAccel, 'Hard Accel'),
                    ],
                    onChanged: (v) => setState(() => _curveAccel = v),
                  ),
                ],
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
                      height: 180,
                      width: constraints.maxWidth,
                      child: CustomPaint(
                        painter: SlopeCurvePainter(
                          cars: cars,
                          road: _selectedRoad,
                          accelState: _curveAccel,
                          inspectSpeedMph: _inspectSpeedMph,
                          unit: unit,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              // Quick Speed Presets
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [0.0, 30.0, 50.0, 70.0, 85.0].map((spd) {
                  final active = (_inspectSpeedMph - spd).abs() < 4;
                  return GestureDetector(
                    onTap: () => setState(() => _inspectSpeedMph = spd),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: active ? StillColors.ink : StillColors.well,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${unit.convertFromMph(spd).round()} ${unit.label}',
                        style: StillTheme.monoStyle.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: active
                              ? StillColors.surface
                              : StillColors.inkSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Acceleration Delta Matrix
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
              // Header row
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
                          penalty != null ? '+${penalty.toStringAsFixed(1)}' : '--',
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
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 4. Expandable Sound Profile Breakdown (Layered Depth)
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
                            color: db != null ? StillColors.ink : StillColors.inkMuted,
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
                        label: 'Engine / Drivetrain',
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
