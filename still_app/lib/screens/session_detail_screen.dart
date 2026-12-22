import 'package:flutter/material.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import '../theme/still_theme.dart';
import '../widgets/editorial_widgets.dart';

class SessionDetailScreen extends StatefulWidget {
  const SessionDetailScreen({
    super.key,
    required this.store,
    required this.sessionId,
  });

  final StillStore store;
  final String sessionId;

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  late final TextEditingController _notesController;
  bool _savingNotes = false;

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    final initial = _findSession();
    _notesController = TextEditingController(text: initial?.notes ?? '');
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  DriveSessionRecord? _findSession() {
    return widget.store.sessions
        .where((s) => s.id == widget.sessionId)
        .firstOrNull;
  }

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final month = _monthNames[local.month - 1];
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$month $day, ${local.year} · $hour:$minute';
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _saveNotes(DriveSessionRecord session) async {
    setState(() => _savingNotes = true);
    await widget.store.updateSessionNotes(session.id, _notesController.text);
    if (!mounted) return;
    setState(() => _savingNotes = false);
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Session notes saved.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _confirmDelete(DriveSessionRecord session, String carLabel) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: StillColors.surface,
          title: Text('DELETE SESSION', style: StillTheme.sectionTitle()),
          content: Text(
            'Delete this ${_formatDuration(session.durationSeconds)} session (${session.avgDb.toStringAsFixed(1)} dB) from $carLabel?',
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
                await widget.store.deleteSession(session.id);
                if (mounted) {
                  Navigator.pop(context);
                }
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

  List<_ParsedBucketRow> _parseBuckets(DriveSessionRecord session) {
    final rows = <_ParsedBucketRow>[];
    for (final entry in session.bucketDeltas.entries) {
      final parts = entry.key.split('_');
      if (parts.length != 3) continue;
      final road = RoadType.values.where((r) => r.name == parts[0]).firstOrNull;
      final speedBinMph = int.tryParse(parts[1]);
      final accel =
          AccelState.values.where((a) => a.name == parts[2]).firstOrNull;
      if (road == null || speedBinMph == null || accel == null) continue;
      if (entry.value.count <= 0) continue;

      rows.add(
        _ParsedBucketRow(
          road: road,
          speedBinMph: speedBinMph,
          accel: accel,
          bucket: entry.value,
        ),
      );
    }

    rows.sort((a, b) {
      final roadCmp = a.road.index.compareTo(b.road.index);
      if (roadCmp != 0) return roadCmp;
      final speedCmp = a.speedBinMph.compareTo(b.speedBinMph);
      if (speedCmp != 0) return speedCmp;
      return a.accel.index.compareTo(b.accel.index);
    });
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final session = _findSession();
        if (session == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Session')),
            body: const Center(
              child: Text(
                'Session not found.',
                style: TextStyle(color: StillColors.inkSecondary),
              ),
            ),
          );
        }

        final car = widget.store.cars
            .where((c) => c.id == session.carId)
            .firstOrNull;
        final carLabel = car?.fullName ?? 'Vehicle';
        final accent = car?.accentColor ?? StillColors.ink;
        final quietness = SoundAnchor.quietnessIndex(session.avgDb);
        final unit = widget.store.speedUnit;
        final bucketRows = _parseBuckets(session);

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  carLabel,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  _formatDateTime(session.recordedAt),
                  style: StillTheme.monoStyle.copyWith(
                    fontSize: 11,
                    color: StillColors.inkSecondary,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Delete session',
                onPressed: () => _confirmDelete(session, carLabel),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: StillColors.terracotta,
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              // 1. Hero Summary Card
              EditorialCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('SESSION SUMMARY', style: StillTheme.eyebrow()),
                        QuietnessPill(score: quietness, accent: accent),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          session.avgDb.toStringAsFixed(1),
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.0,
                            color: StillColors.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'dB(A)',
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: StillColors.inkSecondary,
                          ),
                        ),
                        const Spacer(),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _formatDuration(session.durationSeconds),
                              style: StillTheme.monoStyle.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: StillColors.ink,
                              ),
                            ),
                            Text(
                              'DURATION',
                              style: StillTheme.eyebrow().copyWith(fontSize: 9),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: StillColors.hairline),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ...session.roads.map(
                          (r) => _MetaChip(
                            label: r.label,
                            foreground: accent,
                            background: StillColors.softFor(accent),
                            borderColor: accent.withValues(alpha: 0.3),
                          ),
                        ),
                        _MetaChip(
                          label: session.isWet ? 'Wet Road' : 'Dry Road',
                          icon: session.isWet
                              ? Icons.water_drop_outlined
                              : Icons.wb_sunny_outlined,
                          foreground: session.isWet
                              ? StillColors.cobalt
                              : StillColors.inkSecondary,
                          background: session.isWet
                              ? StillColors.cobaltSoft
                              : StillColors.well,
                        ),
                        _MetaChip(
                          label: session.acOn ? 'AC On' : 'AC Off',
                          icon: Icons.ac_unit_rounded,
                          foreground: session.acOn
                              ? StillColors.sage
                              : StillColors.inkSecondary,
                          background: session.acOn
                              ? StillColors.sageSoft
                              : StillColors.well,
                        ),
                        _MetaChip(
                          label: '${session.voiceExcludedCount} speech muted',
                          icon: Icons.record_voice_over_outlined,
                          foreground: session.voiceExcludedCount > 0
                              ? StillColors.voiceAccent
                              : StillColors.inkSecondary,
                          background: session.voiceExcludedCount > 0
                              ? StillColors.voiceSoft
                              : StillColors.well,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Sound Quality Card (when avgPsycho is available)
              if (session.avgPsycho != null) ...[
                EditorialCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('SOUND QUALITY', style: StillTheme.eyebrow()),
                          Text(
                            session.avgPsycho!.characterLabel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: StillColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _PsychoCell(
                            label: 'TONALITY',
                            value:
                                '${(session.avgPsycho!.tonality * 100).round()}%',
                            sub: 'Whine/drone',
                          ),
                          Container(
                            width: 1,
                            height: 32,
                            color: StillColors.hairline,
                          ),
                          _PsychoCell(
                            label: 'SHARPNESS',
                            value:
                                session.avgPsycho!.sharpness.toStringAsFixed(2),
                            sub: 'Hiss/edge',
                          ),
                          Container(
                            width: 1,
                            height: 32,
                            color: StillColors.hairline,
                          ),
                          _PsychoCell(
                            label: 'HARSHNESS',
                            value:
                                '${session.avgPsycho!.impulsiveness.toStringAsFixed(1)} dB',
                            sub: 'Bump crest',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 3. Speed & Road Breakdown Card
              EditorialCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'SPEED & ROAD BREAKDOWN',
                          style: StillTheme.eyebrow(),
                        ),
                        Text(
                          '${bucketRows.length} ${bucketRows.length == 1 ? 'bucket' : 'buckets'}',
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 10.5,
                            color: StillColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (bucketRows.isEmpty)
                      const Text(
                        'No speed and road buckets recorded in this session.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: StillColors.inkSecondary,
                        ),
                      )
                    else
                      ...bucketRows.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final row = entry.value;
                        final displaySpeed = unit
                            .convertFromMph(row.speedBinMph.toDouble())
                            .round();
                        final totalMix = row.bucket.avgTire +
                            row.bucket.avgEngine +
                            row.bucket.avgWind;
                        final tirePct = totalMix > 0
                            ? (row.bucket.avgTire / totalMix * 100).round()
                            : 0;
                        final enginePct = totalMix > 0
                            ? (row.bucket.avgEngine / totalMix * 100).round()
                            : 0;
                        final windPct = totalMix > 0
                            ? (100 - tirePct - enginePct).clamp(0, 100)
                            : 0;

                        return Column(
                          children: [
                            if (idx > 0)
                              const Divider(
                                height: 16,
                                color: StillColors.hairline,
                              ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${row.road.label} · $displaySpeed ${unit.label} · ${row.accel.label}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: StillColors.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Tire $tirePct% · Engine $enginePct% · Wind $windPct%',
                                        style: StillTheme.monoStyle.copyWith(
                                          fontSize: 10.5,
                                          color: StillColors.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${row.bucket.avgDb.toStringAsFixed(1)} dB',
                                      style: StillTheme.monoStyle.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: StillColors.ink,
                                      ),
                                    ),
                                    Text(
                                      '${row.bucket.count} ${row.bucket.count == 1 ? 'sample' : 'samples'}',
                                      style: StillTheme.monoStyle.copyWith(
                                        fontSize: 10,
                                        color: StillColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        );
                      }),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 4. Test-Drive Notes Card
              EditorialCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('TEST-DRIVE NOTES', style: StillTheme.eyebrow()),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _notesController,
                      minLines: 3,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: StillColors.ink,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            'Tire brand, pavement type, AC fan speed, dealership notes...',
                        hintStyle: const TextStyle(
                          fontSize: 12.5,
                          color: StillColors.inkMuted,
                        ),
                        filled: true,
                        fillColor: StillColors.well,
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              const BorderSide(color: StillColors.hairline),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              const BorderSide(color: StillColors.hairline),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: StillColors.ink,
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        onPressed:
                            _savingNotes ? null : () => _saveNotes(session),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Save Notes'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: StillColors.ink,
                          foregroundColor: StillColors.surface,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ParsedBucketRow {
  const _ParsedBucketRow({
    required this.road,
    required this.speedBinMph,
    required this.accel,
    required this.bucket,
  });

  final RoadType road;
  final int speedBinMph;
  final AccelState accel;
  final RecordedBucket bucket;
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.label,
    this.icon,
    required this.foreground,
    required this.background,
    this.borderColor,
  });

  final String label;
  final IconData? icon;
  final Color foreground;
  final Color background;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor ?? StillColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: StillTheme.monoStyle.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _PsychoCell extends StatelessWidget {
  const _PsychoCell({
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
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: StillColors.ink,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            sub,
            style: const TextStyle(
              fontSize: 10,
              color: StillColors.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
