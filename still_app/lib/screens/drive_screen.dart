import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../services/drive_sensor_service.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';
import '../widgets/decibel_ribbon_painter.dart';
import '../widgets/editorial_widgets.dart';
import 'garage_screen.dart';

class DriveScreen extends StatefulWidget {
  const DriveScreen({
    super.key,
    required this.store,
    required this.controller,
  });

  final StillStore store;
  final DriveSensorController controller;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  DriveViewMode _viewMode = DriveViewMode.driver;

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _handleStopAndSave() async {
    final activeCar = widget.store.activeDriveCar;
    final ctrl = widget.controller;
    final duration = ctrl.elapsedSeconds;
    final isWet = ctrl.isWet;
    final acOn = ctrl.acOn;
    final samples = ctrl.stop();
    if (samples.isNotEmpty && activeCar != null) {
      await widget.store.saveDriveSession(
        carId: activeCar.id,
        samples: samples,
        durationSeconds: duration,
        isWet: isWet,
        acOn: acOn,
      );
      if (!mounted) return;
      final cleanCount = samples.where((s) => !s.voiceExcluded).length;
      final mutedCount = samples.length - cleanCount;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved drive to ${activeCar.shortName} ($cleanCount clean samples, $mutedCount voice-muted).',
          ),
        ),
      );
    }
  }

  void _showCarPicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: StillColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SELECT VEHICLE TO RECORD', style: StillTheme.sectionTitle()),
                const SizedBox(height: 10),
                ...widget.store.cars.map((car) {
                  final selected = car.id == widget.store.activeDriveCar?.id;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: car.accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    title: Text(
                      car.fullName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                    subtitle: Text(
                      '${car.powertrain} · ${car.recordedRoads.length}/5 roads · ${car.sessionCount} drives',
                      style: const TextStyle(
                        fontSize: 12,
                        color: StillColors.inkSecondary,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(Icons.check_rounded, color: StillColors.ink)
                        : null,
                    onTap: () {
                      widget.store.setActiveDriveCar(car.id);
                      widget.controller.syncCar(
                        car,
                        calibrationDb: widget.store.micCalibrationDb,
                      );
                      Navigator.pop(ctx);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final car = widget.store.activeDriveCar;
    if (car == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EditorialCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.directions_car_outlined,
                  size: 38,
                  color: StillColors.inkMuted,
                ),
                const SizedBox(height: 12),
                const Text(
                  'No vehicle selected',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Create your first car profile to start measuring cabin noise.',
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
                  label: const Text('Add Your First Car'),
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

    final ctrl = widget.controller;
    final unit = widget.store.speedUnit;
    final displaySpeed = unit.convertFromMph(ctrl.currentSpeedMph).round();
    final quietIdx = SoundAnchor.quietnessIndex(ctrl.currentDb);
    final anchorLabel = SoundAnchor.nearestLabel(ctrl.currentDb);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        // Top Bar: Car Picker + Driver/Passenger Mode Toggle
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: ctrl.isRecording ? null : _showCarPicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: StillColors.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: StillColors.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: car.accentColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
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
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: StillColors.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TactileSegmented<DriveViewMode>(
              value: _viewMode,
              compact: true,
              options: const [
                (DriveViewMode.driver, 'Driver'),
                (DriveViewMode.passenger, 'Passenger'),
              ],
              onChanged: (v) => setState(() => _viewMode = v),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Averaging Window (1s / 3s / 5s) & Speed Units
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('AVG', style: StillTheme.eyebrow()),
                const SizedBox(width: 7),
                TactileSegmented<int>(
                  value: widget.store.averagingWindowSeconds,
                  compact: true,
                  options: const [
                    (1, '1s'),
                    (3, '3s'),
                    (5, '5s'),
                  ],
                  onChanged: (sec) {
                    widget.store.setAveragingWindowSeconds(sec);
                    ctrl.setAveragingWindowSeconds(sec);
                  },
                ),
              ],
            ),
            GestureDetector(
              onTap: widget.store.toggleSpeedUnit,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: StillColors.well,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: StillColors.hairline),
                ),
                child: Text(
                  unit.label.toUpperCase(),
                  style: StillTheme.eyebrow(color: StillColors.ink),
                ),
              ),
            ),
          ],
        ),

        if (ctrl.statusMessage != null) ...[
          const SizedBox(height: 10),
          EditorialCard(
            color: StillColors.terracottaSoft,
            borderColor: StillColors.terracotta.withValues(alpha: 0.35),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              ctrl.statusMessage!,
              style: const TextStyle(
                fontSize: 12,
                color: StillColors.terracotta,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],

        const SizedBox(height: 12),

        // Voice / Speech Rejection Status Strip
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: ctrl.voiceDetected ? StillColors.voiceSoft : StillColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: ctrl.voiceDetected
                  ? StillColors.voiceAccent.withValues(alpha: 0.5)
                  : StillColors.hairline,
            ),
          ),
          child: Row(
            children: [
              Icon(
                ctrl.voiceDetected
                    ? Icons.voice_over_off_rounded
                    : Icons.graphic_eq_rounded,
                size: 17,
                color: ctrl.voiceDetected
                    ? StillColors.voiceAccent
                    : StillColors.sage,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ctrl.voiceDetected
                          ? (ctrl.voiceSubtracted
                              ? 'VOICE DETECTED — SUBTRACTING'
                              : 'VOICE DETECTED — EXCLUDED')
                          : 'VOICE SUBTRACTION ACTIVE',
                      style: StillTheme.eyebrow(
                        color: ctrl.voiceDetected
                            ? StillColors.voiceAccent
                            : StillColors.ink,
                      ),
                    ),
                    Text(
                      ctrl.voiceDetected
                          ? (ctrl.voiceSubtracted
                              ? 'Removing speech in real time · cabin measurement continues'
                              : 'Ignoring spoken voices · cabin average protected')
                          : 'Measuring cabin only · ${ctrl.voiceSubtractedCount} voice windows cleaned',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: StillColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: ctrl.triggerTestVoiceFilter,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: StillColors.voiceAccent,
                ),
                child: const Text(
                  'Test Filter',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Main Mode Body
        if (_viewMode == DriveViewMode.driver)
          _buildDriverMode(car, ctrl, displaySpeed, unit, quietIdx, anchorLabel)
        else
          _buildPassengerMode(car, ctrl, displaySpeed, unit, quietIdx, anchorLabel),

        const SizedBox(height: 14),

        // Transport Controls (Start / Pause / Stop & Save)
        Row(
          children: [
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: () {
                  if (!ctrl.isRecording) {
                    ctrl.start(
                      car,
                      calibrationDb: widget.store.micCalibrationDb,
                      averagingWindowSeconds:
                          widget.store.averagingWindowSeconds,
                    );
                  } else {
                    ctrl.pause();
                  }
                },
                icon: Icon(
                  !ctrl.isRecording
                      ? Icons.fiber_manual_record_rounded
                      : (ctrl.isEffectivelyPaused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded),
                  size: 18,
                ),
                label: Text(
                  !ctrl.isRecording
                      ? 'Start Recording'
                      : (ctrl.isEffectivelyPaused ? 'Resume' : 'Pause'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: !ctrl.isRecording
                      ? StillColors.ink
                      : StillColors.surface,
                  foregroundColor: !ctrl.isRecording
                      ? StillColors.surface
                      : StillColors.ink,
                  elevation: 0,
                  side: const BorderSide(color: StillColors.hairlineStrong),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            if (ctrl.isRecording) ...[
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _handleStopAndSave,
                  icon: const Icon(Icons.stop_rounded, size: 18),
                  label: const Text(
                    'Save',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StillColors.terracotta,
                    foregroundColor: StillColors.surface,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildDriverMode(
    CarProfile car,
    DriveSensorController ctrl,
    int displaySpeed,
    SpeedUnit unit,
    int quietIdx,
    String anchorLabel,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Oversized Glanceable Hero
        EditorialCard(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (ctrl.isRecording && !ctrl.isEffectivelyPaused)
                              ? StillColors.terracotta
                              : StillColors.hairlineStrong,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        !ctrl.isRecording
                            ? 'STANDBY'
                            : (ctrl.audioInterrupted
                                ? 'INTERRUPTED · ${_formatDuration(ctrl.elapsedSeconds)}'
                                : (ctrl.isPaused
                                    ? 'PAUSED · ${_formatDuration(ctrl.elapsedSeconds)}'
                                    : 'REC · ${_formatDuration(ctrl.elapsedSeconds)}')),
                        style: StillTheme.eyebrow(
                          color: (ctrl.isRecording && !ctrl.isEffectivelyPaused)
                              ? StillColors.terracotta
                              : StillColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  if (ctrl.hasReading)
                    QuietnessPill(score: quietIdx, accent: car.accentColor),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    ctrl.hasReading ? ctrl.currentDb.toStringAsFixed(1) : '--.-',
                    style: StillTheme.tabularStyle.copyWith(
                      fontSize: 68,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -2.4,
                      height: 1.0,
                      color: ctrl.voiceDetected
                          ? StillColors.voiceAccent
                          : StillColors.ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'dB(A)',
                    style: StillTheme.monoStyle.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: StillColors.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      ctrl.hasReading
                          ? '≈ $anchorLabel'
                          : (ctrl.isRecording
                              ? 'Sampling ${ctrl.averagingWindowSeconds}s window…'
                              : 'Tap Start Recording to measure'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: StillColors.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$displaySpeed ${unit.label} · ${ctrl.accelState.label}',
                    style: StillTheme.monoStyle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: StillColors.ink,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Oversized One-Tap Road Surface Tiles (Driver-Safe)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('ROAD SURFACE (ONE-TAP)', style: StillTheme.sectionTitle()),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: ctrl.toggleAutoRoadTagging,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: ctrl.autoRoadTagging
                          ? StillColors.sageSoft
                          : StillColors.well,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: ctrl.autoRoadTagging
                            ? StillColors.sage.withValues(alpha: 0.45)
                            : StillColors.hairline,
                      ),
                    ),
                    child: Text(
                      'AUTO',
                      style: StillTheme.eyebrow(
                        color: ctrl.autoRoadTagging
                            ? StillColors.sage
                            : StillColors.inkMuted,
                      ).copyWith(fontSize: 9.5),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  ctrl.roadType.label,
                  style: StillTheme.monoStyle.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: StillColors.ink,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.55,
          children: RoadType.values.map((road) {
            final active = ctrl.roadType == road;
            return GestureDetector(
              onTap: () => ctrl.setRoadType(road),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: active ? StillColors.ink : StillColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: active ? StillColors.ink : StillColors.hairline,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        road.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: active ? StillColors.surface : StillColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      road.shortCode,
                      style: StillTheme.monoStyle.copyWith(
                        fontSize: 10,
                        color: active
                            ? StillColors.surface.withValues(alpha: 0.7)
                            : StillColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildPassengerMode(
    CarProfile car,
    DriveSensorController ctrl,
    int displaySpeed,
    SpeedUnit unit,
    int quietIdx,
    String anchorLabel,
  ) {
    final b = ctrl.breakdown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact Hero + Perceptual Anchor Ruler
        EditorialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        ctrl.hasReading
                            ? ctrl.currentDb.toStringAsFixed(1)
                            : '--.-',
                        style: StillTheme.tabularStyle.copyWith(
                          fontSize: 40,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1.5,
                          color: ctrl.voiceDetected
                              ? StillColors.voiceAccent
                              : StillColors.ink,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'dB(A)',
                        style: StillTheme.monoStyle.copyWith(
                          fontSize: 12.5,
                          color: StillColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (ctrl.hasReading)
                        QuietnessPill(score: quietIdx, accent: car.accentColor),
                      const SizedBox(height: 4),
                      Text(
                        ctrl.hasReading
                            ? '≈ $anchorLabel'
                            : (ctrl.isRecording
                                ? 'Sampling ${ctrl.averagingWindowSeconds}s…'
                                : 'Standby'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: StillColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PerceptualAnchorRuler(
                currentDb: ctrl.currentDb,
                accentColor: ctrl.voiceDetected
                    ? StillColors.voiceAccent
                    : car.accentColor,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Live Decibel Ribbon
        EditorialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('LIVE DECIBEL RIBBON', style: StillTheme.eyebrow()),
                  Text(
                    ctrl.isRecording
                        ? _formatDuration(ctrl.elapsedSeconds)
                        : 'READY',
                    style: StillTheme.monoStyle.copyWith(
                      fontSize: 11,
                      color: StillColors.inkSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 84,
                width: double.infinity,
                child: CustomPaint(
                  painter: DecibelRibbonPainter(
                    samples: ctrl.ribbonHistory,
                    accentColor: car.accentColor,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _LegendDot(color: car.accentColor, label: 'Clean cabin'),
                  const SizedBox(width: 14),
                  const _LegendDot(
                    color: StillColors.voiceAccent,
                    label: 'Voice-muted spike',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3-Column Telemetry Strip
        EditorialCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              _TelemetryCell(
                label: 'SPEED',
                value: '$displaySpeed ${unit.label}',
                sub: ctrl.accelState.label,
              ),
              Container(width: 1, height: 34, color: StillColors.hairline),
              _TelemetryCell(
                label: 'ACCEL',
                value: '${ctrl.currentGForce.toStringAsFixed(2)} g',
                sub: ctrl.accelState == AccelState.hardAccel ? 'Load' : 'Steady',
              ),
              Container(width: 1, height: 34, color: StillColors.hairline),
              _TelemetryCell(
                label: 'CLEAN AVG',
                value: ctrl.hasReading
                    ? '${ctrl.sessionCleanAvgDb.toStringAsFixed(1)} dB'
                    : '--.- dB',
                sub: '${ctrl.sessionSamples.length} pts',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Live 3-Band Breakdown + Context Chips
        EditorialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('LIVE FREQUENCY MIX', style: StillTheme.eyebrow()),
                  Row(
                    children: [
                      _ContextChip(
                        label: ctrl.autoWetDetection
                            ? (ctrl.isWet ? 'Auto Wet' : 'Auto Dry')
                            : (ctrl.isWet ? 'Wet Road' : 'Dry Road'),
                        active: ctrl.isWet,
                        onTap: ctrl.toggleWet,
                        onLongPress: ctrl.toggleAutoWetDetection,
                      ),
                      const SizedBox(width: 6),
                      _ContextChip(
                        label: ctrl.acOn ? 'AC On' : 'AC Off',
                        active: ctrl.acOn,
                        onTap: ctrl.toggleAc,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _MiniBandBar(
                label: 'Tire / Road (Broadband)',
                pct: b.tireRoadPct,
                color: StillColors.cobalt,
              ),
              const SizedBox(height: 6),
              _MiniBandBar(
                label: car.isEv
                    ? 'EV Motor (Whine + Load)'
                    : 'Engine / Drive (Tonal + Load)',
                pct: b.enginePct,
                color: StillColors.terracotta,
              ),
              const SizedBox(height: 6),
              _MiniBandBar(
                label: 'Wind / Aero (High Broadband)',
                pct: b.windPct,
                color: StillColors.sage,
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: StillColors.hairline),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('SOUND QUALITY', style: StillTheme.eyebrow()),
                  Text(
                    ctrl.hasReading ? ctrl.psycho.characterLabel : 'Standby',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: StillColors.inkSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _TelemetryCell(
                    label: 'TONALITY',
                    value: ctrl.hasReading
                        ? '${(ctrl.psycho.tonality * 100).round()}%'
                        : '--',
                    sub: 'Whine/drone',
                  ),
                  Container(width: 1, height: 30, color: StillColors.hairline),
                  _TelemetryCell(
                    label: 'SHARPNESS',
                    value: ctrl.hasReading
                        ? ctrl.psycho.sharpness.toStringAsFixed(2)
                        : '--',
                    sub: 'Hiss/edge',
                  ),
                  Container(width: 1, height: 30, color: StillColors.hairline),
                  _TelemetryCell(
                    label: 'HARSHNESS',
                    value: ctrl.hasReading
                        ? '${ctrl.psycho.impulsiveness.toStringAsFixed(1)} dB'
                        : '--',
                    sub: 'Bump crest',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: RoadType.values.map((r) {
                    final active = ctrl.roadType == r;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onTap: () => ctrl.setRoadType(r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: active ? StillColors.ink : StillColors.well,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            r.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? StillColors.surface
                                  : StillColors.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  const _TelemetryCell({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: StillTheme.eyebrow().copyWith(fontSize: 9.5)),
          const SizedBox(height: 3),
          Text(
            value,
            style: StillTheme.monoStyle.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            sub,
            style: const TextStyle(fontSize: 10.5, color: StillColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _ContextChip extends StatelessWidget {
  const _ContextChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? StillColors.cobaltSoft : StillColors.well,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? StillColors.cobalt.withValues(alpha: 0.4)
                : StillColors.hairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: active ? StillColors.cobalt : StillColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _MiniBandBar extends StatelessWidget {
  const _MiniBandBar({
    required this.label,
    required this.pct,
    required this.color,
  });

  final String label;
  final double pct;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                color: StillColors.inkSecondary,
              ),
            ),
            Text(
              '${pct.round()}%',
              style: StillTheme.monoStyle.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (pct / 100.0).clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: StillColors.well,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: StillColors.inkMuted),
        ),
      ],
    );
  }
}
