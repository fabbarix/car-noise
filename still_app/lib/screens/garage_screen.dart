import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';
import '../widgets/editorial_widgets.dart';
import 'session_detail_screen.dart';

/// Opens the modal bottom sheet to create or edit a vehicle profile.
Future<CarProfile?> showAddCarDialog(
  BuildContext context,
  StillStore store, {
  bool isFirstCar = false,
  CarProfile? existingCar,
}) {
  final isEditing = existingCar != null;
  final yearCtrl = TextEditingController(
    text: isEditing ? '${existingCar.year}' : '2025',
  );
  final modelCtrl = TextEditingController(
    text: isEditing ? existingCar.makeModel : '',
  );
  final notesCtrl = TextEditingController(
    text: isEditing ? existingCar.editorialNote : '',
  );
  String powertrain = isEditing ? existingCar.powertrain : 'EV';

  return showModalBottomSheet<CarProfile>(
    context: context,
    isScrollControlled: true,
    backgroundColor: StillColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isEditing
                        ? 'EDIT VEHICLE PROFILE'
                        : (isFirstCar
                            ? 'ADD YOUR FIRST VEHICLE'
                            : 'ADD VEHICLE PROFILE'),
                    style: StillTheme.sectionTitle(),
                  ),
                  if (isFirstCar && !isEditing) ...[
                    const SizedBox(height: 4),
                    const Text(
                      'Create a vehicle profile to start measuring cabin noise.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: StillColors.inkSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SizedBox(
                        width: 92,
                        child: TextField(
                          controller: yearCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Year',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: modelCtrl,
                          autofocus: isFirstCar && !isEditing,
                          decoration: const InputDecoration(
                            labelText: 'Make & Model (e.g. BMW i4 eDrive40)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('POWERTRAIN', style: StillTheme.eyebrow()),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: ['EV', 'Hybrid', 'Turbo', 'ICE'].map((pt) {
                      final active = powertrain == pt;
                      return ChoiceChip(
                        label: Text(pt == 'EV' ? '⚡ EV' : pt),
                        selected: active,
                        onSelected: (_) => setModalState(() => powertrain = pt),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    powertrain == 'EV'
                        ? 'Uses EV acoustic model: tracks high-frequency motor/inverter whine and assigns low-frequency road rumble to tires.'
                        : 'Uses ICE/Hybrid acoustic model: tracks engine firing orders and load alongside tire and wind noise.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: StillColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tires / trim notes (optional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () async {
                      if (modelCtrl.text.trim().isEmpty) return;
                      final year = int.tryParse(yearCtrl.text.trim()) ?? 2025;
                      if (isEditing) {
                        await store.updateCar(
                          carId: existingCar.id,
                          year: year,
                          makeModel: modelCtrl.text.trim(),
                          powertrain: powertrain,
                          notes: notesCtrl.text.trim(),
                        );
                        if (ctx.mounted) {
                          final updated = store.cars
                              .where((c) => c.id == existingCar.id)
                              .firstOrNull;
                          Navigator.pop(ctx, updated);
                        }
                      } else {
                        final created = await store.addCar(
                          year: year,
                          makeModel: modelCtrl.text.trim(),
                          powertrain: powertrain,
                          notes: notesCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx, created);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StillColors.ink,
                      foregroundColor: StillColors.surface,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      isEditing ? 'Save Changes' : 'Create Car Profile',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class GarageScreen extends StatelessWidget {
  const GarageScreen({
    super.key,
    required this.store,
    required this.onDriveCar,
    this.onCarRemoved,
  });

  final StillStore store;
  final ValueChanged<CarProfile> onDriveCar;
  final ValueChanged<CarProfile>? onCarRemoved;

  void _confirmClearCarData(BuildContext context, CarProfile car) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: StillColors.surface,
          title: Text('ERASE COLLECTED DATA', style: StillTheme.sectionTitle()),
          content: Text(
            'Erase all recorded noise data and drive sessions for ${car.fullName}? The vehicle profile will stay in your garage.',
            style: const TextStyle(
              fontSize: 13,
              color: StillColors.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await store.clearCarData(car.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Erased collected data for ${car.shortName}.'),
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: StillColors.terracotta,
                foregroundColor: StillColors.surface,
              ),
              child: const Text('Erase Data'),
            ),
          ],
        );
      },
    );
  }

  void _confirmDeleteSession(
    BuildContext context,
    DriveSessionRecord sess,
    String carLabel,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: StillColors.surface,
          title: Text('DELETE SESSION', style: StillTheme.sectionTitle()),
          content: Text(
            'Delete this ${sess.durationSeconds}s session (${sess.avgDb.toStringAsFixed(1)} dB) from $carLabel?',
            style: const TextStyle(
              fontSize: 13,
              color: StillColors.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await store.deleteSession(sess.id);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: StillColors.terracotta,
                foregroundColor: StillColors.surface,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _confirmRemoveCar(BuildContext context, CarProfile car) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: StillColors.surface,
          title: Text('REMOVE VEHICLE', style: StillTheme.sectionTitle()),
          content: Text(
            'Remove ${car.fullName} from your garage? This will also delete its recorded sessions.',
            style: const TextStyle(
              fontSize: 13,
              color: StillColors.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                onCarRemoved?.call(car);
                await store.removeCar(car.id);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: StillColors.terracotta,
                foregroundColor: StillColors.surface,
              ),
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );
  }

  void _showCalibrationDialog(BuildContext context) {
    double offset = store.micCalibrationDb;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: StillColors.surface,
              title: Text('MICROPHONE CALIBRATION', style: StillTheme.sectionTitle()),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Adjust SPL offset if you have verified your phone microphone against a dedicated dB(A) meter.',
                    style: TextStyle(fontSize: 12.5, color: StillColors.inkSecondary),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Text(
                      '${offset >= 0 ? '+' : ''}${offset.toStringAsFixed(1)} dB',
                      style: StillTheme.monoStyle.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Slider(
                    value: offset,
                    min: -12.0,
                    max: 12.0,
                    divisions: 48,
                    activeColor: StillColors.ink,
                    onChanged: (v) => setDialogState(() => offset = v),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    store.setMicCalibrationDb(0.0);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Reset 0.0'),
                ),
                ElevatedButton(
                  onPressed: () {
                    store.setMicCalibrationDb(offset);
                    Navigator.pop(ctx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StillColors.ink,
                    foregroundColor: StillColors.surface,
                  ),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openShareSheet(BuildContext context, CarProfile car) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ShareSpecModal(car: car, store: store),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        // Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('LOCAL GARAGE', style: StillTheme.sectionTitle()),
                  const SizedBox(height: 2),
                  Text(
                    '${store.cars.length} vehicle profiles · on-device',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: StillColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Microphone Calibration',
                  onPressed: () => _showCalibrationDialog(context),
                  icon: const Icon(Icons.tune_rounded, size: 20),
                  color: StillColors.inkSecondary,
                ),
                ElevatedButton.icon(
                  onPressed: () => showAddCarDialog(
                    context,
                    store,
                    isFirstCar: store.cars.isEmpty,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Car'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StillColors.ink,
                    foregroundColor: StillColors.surface,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Empty Garage State
        if (store.cars.isEmpty)
          EditorialCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
            child: Column(
              children: [
                const Icon(
                  Icons.directions_car_outlined,
                  size: 34,
                  color: StillColors.inkMuted,
                ),
                const SizedBox(height: 10),
                const Text(
                  'No vehicles in your garage yet',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Add your first vehicle to record cabin noise and compare cars.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: StillColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () =>
                      showAddCarDialog(context, store, isFirstCar: true),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Your First Car'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StillColors.ink,
                    foregroundColor: StillColors.surface,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Car Profile Cards
        ...store.cars.map((car) {
          final q = car.quietnessScore();
          final hwy = car.dbAt(road: RoadType.highway, speedMph: 70);
          final city = car.dbAt(road: RoadType.city, speedMph: 30);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: EditorialCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 5),
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: car.accentColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              car.fullName,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                            Text(
                              '${car.isEv ? '⚡ EV' : car.powertrain} · ${car.sessionCount} drives logged',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: StillColors.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (q != null)
                        QuietnessPill(score: q, accent: car.accentColor)
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: StillColors.well,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: StillColors.hairline),
                          ),
                          child: Text(
                            'NO DATA',
                            style: StillTheme.eyebrow(
                              color: StillColors.inkMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'CITY 30: ${city != null ? '${city.toStringAsFixed(1)} dB' : '--.- dB'}',
                        style: StillTheme.monoStyle.copyWith(
                          fontSize: 11.5,
                          color: StillColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        'HWY 70: ${hwy != null ? '${hwy.toStringAsFixed(1)} dB' : '--.- dB'}',
                        style: StillTheme.monoStyle.copyWith(
                          fontSize: 11.5,
                          color: StillColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 5-Road Coverage Badges
                  Row(
                    children: RoadType.values.map((r) {
                      final hasRoad = car.recordedRoads.contains(r);
                      return Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: hasRoad
                                ? StillColors.softFor(car.accentColor)
                                : StillColors.well,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: hasRoad
                                  ? car.accentColor.withValues(alpha: 0.35)
                                  : StillColors.hairline,
                            ),
                          ),
                          child: Text(
                            r.shortCode,
                            style: StillTheme.monoStyle.copyWith(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: hasRoad
                                  ? car.accentColor
                                  : StillColors.inkMuted,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: StillColors.hairline),
                  const SizedBox(height: 8),

                  // Quick Actions: Drive, Share, Erase Data & Remove
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => onDriveCar(car),
                          icon: const Icon(Icons.fiber_manual_record_rounded,
                              size: 14),
                          label: const Text('Record'),
                          style: TextButton.styleFrom(
                            foregroundColor: StillColors.ink,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 18, color: StillColors.hairline),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => _openShareSheet(context, car),
                          icon: const Icon(Icons.ios_share_rounded, size: 15),
                          label: const Text('Share'),
                          style: TextButton.styleFrom(
                            foregroundColor: StillColors.inkSecondary,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 18, color: StillColors.hairline),
                      IconButton(
                        tooltip: 'Edit vehicle / EV setting',
                        onPressed: () => showAddCarDialog(
                          context,
                          store,
                          existingCar: car,
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        color: StillColors.inkSecondary,
                      ),
                      IconButton(
                        tooltip: 'Erase collected data',
                        onPressed: (car.sessionCount > 0 ||
                                car.recordedBuckets.isNotEmpty)
                            ? () => _confirmClearCarData(context, car)
                            : null,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        color: StillColors.inkSecondary,
                        disabledColor: StillColors.hairlineStrong,
                      ),
                      IconButton(
                        tooltip: 'Remove vehicle',
                        onPressed: () => _confirmRemoveCar(context, car),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        color: StillColors.terracotta,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),

        // Recorded Sessions Log
        if (store.sessions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('RECORDED SESSIONS', style: StillTheme.sectionTitle()),
          const SizedBox(height: 8),
          ...store.sessions.map((sess) {
            final car = store.cars
                .where((c) => c.id == sess.carId)
                .firstOrNull;
            final carLabel = car?.shortName ?? 'Vehicle';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => SessionDetailScreen(
                          store: store,
                          sessionId: sess.id,
                        ),
                      ),
                    );
                  },
                  child: EditorialCard(
                    padding: const EdgeInsets.fromLTRB(13, 8, 6, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      carLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (sess.notes.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.notes_rounded,
                                      size: 13,
                                      color: StillColors.inkMuted,
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                '${sess.roads.map((r) => r.shortCode).join(' · ')} · ${sess.durationSeconds}s · ${sess.voiceExcludedCount} speech muted',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: StillColors.inkSecondary,
                                ),
                              ),
                              if (sess.notes.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  sess.notes,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    color: StillColors.inkMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Text(
                          '${sess.avgDb.toStringAsFixed(1)} dB',
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: StillColors.inkMuted,
                        ),
                        IconButton(
                          tooltip: 'Delete session',
                          onPressed: () =>
                              _confirmDeleteSession(context, sess, carLabel),
                          icon:
                              const Icon(Icons.delete_outline_rounded, size: 18),
                          color: StillColors.terracotta,
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}
