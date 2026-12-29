import 'dart:math' as math;
import 'package:flutter/material.dart';

enum RoadType {
  highway('Highway', 'HWY', 0.0),
  city('City Street', 'CTY', -1.8),
  mountain('Mountain', 'MTN', 1.4),
  countryside('Countryside', 'CTRY', 0.7),
  dirt('Dirt Road', 'DRT', 4.6);

  const RoadType(this.label, this.shortCode, this.baseDeltaDb);
  final String label;
  final String shortCode;
  final double baseDeltaDb;
}

enum AccelState {
  idle('Idle', 0.0),
  cruise('Cruise', 0.0),
  lightAccel('Light Accel', 1.6),
  hardAccel('Hard Accel', 4.8);

  const AccelState(this.label, this.defaultPenaltyDb);
  final String label;
  final double defaultPenaltyDb;
}

enum SpeedUnit {
  mph('mph', 1.0),
  kmh('km/h', 1.60934);

  const SpeedUnit(this.label, this.factorFromMph);
  final String label;
  final double factorFromMph;

  double convertFromMph(double mph) => mph * factorFromMph;
}

enum DriveViewMode { driver, passenger }

class SoundAnchor {
  const SoundAnchor({
    required this.db,
    required this.label,
    required this.shortLabel,
  });

  final double db;
  final String label;
  final String shortLabel;

  static const List<SoundAnchor> benchmarks = [
    SoundAnchor(db: 45, label: 'Quiet Library', shortLabel: 'Library'),
    SoundAnchor(db: 55, label: 'Quiet Office', shortLabel: 'Office'),
    SoundAnchor(db: 65, label: 'Normal Conversation', shortLabel: 'Convo'),
    SoundAnchor(db: 72, label: 'Busy Café', shortLabel: 'Café'),
    SoundAnchor(db: 80, label: 'City Traffic', shortLabel: 'Traffic'),
  ];

  static String nearestLabel(double db) {
    SoundAnchor best = benchmarks.first;
    double bestDist = (db - best.db).abs();
    for (final anchor in benchmarks.skip(1)) {
      final d = (db - anchor.db).abs();
      if (d < bestDist) {
        bestDist = d;
        best = anchor;
      }
    }
    return best.label;
  }

  /// Maps cabin dB(A) onto a 0–100 Editorial Quietness Index.
  /// 45 dB => 100 (whisper quiet), 82 dB => 15 (fatiguing).
  static int quietnessIndex(double db) {
    final raw = 100.0 - ((db - 46.0) * 2.35);
    return raw.clamp(10, 99).round();
  }

  /// Stevens' power-law / ISO 532B perceptual loudness approximation in Sones.
  /// 40 dB ≈ 1.0 Sone; every +10 dB doubles perceived loudness (60 dB = 4.0, 70 dB = 8.0).
  static double dbToSones(double dbA) {
    return math.pow(2.0, (dbA - 40.0) / 10.0).toDouble().clamp(0.5, 32.0);
  }

  /// Perceived loudness multiplier for a given dB difference (+10 dB = 2.0x, +5 dB ≈ 1.41x).
  static double loudnessRatio(double deltaDb) {
    return math.pow(2.0, deltaDb / 10.0).toDouble();
  }

  /// Acoustic energy / intensity ratio for a given dB difference (+3 dB = 2.0x, +10 dB = 10.0x).
  static double energyRatio(double deltaDb) {
    return math.pow(10.0, deltaDb / 10.0).toDouble();
  }

  /// 0–100 perceived harshness combining Sharpness (hiss), Tonality (whine/drone),
  /// and Impulsiveness (bumps/roughness). Higher = more irritating/fatiguing.
  static double harshnessScore(PsychoacousticMetrics p) {
    final sharpPart = ((p.sharpness - 0.5) / 1.7).clamp(0.0, 1.0) * 40.0;
    final tonalPart = (p.tonality / 0.55).clamp(0.0, 1.0) * 32.0;
    final impPart = (p.impulsiveness / 8.0).clamp(0.0, 1.0) * 28.0;
    return (sharpPart + tonalPart + impPart).clamp(0.0, 100.0);
  }

  /// Zwicker-inspired 0–100 Cabin Comfort Score weighting linear Sone loudness (65%)
  /// plus Warmth (15%), Calmness/non-tonality (10%), and Smoothness (10%).
  static int comfortScore({
    required double dbA,
    PsychoacousticMetrics? psycho,
  }) {
    final sones = dbToSones(dbA);
    // 1.5 Sones (~46 dB) -> 100, 14 Sones (~78 dB) -> 10
    final quietness = (100.0 - ((sones - 1.5) / 12.5) * 90.0).clamp(10.0, 100.0);
    if (psycho == null) return quietness.round();
    final warmth = (100.0 - ((psycho.sharpness - 0.5) / 1.7).clamp(0.0, 1.0) * 100.0);
    final calmness = (100.0 - (psycho.tonality / 0.55).clamp(0.0, 1.0) * 100.0);
    final smoothness = (100.0 - (psycho.impulsiveness / 8.0).clamp(0.0, 1.0) * 100.0);
    final total = quietness * 0.65 + warmth * 0.15 + calmness * 0.10 + smoothness * 0.10;
    return total.clamp(10.0, 99.0).round();
  }

  /// Quadrant label for the 2D Loudness (Sones) vs Harshness (0–100) Comfort Map.
  static String comfortQuadrantLabel(double sones, double harshness) {
    final quiet = sones <= 6.0; // <= ~66 dB(A)
    final smooth = harshness <= 45.0;
    if (quiet && smooth) return 'Library-Calm';
    if (quiet && !smooth) return 'Quiet · Sharp/Whiny';
    if (!quiet && smooth) return 'Loud · Warm';
    return 'Fatiguing';
  }
}

class FrequencyBreakdown {
  const FrequencyBreakdown({
    required this.tireRoadPct,
    required this.enginePct,
    required this.windPct,
  });

  final double tireRoadPct;
  final double enginePct;
  final double windPct;

  String get dominantSource {
    if (tireRoadPct >= enginePct && tireRoadPct >= windPct) {
      return 'Tire & Road Rumble';
    }
    if (enginePct >= tireRoadPct && enginePct >= windPct) {
      return 'Engine & Drivetrain';
    }
    return 'Wind & Aero';
  }
}

class PsychoacousticMetrics {
  const PsychoacousticMetrics({
    required this.tonality,
    required this.sharpness,
    required this.impulsiveness,
  });

  static const PsychoacousticMetrics zero = PsychoacousticMetrics(
    tonality: 0.0,
    sharpness: 0.0,
    impulsiveness: 0.0,
  );

  /// 0.0..1.0 narrowband tonal-to-total ratio (catches EV whine / engine drone)
  final double tonality;

  /// Zwicker-inspired sharpness (~0.5 warm/mellow, ~1.0 neutral, >1.6 hissy/harsh)
  final double sharpness;

  /// Peak-to-mean sub-frame energy crest in dB (0..12 dB; higher = bumpier/harsher)
  final double impulsiveness;

  String get characterLabel {
    if (tonality >= 0.35) return 'Tonal whine / drone';
    if (sharpness >= 1.65) return 'Sharp / hissy';
    if (impulsiveness >= 5.5) return 'Impulsive / bumpy';
    return 'Smooth & balanced';
  }

  Map<String, dynamic> toJson() => {
        'tonality': tonality,
        'sharpness': sharpness,
        'impulsiveness': impulsiveness,
      };

  factory PsychoacousticMetrics.fromJson(Map<String, dynamic> json) =>
      PsychoacousticMetrics(
        tonality: (json['tonality'] as num?)?.toDouble() ?? 0.0,
        sharpness: (json['sharpness'] as num?)?.toDouble() ?? 0.0,
        impulsiveness: (json['impulsiveness'] as num?)?.toDouble() ?? 0.0,
      );
}

class AcousticSample {
  const AcousticSample({
    required this.timestamp,
    required this.dbA,
    required this.speedMph,
    required this.gForce,
    required this.accelState,
    required this.roadType,
    required this.breakdown,
    required this.voiceExcluded,
    required this.isWet,
    required this.acOn,
    this.psycho = PsychoacousticMetrics.zero,
  });

  final DateTime timestamp;
  final double dbA;
  final double speedMph;
  final double gForce;
  final AccelState accelState;
  final RoadType roadType;
  final FrequencyBreakdown breakdown;
  final bool voiceExcluded;
  final bool isWet;
  final bool acOn;
  final PsychoacousticMetrics psycho;
}

class RecordedBucket {
  const RecordedBucket({
    required this.sumDb,
    required this.count,
    required this.sumTire,
    required this.sumEngine,
    required this.sumWind,
    this.sumTonality = 0.0,
    this.sumSharpness = 0.0,
    this.sumImpulsiveness = 0.0,
  });

  final double sumDb;
  final int count;
  final double sumTire;
  final double sumEngine;
  final double sumWind;
  final double sumTonality;
  final double sumSharpness;
  final double sumImpulsiveness;

  double get avgDb => count > 0 ? sumDb / count : 60.0;
  double get avgTire => count > 0 ? sumTire / count : 0.45;
  double get avgEngine => count > 0 ? sumEngine / count : 0.30;
  double get avgWind => count > 0 ? sumWind / count : 0.25;
  double get avgTonality => count > 0 ? sumTonality / count : 0.0;
  double get avgSharpness => count > 0 ? sumSharpness / count : 0.0;
  double get avgImpulsiveness => count > 0 ? sumImpulsiveness / count : 0.0;

  RecordedBucket add(AcousticSample s) => RecordedBucket(
        sumDb: sumDb + s.dbA,
        count: count + 1,
        sumTire: sumTire + s.breakdown.tireRoadPct,
        sumEngine: sumEngine + s.breakdown.enginePct,
        sumWind: sumWind + s.breakdown.windPct,
        sumTonality: sumTonality + s.psycho.tonality,
        sumSharpness: sumSharpness + s.psycho.sharpness,
        sumImpulsiveness: sumImpulsiveness + s.psycho.impulsiveness,
      );

  RecordedBucket merge(RecordedBucket other) => RecordedBucket(
        sumDb: sumDb + other.sumDb,
        count: count + other.count,
        sumTire: sumTire + other.sumTire,
        sumEngine: sumEngine + other.sumEngine,
        sumWind: sumWind + other.sumWind,
        sumTonality: sumTonality + other.sumTonality,
        sumSharpness: sumSharpness + other.sumSharpness,
        sumImpulsiveness: sumImpulsiveness + other.sumImpulsiveness,
      );

  RecordedBucket? subtract(RecordedBucket other) {
    final nextCount = count - other.count;
    if (nextCount <= 0) return null;
    return RecordedBucket(
      sumDb: math.max(0.0, sumDb - other.sumDb),
      count: nextCount,
      sumTire: math.max(0.0, sumTire - other.sumTire),
      sumEngine: math.max(0.0, sumEngine - other.sumEngine),
      sumWind: math.max(0.0, sumWind - other.sumWind),
      sumTonality: math.max(0.0, sumTonality - other.sumTonality),
      sumSharpness: math.max(0.0, sumSharpness - other.sumSharpness),
      sumImpulsiveness: math.max(0.0, sumImpulsiveness - other.sumImpulsiveness),
    );
  }

  Map<String, dynamic> toJson() => {
        'sumDb': sumDb,
        'count': count,
        'sumTire': sumTire,
        'sumEngine': sumEngine,
        'sumWind': sumWind,
        'sumTonality': sumTonality,
        'sumSharpness': sumSharpness,
        'sumImpulsiveness': sumImpulsiveness,
      };

  factory RecordedBucket.fromJson(Map<String, dynamic> json) => RecordedBucket(
        sumDb: (json['sumDb'] as num).toDouble(),
        count: json['count'] as int,
        sumTire: (json['sumTire'] as num).toDouble(),
        sumEngine: (json['sumEngine'] as num).toDouble(),
        sumWind: (json['sumWind'] as num).toDouble(),
        sumTonality: (json['sumTonality'] as num?)?.toDouble() ?? 0.0,
        sumSharpness: (json['sumSharpness'] as num?)?.toDouble() ?? 0.0,
        sumImpulsiveness: (json['sumImpulsiveness'] as num?)?.toDouble() ?? 0.0,
      );
}

class DriveSessionRecord {
  const DriveSessionRecord({
    required this.id,
    required this.carId,
    required this.recordedAt,
    required this.durationSeconds,
    required this.avgDb,
    required this.voiceExcludedCount,
    required this.roads,
    required this.isWet,
    required this.acOn,
    this.bucketDeltas = const {},
    this.notes = '',
    this.avgPsycho,
  });

  final String id;
  final String carId;
  final DateTime recordedAt;
  final int durationSeconds;
  final double avgDb;
  final int voiceExcludedCount;
  final List<RoadType> roads;
  final bool isWet;
  final bool acOn;
  final Map<String, RecordedBucket> bucketDeltas;
  final String notes;
  final PsychoacousticMetrics? avgPsycho;

  DriveSessionRecord copyWith({
    String? notes,
  }) {
    return DriveSessionRecord(
      id: id,
      carId: carId,
      recordedAt: recordedAt,
      durationSeconds: durationSeconds,
      avgDb: avgDb,
      voiceExcludedCount: voiceExcludedCount,
      roads: roads,
      isWet: isWet,
      acOn: acOn,
      bucketDeltas: bucketDeltas,
      notes: notes ?? this.notes,
      avgPsycho: avgPsycho,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'carId': carId,
        'recordedAt': recordedAt.toIso8601String(),
        'durationSeconds': durationSeconds,
        'avgDb': avgDb,
        'voiceExcludedCount': voiceExcludedCount,
        'roads': roads.map((e) => e.name).toList(),
        'isWet': isWet,
        'acOn': acOn,
        'bucketDeltas': bucketDeltas.map((k, v) => MapEntry(k, v.toJson())),
        'notes': notes,
        if (avgPsycho != null) 'avgPsycho': avgPsycho!.toJson(),
      };

  factory DriveSessionRecord.fromJson(Map<String, dynamic> json) =>
      DriveSessionRecord(
        id: json['id'] as String,
        carId: json['carId'] as String,
        recordedAt: DateTime.parse(json['recordedAt'] as String),
        durationSeconds: json['durationSeconds'] as int,
        avgDb: (json['avgDb'] as num).toDouble(),
        voiceExcludedCount: json['voiceExcludedCount'] as int,
        roads: (json['roads'] as List<dynamic>)
            .map((e) => RoadType.values.byName(e as String))
            .toList(),
        isWet: json['isWet'] as bool? ?? false,
        acOn: json['acOn'] as bool? ?? false,
        bucketDeltas: (json['bucketDeltas'] as Map<String, dynamic>? ?? {})
            .map((k, v) => MapEntry(k, RecordedBucket.fromJson(v as Map<String, dynamic>))),
        notes: json['notes'] as String? ?? '',
        avgPsycho: json['avgPsycho'] != null
            ? PsychoacousticMetrics.fromJson(
                json['avgPsycho'] as Map<String, dynamic>,
              )
            : null,
      );
}

class CarProfile {
  const CarProfile({
    required this.id,
    required this.year,
    required this.makeModel,
    required this.shortName,
    required this.powertrain,
    required this.accentValue,
    required this.editorialNote,
    required this.idleDb,
    required this.city30Db,
    required this.highway70Db,
    required this.highway85Db,
    required this.lightAccelDelta,
    required this.hardAccelDelta,
    required this.roadSensitivity,
    required this.baseTireShare,
    required this.baseEngineShare,
    required this.baseWindShare,
    required this.recordedRoads,
    required this.sessionCount,
    this.recordedBuckets = const {},
  });

  final String id;
  final int year;
  final String makeModel;
  final String shortName;
  final String powertrain;
  final int accentValue;
  final String editorialNote;

  // Baseline calibration anchors
  final double idleDb;
  final double city30Db;
  final double highway70Db;
  final double highway85Db;
  final double lightAccelDelta;
  final double hardAccelDelta;
  final double roadSensitivity; // multiplier for rough/dirt roads
  final double baseTireShare;
  final double baseEngineShare;
  final double baseWindShare;

  final Set<RoadType> recordedRoads;
  final int sessionCount;

  /// Real recorded buckets keyed by "${road.name}_${speedBin}_${accel.name}"
  final Map<String, RecordedBucket> recordedBuckets;

  Color get accentColor => Color(accentValue);
  String get fullName => '$year $makeModel';
  bool get hasRecordedData => recordedBuckets.isNotEmpty;
  bool get isEv => powertrain.toUpperCase() == 'EV';
  bool get isHybrid => powertrain.toUpperCase() == 'HYBRID';
  String get powertrainNoiseLabel => isEv ? 'EV Motor' : 'Engine';

  static String bucketKey(RoadType road, double speedMph, AccelState accel) {
    final bin = (speedMph / 15.0).round() * 15;
    return '${road.name}_${bin}_${accel.name}';
  }

  /// Returns real recorded cabin dB(A) for the given road (null = all recorded roads),
  /// speed bin, and accel state — or null if no real data has been recorded.
  double? dbAt({
    RoadType? road,
    required double speedMph,
    AccelState accel = AccelState.cruise,
  }) {
    if (road == null) {
      double sumDb = 0.0;
      int totalCount = 0;
      for (final r in RoadType.values) {
        final b = recordedBuckets[bucketKey(r, speedMph, accel)];
        if (b != null && b.count >= 1) {
          sumDb += b.sumDb;
          totalCount += b.count;
        }
      }
      return totalCount > 0 ? sumDb / totalCount : null;
    }

    final bucket = recordedBuckets[bucketKey(road, speedMph, accel)];
    if (bucket != null && bucket.count >= 1) {
      return bucket.avgDb;
    }
    return null;
  }

  /// Returns real recorded 3-band spectral mix summing to 100%, or null if unrecorded.
  FrequencyBreakdown? breakdownAt({
    RoadType? road,
    required double speedMph,
    AccelState accel = AccelState.cruise,
  }) {
    double sumTire = 0.0;
    double sumEngine = 0.0;
    double sumWind = 0.0;
    int totalCount = 0;

    final roadsToCheck = road != null ? [road] : RoadType.values;
    for (final r in roadsToCheck) {
      final b = recordedBuckets[bucketKey(r, speedMph, accel)];
      if (b != null && b.count >= 1) {
        sumTire += b.sumTire;
        sumEngine += b.sumEngine;
        sumWind += b.sumWind;
        totalCount += b.count;
      }
    }
    if (totalCount == 0) return null;

    final total = sumTire + sumEngine + sumWind;
    if (total <= 0) return null;
    return FrequencyBreakdown(
      tireRoadPct: (sumTire / total) * 100.0,
      enginePct: (sumEngine / total) * 100.0,
      windPct: (sumWind / total) * 100.0,
    );
  }

  /// Returns recorded psychoacoustic comfort metrics for the given road/speed/accel,
  /// or null if unrecorded.
  PsychoacousticMetrics? psychoAt({
    RoadType? road,
    required double speedMph,
    AccelState accel = AccelState.cruise,
  }) {
    double sumTon = 0.0;
    double sumSharp = 0.0;
    double sumImp = 0.0;
    int totalCount = 0;

    final roadsToCheck = road != null ? [road] : RoadType.values;
    for (final r in roadsToCheck) {
      final b = recordedBuckets[bucketKey(r, speedMph, accel)];
      if (b != null && b.count >= 1) {
        sumTon += b.sumTonality;
        sumSharp += b.sumSharpness;
        sumImp += b.sumImpulsiveness;
        totalCount += b.count;
      }
    }
    if (totalCount == 0) return null;

    return PsychoacousticMetrics(
      tonality: sumTon / totalCount,
      sharpness: sumSharp / totalCount,
      impulsiveness: sumImp / totalCount,
    );
  }

  /// Weighted average dB(A) across all real recorded buckets (optionally filtered by road).
  double? overallAvgDb({RoadType? road}) {
    double sumDb = 0.0;
    int totalCount = 0;
    for (final entry in recordedBuckets.entries) {
      if (road != null && !entry.key.startsWith('${road.name}_')) continue;
      if (entry.value.count > 0) {
        sumDb += entry.value.sumDb;
        totalCount += entry.value.count;
      }
    }
    return totalCount > 0 ? sumDb / totalCount : null;
  }

  /// Sorted real recorded (speedMph, avgDb) points for plotting speed curves.
  List<(double, double)> recordedCurvePoints({
    RoadType? road,
    AccelState accel = AccelState.cruise,
  }) {
    final bySpeed = <int, (double sumDb, int count)>{};
    for (final entry in recordedBuckets.entries) {
      final parts = entry.key.split('_');
      if (parts.length != 3) continue;
      final roadName = parts[0];
      final speedBin = int.tryParse(parts[1]);
      final accelName = parts[2];
      if (speedBin == null || accelName != accel.name) continue;
      if (road != null && roadName != road.name) continue;
      if (entry.value.count <= 0) continue;

      final prev = bySpeed[speedBin];
      bySpeed[speedBin] = prev == null
          ? (entry.value.sumDb, entry.value.count)
          : (prev.$1 + entry.value.sumDb, prev.$2 + entry.value.count);
    }

    final sortedBins = bySpeed.keys.toList()..sort();
    return sortedBins
        .map((bin) => (bin.toDouble(), bySpeed[bin]!.$1 / bySpeed[bin]!.$2))
        .toList();
  }

  int? quietnessScore({RoadType? road}) {
    final repDb = overallAvgDb(road: road);
    if (repDb == null) return null;
    return SoundAnchor.quietnessIndex(repDb);
  }

  CarProfile copyWith({
    int? year,
    String? makeModel,
    String? shortName,
    String? powertrain,
    String? editorialNote,
    Set<RoadType>? recordedRoads,
    int? sessionCount,
    Map<String, RecordedBucket>? recordedBuckets,
  }) {
    return CarProfile(
      id: id,
      year: year ?? this.year,
      makeModel: makeModel ?? this.makeModel,
      shortName: shortName ?? this.shortName,
      powertrain: powertrain ?? this.powertrain,
      accentValue: accentValue,
      editorialNote: editorialNote ?? this.editorialNote,
      idleDb: idleDb,
      city30Db: city30Db,
      highway70Db: highway70Db,
      highway85Db: highway85Db,
      lightAccelDelta: lightAccelDelta,
      hardAccelDelta: hardAccelDelta,
      roadSensitivity: roadSensitivity,
      baseTireShare: baseTireShare,
      baseEngineShare: baseEngineShare,
      baseWindShare: baseWindShare,
      recordedRoads: recordedRoads ?? this.recordedRoads,
      sessionCount: sessionCount ?? this.sessionCount,
      recordedBuckets: recordedBuckets ?? this.recordedBuckets,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'year': year,
        'makeModel': makeModel,
        'shortName': shortName,
        'powertrain': powertrain,
        'accentValue': accentValue,
        'editorialNote': editorialNote,
        'idleDb': idleDb,
        'city30Db': city30Db,
        'highway70Db': highway70Db,
        'highway85Db': highway85Db,
        'lightAccelDelta': lightAccelDelta,
        'hardAccelDelta': hardAccelDelta,
        'roadSensitivity': roadSensitivity,
        'baseTireShare': baseTireShare,
        'baseEngineShare': baseEngineShare,
        'baseWindShare': baseWindShare,
        'recordedRoads': recordedRoads.map((e) => e.name).toList(),
        'sessionCount': sessionCount,
        'recordedBuckets': recordedBuckets.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory CarProfile.fromJson(Map<String, dynamic> json) => CarProfile(
        id: json['id'] as String,
        year: json['year'] as int,
        makeModel: json['makeModel'] as String,
        shortName: json['shortName'] as String,
        powertrain: json['powertrain'] as String,
        accentValue: json['accentValue'] as int,
        editorialNote: json['editorialNote'] as String,
        idleDb: (json['idleDb'] as num).toDouble(),
        city30Db: (json['city30Db'] as num).toDouble(),
        highway70Db: (json['highway70Db'] as num).toDouble(),
        highway85Db: (json['highway85Db'] as num).toDouble(),
        lightAccelDelta: (json['lightAccelDelta'] as num).toDouble(),
        hardAccelDelta: (json['hardAccelDelta'] as num).toDouble(),
        roadSensitivity: (json['roadSensitivity'] as num).toDouble(),
        baseTireShare: (json['baseTireShare'] as num).toDouble(),
        baseEngineShare: (json['baseEngineShare'] as num).toDouble(),
        baseWindShare: (json['baseWindShare'] as num).toDouble(),
        recordedRoads: (json['recordedRoads'] as List<dynamic>)
            .map((e) => RoadType.values.byName(e as String))
            .toSet(),
        sessionCount: json['sessionCount'] as int,
        recordedBuckets: (json['recordedBuckets'] as Map<String, dynamic>? ?? {})
            .map((k, v) => MapEntry(k, RecordedBucket.fromJson(v as Map<String, dynamic>))),
      );
}
