import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/car_profile.dart';
import '../theme/still_theme.dart';

class StillStore extends ChangeNotifier {
  static const _kCarsKey = 'still_cars_v1';
  static const _kSessionsKey = 'still_sessions_v1';
  static const _kUnitKey = 'still_speed_unit_v1';
  static const _kCalibrationKey = 'still_mic_calibration_v1';
  static const _kAveragingWindowKey = 'still_avg_window_sec_v1';

  static const List<int> validAveragingWindows = [1, 3, 5];

  List<CarProfile> _cars = [];
  List<DriveSessionRecord> _sessions = [];
  SpeedUnit _speedUnit = SpeedUnit.mph;
  double _micCalibrationDb = 0.0;
  int _averagingWindowSeconds = 1;

  String? _activeDriveCarId;
  List<String> _compareCarIds = [];
  int _idCounter = 0;

  bool _loaded = false;

  List<CarProfile> get cars => List.unmodifiable(_cars);
  List<DriveSessionRecord> get sessions => List.unmodifiable(_sessions);
  SpeedUnit get speedUnit => _speedUnit;
  double get micCalibrationDb => _micCalibrationDb;
  int get averagingWindowSeconds => _averagingWindowSeconds;
  bool get isLoaded => _loaded;

  CarProfile? get activeDriveCar {
    if (_cars.isEmpty) return null;
    return _cars.firstWhere(
      (c) => c.id == _activeDriveCarId,
      orElse: () => _cars.first,
    );
  }

  List<String> get compareCarIds => List.unmodifiable(_compareCarIds);

  List<CarProfile> get compareCars => _compareCarIds
      .map((id) => _cars.where((c) => c.id == id).firstOrNull)
      .whereType<CarProfile>()
      .toList();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final carsJson = prefs.getString(_kCarsKey);
    if (carsJson != null) {
      try {
        final decoded = jsonDecode(carsJson) as List<dynamic>;
        _cars = decoded
            .map((e) => CarProfile.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _cars = [];
      }
    } else {
      _cars = [];
    }

    final sessionsJson = prefs.getString(_kSessionsKey);
    if (sessionsJson != null) {
      try {
        final decoded = jsonDecode(sessionsJson) as List<dynamic>;
        _sessions = decoded
            .map((e) => DriveSessionRecord.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _sessions = [];
      }
    }

    final unitName = prefs.getString(_kUnitKey);
    if (unitName != null) {
      _speedUnit = SpeedUnit.values.firstWhere(
        (u) => u.name == unitName,
        orElse: () => SpeedUnit.mph,
      );
    }

    _micCalibrationDb = prefs.getDouble(_kCalibrationKey) ?? 0.0;
    final savedWindow = prefs.getInt(_kAveragingWindowKey);
    if (savedWindow != null && validAveragingWindows.contains(savedWindow)) {
      _averagingWindowSeconds = savedWindow;
    }

    // Ensure valid selections
    if (_cars.isEmpty) {
      _activeDriveCarId = null;
      _compareCarIds = [];
    } else {
      if (!_cars.any((c) => c.id == _activeDriveCarId)) {
        _activeDriveCarId = _cars.first.id;
      }
      _compareCarIds =
          _compareCarIds.where((id) => _cars.any((c) => c.id == id)).toList();
      if (_compareCarIds.length < 2) {
        _compareCarIds = _cars.take(4).map((c) => c.id).toList();
      }
    }

    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kCarsKey,
      jsonEncode(_cars.map((c) => c.toJson()).toList()),
    );
    await prefs.setString(
      _kSessionsKey,
      jsonEncode(_sessions.map((s) => s.toJson()).toList()),
    );
    await prefs.setString(_kUnitKey, _speedUnit.name);
    await prefs.setDouble(_kCalibrationKey, _micCalibrationDb);
    await prefs.setInt(_kAveragingWindowKey, _averagingWindowSeconds);
  }

  void setActiveDriveCar(String carId) {
    if (_cars.any((c) => c.id == carId)) {
      _activeDriveCarId = carId;
      notifyListeners();
    }
  }

  void toggleSpeedUnit() {
    _speedUnit = _speedUnit == SpeedUnit.mph ? SpeedUnit.kmh : SpeedUnit.mph;
    notifyListeners();
    _persist();
  }

  void setSpeedUnit(SpeedUnit unit) {
    if (_speedUnit == unit) return;
    _speedUnit = unit;
    notifyListeners();
    _persist();
  }

  void setMicCalibrationDb(double offsetDb) {
    _micCalibrationDb = offsetDb.clamp(-12.0, 12.0);
    notifyListeners();
    _persist();
  }

  void setAveragingWindowSeconds(int seconds) {
    if (!validAveragingWindows.contains(seconds)) return;
    if (_averagingWindowSeconds == seconds) return;
    _averagingWindowSeconds = seconds;
    notifyListeners();
    _persist();
  }

  /// Toggles a car in Compare (enforcing 2 to 4 cars).
  /// Returns a brief status message if blocked (e.g. min 2 / max 4).
  String? toggleCompareCar(String carId) {
    if (_compareCarIds.contains(carId)) {
      if (_compareCarIds.length <= 2) {
        return 'Select at least 2 cars to compare.';
      }
      _compareCarIds = _compareCarIds.where((id) => id != carId).toList();
      notifyListeners();
      return null;
    } else {
      if (_compareCarIds.length >= 4) {
        return 'Compare up to 4 cars at a time.';
      }
      _compareCarIds = [..._compareCarIds, carId];
      notifyListeners();
      return null;
    }
  }

  Future<CarProfile> addCar({
    required int year,
    required String makeModel,
    required String powertrain,
    String? notes,
  }) async {
    final id = 'car-${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';
    final color = StillColors.carPalette[_cars.length % StillColors.carPalette.length];
    final shortName = makeModel.length > 18 ? makeModel.substring(0, 18) : makeModel;

    // Neutral baseline until real sessions populate buckets
    final isEv = powertrain == 'EV';
    final isHybrid = powertrain == 'Hybrid';

    final car = CarProfile(
      id: id,
      year: year,
      makeModel: makeModel.trim(),
      shortName: shortName.trim(),
      powertrain: powertrain,
      accentValue: color.toARGB32(),
      editorialNote: (notes == null || notes.trim().isEmpty)
          ? 'Custom profile — record highway, city, and rough roads to build full acoustic curves.'
          : notes.trim(),
      idleDb: isEv ? 39.5 : (isHybrid ? 42.0 : 44.5),
      city30Db: isEv ? 57.5 : 59.5,
      highway70Db: 66.5,
      highway85Db: 70.2,
      lightAccelDelta: isEv ? 0.5 : 1.7,
      hardAccelDelta: isEv ? 1.2 : 5.0,
      roadSensitivity: 1.0,
      baseTireShare: isEv ? 0.58 : 0.45,
      baseEngineShare: isEv ? 0.08 : 0.28,
      baseWindShare: 0.27,
      recordedRoads: const {},
      sessionCount: 0,
    );

    _cars = [car, ..._cars];
    _activeDriveCarId = car.id;
    if (_compareCarIds.length < 4 && !_compareCarIds.contains(car.id)) {
      _compareCarIds = [..._compareCarIds, car.id];
    }
    notifyListeners();
    await _persist();
    return car;
  }

  Future<void> removeCar(String carId) async {
    _cars = _cars.where((c) => c.id != carId).toList();
    _sessions = _sessions.where((s) => s.carId != carId).toList();
    _compareCarIds = _compareCarIds.where((id) => id != carId).toList();

    if (_cars.isEmpty) {
      _activeDriveCarId = null;
      _compareCarIds = [];
    } else {
      if (_activeDriveCarId == carId ||
          !_cars.any((c) => c.id == _activeDriveCarId)) {
        _activeDriveCarId = _cars.first.id;
      }
      if (_compareCarIds.length < 2) {
        _compareCarIds = _cars.take(4).map((c) => c.id).toList();
      }
    }

    notifyListeners();
    await _persist();
  }

  /// Erases all recorded acoustic data and sessions for a car while keeping the profile.
  Future<void> clearCarData(String carId) async {
    _sessions = _sessions.where((s) => s.carId != carId).toList();
    final idx = _cars.indexWhere((c) => c.id == carId);
    if (idx != -1) {
      _cars = List<CarProfile>.from(_cars);
      _cars[idx] = _cars[idx].copyWith(
        recordedRoads: const {},
        sessionCount: 0,
        recordedBuckets: const {},
      );
    }
    notifyListeners();
    await _persist();
  }

  Future<void> saveDriveSession({
    required String carId,
    required List<AcousticSample> samples,
    required int durationSeconds,
    required bool isWet,
    required bool acOn,
  }) async {
    final cleanSamples = samples.where((s) => !s.voiceExcluded).toList();
    if (cleanSamples.isEmpty) return;

    final avgDb =
        cleanSamples.fold<double>(0, (sum, s) => sum + s.dbA) / cleanSamples.length;
    final voiceExcludedCount = samples.where((s) => s.voiceExcluded).length;
    final roadsVisited = cleanSamples.map((s) => s.roadType).toSet();

    final record = DriveSessionRecord(
      id: 'sess-${DateTime.now().millisecondsSinceEpoch}',
      carId: carId,
      recordedAt: DateTime.now(),
      durationSeconds: durationSeconds,
      avgDb: avgDb,
      voiceExcludedCount: voiceExcludedCount,
      roads: roadsVisited.toList(),
      isWet: isWet,
      acOn: acOn,
    );

    _sessions = [record, ..._sessions];

    final idx = _cars.indexWhere((c) => c.id == carId);
    if (idx != -1) {
      final car = _cars[idx];
      final updatedBuckets = Map<String, RecordedBucket>.from(car.recordedBuckets);
      for (final s in cleanSamples) {
        final key = CarProfile.bucketKey(s.roadType, s.speedMph, s.accelState);
        final existing = updatedBuckets[key] ??
            const RecordedBucket(
              sumDb: 0,
              count: 0,
              sumTire: 0,
              sumEngine: 0,
              sumWind: 0,
            );
        updatedBuckets[key] = existing.add(s);
      }

      _cars = List<CarProfile>.from(_cars);
      _cars[idx] = car.copyWith(
        recordedRoads: {...car.recordedRoads, ...roadsVisited},
        sessionCount: car.sessionCount + 1,
        recordedBuckets: updatedBuckets,
      );
    }

    notifyListeners();
    await _persist();
  }

  String buildCsvForCar(CarProfile car, {RoadType? road}) {
    final buf = StringBuffer();
    buf.writeln('Car,Road,Speed_mph,Speed_kmh,Cruise_dBA,LightAccel_dBA,HardAccel_dBA,Tire_Pct,Engine_Pct,Wind_Pct');
    final roads = road != null ? [road] : RoadType.values;
    const speeds = [0.0, 30.0, 50.0, 70.0, 85.0];
    for (final r in roads) {
      for (final s in speeds) {
        final cruise = car.dbAt(road: r, speedMph: s, accel: AccelState.cruise);
        final light = car.dbAt(road: r, speedMph: s, accel: AccelState.lightAccel);
        final hard = car.dbAt(road: r, speedMph: s, accel: AccelState.hardAccel);
        final b = car.breakdownAt(road: r, speedMph: s, accel: AccelState.cruise);
        buf.writeln(
          '"${car.fullName}",${r.label},${s.toStringAsFixed(0)},${(s * 1.60934).toStringAsFixed(0)},'
          '${cruise.toStringAsFixed(1)},${light.toStringAsFixed(1)},${hard.toStringAsFixed(1)},'
          '${b.tireRoadPct.toStringAsFixed(0)},${b.enginePct.toStringAsFixed(0)},${b.windPct.toStringAsFixed(0)}',
        );
      }
    }
    return buf.toString();
  }

  String buildTextSummary(CarProfile car) {
    final q = car.quietnessScore();
    final city = car.dbAt(road: RoadType.city, speedMph: 30).toStringAsFixed(1);
    final hwy = car.dbAt(road: RoadType.highway, speedMph: 70).toStringAsFixed(1);
    final hardDelta = car.hardAccelDelta.toStringAsFixed(1);
    return 'Car Noise — ${car.fullName} (${car.powertrain})\n'
        'Quietness Index: $q / 100\n'
        'City 30 mph: $city dB(A) | Highway 70 mph: $hwy dB(A) | Hard Accel: +$hardDelta dB\n'
        'Roads logged: ${car.recordedRoads.length}/5 (${car.sessionCount} drives)\n'
        'Note: ${car.editorialNote}';
  }
}
