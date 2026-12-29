import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:still_app/main.dart';
import 'package:still_app/models/car_profile.dart';
import 'package:still_app/screens/session_detail_screen.dart';
import 'package:still_app/services/acoustic_dsp.dart';
import 'package:still_app/services/drive_sensor_service.dart';
import 'package:still_app/services/silero_vad_service.dart';
import 'package:still_app/state/still_store.dart';
import 'package:still_app/theme/still_theme.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AcousticDsp', () {
    test('produces valid dB(A) and 3-band percentages summing to 100%', () {
      final dsp = AcousticDsp();
      final bytes = Uint8List(512);
      final bd = ByteData.sublistView(bytes);
      // Generate a 1000 Hz sine wave at moderate amplitude
      for (int i = 0; i < 256; i++) {
        final sample = (math.sin(2 * math.pi * 1000 * i / 16000) * 6000).round();
        bd.setInt16(i * 2, sample, Endian.little);
      }

      final res = dsp.analyzePcm16(bytes);
      // 1 kHz sine of amplitude 6000/32768 has RMS = -17.76 dBFS -> ~80.2 dB(A) with +98 offset
      expect(res.dbA, closeTo(80.2, 1.5));

      final sum = res.breakdown.tireRoadPct +
          res.breakdown.enginePct +
          res.breakdown.windPct;
      expect(sum, closeTo(100.0, 0.5));
      // 1 kHz sits in the Mid (250–2000 Hz) band
      expect(res.breakdown.enginePct, greaterThan(res.breakdown.tireRoadPct));
    });

    test('integrates PCM16 chunks over configurable 1s and 3s windows', () {
      final dsp = AcousticDsp();
      // Build 1 second of 16 kHz mono 16-bit PCM (16000 samples = 32000 bytes)
      final oneSecBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bd = ByteData.sublistView(oneSecBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final sample = (math.sin(2 * math.pi * 120 * i / AcousticDsp.sampleRate) * 4000).round();
        bd.setInt16(i * 2, sample, Endian.little);
      }

      // 1-second window should emit 1 averaged result
      final res1s = dsp.addPcm16Chunk(oneSecBytes, windowSeconds: 1);
      expect(res1s.length, 1);
      expect(res1s.first.breakdown.tireRoadPct, greaterThan(res1s.first.breakdown.windPct));

      // 3-second window should emit nothing after 2s, then 1 result after 3s
      dsp.reset();
      expect(dsp.addPcm16Chunk(oneSecBytes, windowSeconds: 3), isEmpty);
      expect(dsp.addPcm16Chunk(oneSecBytes, windowSeconds: 3), isEmpty);
      final res3s = dsp.addPcm16Chunk(oneSecBytes, windowSeconds: 3);
      expect(res3s.length, 1);
      final sum = res3s.first.breakdown.tireRoadPct +
          res3s.first.breakdown.enginePct +
          res3s.first.breakdown.windPct;
      expect(sum, closeTo(100.0, 0.5));
    });

    test('SileroVadService state machine rejects brief road spikes and gates sustained speech', () {
      final vad = SileroVadService();
      // Brief 2-frame spike (e.g. pothole thump) must NOT trigger speech
      expect(vad.evaluateProbabilityForTest(0.85), isFalse);
      expect(vad.evaluateProbabilityForTest(0.80), isFalse);
      expect(vad.evaluateProbabilityForTest(0.10), isFalse);

      // 3 consecutive frames >= 0.65 confirm speech
      expect(vad.evaluateProbabilityForTest(0.72), isFalse);
      expect(vad.evaluateProbabilityForTest(0.78), isFalse);
      expect(vad.evaluateProbabilityForTest(0.81), isTrue);

      // Holds across brief pause (< 10 frames below 0.45), then releases
      for (int i = 0; i < SileroVadService.redemptionFrames - 1; i++) {
        expect(vad.evaluateProbabilityForTest(0.10), isTrue);
      }
      expect(vad.evaluateProbabilityForTest(0.10), isFalse);
    });

    test('subtracts masked speech bins while preserving cabin noise measurement', () {
      final dsp = AcousticDsp();
      // Mix 120 Hz cabin road rumble + loud 1000 Hz simulated voice tone
      final oneSecBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bd = ByteData.sublistView(oneSecBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final road = math.sin(2 * math.pi * 120 * i / AcousticDsp.sampleRate) * 2000;
        final voice = math.sin(2 * math.pi * 1000 * i / AcousticDsp.sampleRate) * 8000;
        bd.setInt16(i * 2, (road + voice).round(), Endian.little);
      }

      // Without subtraction: loud 1 kHz dominates
      final rawRes = dsp.addPcm16Chunk(oneSecBytes, windowSeconds: 1, voiceOverride: false);
      expect(rawRes.length, 1);

      // With DTLN-style mask flagging 800-1200 Hz (bins 25..39 of 257) as 95% speech
      final mask = Float32List(257);
      for (int b = 25; b <= 39; b++) {
        mask[b] = 0.95;
      }
      dsp.reset();
      final subRes = dsp.addPcm16Chunk(
        oneSecBytes,
        windowSeconds: 1,
        voiceOverride: true,
        speechMask257: mask,
      );
      expect(subRes.length, 1);
      expect(subRes.first.voiceSubtracted, isTrue);
      expect(subRes.first.isVoiceDetected, isFalse); // Measurement continues!
      expect(subRes.first.dbA, lessThan(rawRes.first.dbA - 10.0));
      expect(subRes.first.breakdown.tireRoadPct, greaterThan(rawRes.first.breakdown.tireRoadPct));
    });

    test('computes psychoacoustic tonality, sharpness, impulsiveness, and speed conditioning', () {
      final dsp = AcousticDsp();
      // 1) Pure 1 kHz tone should have high tonality and low impulsiveness
      final steadyTone = Uint8List(AcousticDsp.sampleRate * 2);
      final bdSteady = ByteData.sublistView(steadyTone);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final s = (math.sin(2 * math.pi * 1000 * i / AcousticDsp.sampleRate) * 4000).round();
        bdSteady.setInt16(i * 2, s, Endian.little);
      }
      final steadyRes = dsp.addPcm16Chunk(
        steadyTone,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 0.0,
      );
      expect(steadyRes.length, 1);
      expect(steadyRes.first.psycho.tonality, greaterThan(0.5));
      expect(steadyRes.first.psycho.impulsiveness, lessThan(2.0));

      // 2) Add a short 20 ms loud impact spike -> impulsiveness jumps sharply
      final bumpy = Uint8List.fromList(steadyTone);
      final bdBumpy = ByteData.sublistView(bumpy);
      for (int i = 4000; i < 4320; i++) {
        final s = (math.sin(2 * math.pi * 300 * i / AcousticDsp.sampleRate) * 28000).round();
        bdBumpy.setInt16(i * 2, s, Endian.little);
      }
      dsp.reset();
      final bumpyRes = dsp.addPcm16Chunk(
        bumpy,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
      );
      expect(bumpyRes.first.psycho.impulsiveness, greaterThan(steadyRes.first.psycho.impulsiveness + 3.0));

      // 3) High-frequency 4 kHz signal has higher sharpness than 200 Hz signal
      final lowBytes = Uint8List(512);
      final highBytes = Uint8List(512);
      final bdLow = ByteData.sublistView(lowBytes);
      final bdHigh = ByteData.sublistView(highBytes);
      for (int i = 0; i < 256; i++) {
        bdLow.setInt16(i * 2, (math.sin(2 * math.pi * 200 * i / 16000) * 5000).round(), Endian.little);
        bdHigh.setInt16(i * 2, (math.sin(2 * math.pi * 4000 * i / 16000) * 5000).round(), Endian.little);
      }
      expect(
        dsp.analyzePcm16(highBytes).psycho.sharpness,
        greaterThan(dsp.analyzePcm16(lowBytes).psycho.sharpness),
      );
    });

    test('detects wet-road high-frequency broadband spray at speed and returns 0.0 at 0 mph', () {
      final dsp = AcousticDsp();
      final rng = math.Random(42);

      // 1) Broadband high-frequency hiss (white noise) at 45 mph -> high wetRoadConfidence
      final hissBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdHiss = ByteData.sublistView(hissBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final sample = ((rng.nextDouble() * 2.0 - 1.0) * 6000).round();
        bdHiss.setInt16(i * 2, sample, Endian.little);
      }

      final wetRes = dsp.addPcm16Chunk(
        hissBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
      );
      expect(wetRes.length, 1);
      expect(wetRes.first.wetRoadConfidence, greaterThanOrEqualTo(0.65));
      expect(wetRes.first.isWetRoadLikely, isTrue);

      // 2) Same hiss at 0 mph must return 0.0 wetRoadConfidence
      dsp.reset();
      final parkedRes = dsp.addPcm16Chunk(
        hissBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 0.0,
      );
      expect(parkedRes.length, 1);
      expect(parkedRes.first.wetRoadConfidence, 0.0);
      expect(parkedRes.first.isWetRoadLikely, isFalse);

      // 3) Low-frequency road rumble (120–400 Hz) at 45 mph -> much lower wetRoadConfidence
      final rumbleBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdRumble = ByteData.sublistView(rumbleBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final t = i / AcousticDsp.sampleRate;
        final s = (math.sin(2 * math.pi * 150 * t) * 3000 +
                math.sin(2 * math.pi * 260 * t) * 2500 +
                math.sin(2 * math.pi * 380 * t) * 2000)
            .round();
        bdRumble.setInt16(i * 2, s, Endian.little);
      }
      dsp.reset();
      final dryRes = dsp.addPcm16Chunk(
        rumbleBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
      );
      expect(dryRes.length, 1);
      expect(
        wetRes.first.wetRoadConfidence,
        greaterThan(dryRes.first.wetRoadConfidence),
      );
      expect(dryRes.first.isWetRoadLikely, isFalse);
    });

    test('assigns 0% tire at 0 mph idle and differentiates EV vs ICE powertrains', () {
      final dsp = AcousticDsp();
      final rng = math.Random(7);

      // 1) Low-frequency broadband + 80 Hz rumble at 0 mph (parked ICE): Tire must be 0%
      final idleBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdIdle = ByteData.sublistView(idleBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final t = i / AcousticDsp.sampleRate;
        final s = (math.sin(2 * math.pi * 80 * t) * 4000 +
                (rng.nextDouble() * 2 - 1) * 1500)
            .round();
        bdIdle.setInt16(i * 2, s, Endian.little);
      }
      final idleIce = dsp.addPcm16Chunk(
        idleBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 0.0,
        isEv: false,
      );
      expect(idleIce.length, 1);
      expect(idleIce.first.breakdown.tireRoadPct, equals(0.0));
      expect(idleIce.first.breakdown.enginePct, greaterThan(85.0));

      // 2) Same low-frequency broadband rumble at 45 mph: EV attributes less to Motor & more to Tire than ICE
      dsp.reset();
      final roadBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdRoad = ByteData.sublistView(roadBytes);
      double lp = 0.0;
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        // Simple low-pass filtered broadband noise (~200-400 Hz road rumble)
        lp = lp * 0.88 + (rng.nextDouble() * 2 - 1) * 8000 * 0.12;
        bdRoad.setInt16(i * 2, lp.round().clamp(-32000, 32000), Endian.little);
      }
      final movingIce = dsp.addPcm16Chunk(
        roadBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
        isEv: false,
      );
      dsp.reset();
      final movingEv = dsp.addPcm16Chunk(
        roadBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
        isEv: true,
      );
      expect(movingEv.first.breakdown.tireRoadPct,
          greaterThan(movingIce.first.breakdown.tireRoadPct));
      expect(movingEv.first.breakdown.enginePct,
          lessThan(movingIce.first.breakdown.enginePct));

      // 3) High-frequency tonal EV motor whine (2.5 kHz sine) at 45 mph -> EV detects Motor whine
      dsp.reset();
      final whineBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdWhine = ByteData.sublistView(whineBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        final t = i / AcousticDsp.sampleRate;
        final s = (math.sin(2 * math.pi * 2500 * t) * 5000).round();
        bdWhine.setInt16(i * 2, s, Endian.little);
      }
      final evWhine = dsp.addPcm16Chunk(
        whineBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 45.0,
        gForce: 0.2,
        isEv: true,
      );
      expect(evWhine.first.breakdown.enginePct, greaterThan(50.0));

      // 4) Broadband wind hiss at 70 mph -> Wind share is substantial (> 35%)
      dsp.reset();
      final windBytes = Uint8List(AcousticDsp.sampleRate * 2);
      final bdWind = ByteData.sublistView(windBytes);
      for (int i = 0; i < AcousticDsp.sampleRate; i++) {
        bdWind.setInt16(
            i * 2, ((rng.nextDouble() * 2 - 1) * 5000).round(), Endian.little);
      }
      final hwyWind = dsp.addPcm16Chunk(
        windBytes,
        windowSeconds: 1,
        voiceOverride: false,
        speedMph: 70.0,
        isEv: false,
      );
      expect(hwyWind.first.breakdown.windPct, greaterThan(35.0));
    });

    test('SoundAnchor computes linear Sones, loudness/energy ratios, harshness, and comfort score', () {
      expect(SoundAnchor.dbToSones(40.0), closeTo(1.0, 0.01));
      expect(SoundAnchor.dbToSones(60.0), closeTo(4.0, 0.01));
      expect(SoundAnchor.dbToSones(70.0), closeTo(8.0, 0.01));
      expect(SoundAnchor.loudnessRatio(10.0), closeTo(2.0, 0.01));
      expect(SoundAnchor.loudnessRatio(5.0), closeTo(1.414, 0.01));
      expect(SoundAnchor.energyRatio(5.0), closeTo(3.162, 0.01));

      const smooth = PsychoacousticMetrics(tonality: 0.05, sharpness: 0.7, impulsiveness: 1.0);
      const harsh = PsychoacousticMetrics(tonality: 0.45, sharpness: 2.0, impulsiveness: 7.0);
      expect(SoundAnchor.harshnessScore(harsh), greaterThan(SoundAnchor.harshnessScore(smooth) + 40.0));
      expect(
        SoundAnchor.comfortScore(dbA: 62.0, psycho: smooth),
        greaterThan(SoundAnchor.comfortScore(dbA: 62.0, psycho: harsh)),
      );
      expect(SoundAnchor.comfortQuadrantLabel(4.0, 20.0), 'Library-Calm');
      expect(SoundAnchor.comfortQuadrantLabel(9.0, 70.0), 'Fatiguing');
    });
  });

  group('DriveSensorController auto road & wet tagging', () {
    test('classifyRoadFromSpeedHistory classifies city, countryside, highway with hysteresis', () {
      final ctrl = DriveSensorController();
      addTearDown(ctrl.dispose);

      // Highway >= 54 mph
      expect(
        ctrl.classifyRoadFromSpeedHistory(
          [55, 58, 60, 62, 65, 64, 60, 58],
          RoadType.city,
        ),
        RoadType.highway,
      );

      // Countryside 36..53 mph
      expect(
        ctrl.classifyRoadFromSpeedHistory(
          [40, 42, 44, 45, 43, 41, 44, 46],
          RoadType.highway,
        ),
        RoadType.countryside,
      );

      // City <= 33 mph
      expect(
        ctrl.classifyRoadFromSpeedHistory(
          [18, 22, 25, 10, 0, 15, 28, 24],
          RoadType.countryside,
        ),
        RoadType.city,
      );

      // Hysteresis band 33..36 mph retains current road type
      expect(
        ctrl.classifyRoadFromSpeedHistory([34.5, 34.5, 34.5], RoadType.city),
        RoadType.city,
      );
      expect(
        ctrl.classifyRoadFromSpeedHistory([34.5, 34.5, 34.5], RoadType.countryside),
        RoadType.countryside,
      );

      // Hysteresis band 53..54 mph retains current road type
      expect(
        ctrl.classifyRoadFromSpeedHistory([53.5, 53.5, 53.5], RoadType.countryside),
        RoadType.countryside,
      );
      expect(
        ctrl.classifyRoadFromSpeedHistory([53.5, 53.5, 53.5], RoadType.highway),
        RoadType.highway,
      );
    });

    test('manual setRoadType disables autoRoadTagging and toggleWet disables autoWetDetection', () {
      final ctrl = DriveSensorController();
      addTearDown(ctrl.dispose);

      expect(ctrl.autoRoadTagging, isTrue);
      expect(ctrl.autoWetDetection, isTrue);

      ctrl.setRoadType(RoadType.dirt);
      expect(ctrl.roadType, RoadType.dirt);
      expect(ctrl.autoRoadTagging, isFalse);

      ctrl.toggleAutoRoadTagging();
      expect(ctrl.autoRoadTagging, isTrue);

      ctrl.toggleWet();
      expect(ctrl.isWet, isTrue);
      expect(ctrl.autoWetDetection, isFalse);
    });
  });

  group('StillStore & CarProfile', () {
    test('starts empty, enforces 2 to 4 cars for comparison, and removes cars', () async {
      final store = StillStore();
      await store.load();
      expect(store.cars, isEmpty);
      expect(store.activeDriveCar, isNull);

      final c1 = await store.addCar(year: 2024, makeModel: 'Lexus ES 300h', powertrain: 'Hybrid');
      await store.addCar(year: 2024, makeModel: 'Tesla Model 3', powertrain: 'EV');
      await store.addCar(year: 2024, makeModel: 'Mazda CX-5', powertrain: 'Turbo');
      await store.addCar(year: 2024, makeModel: 'Honda Civic', powertrain: 'ICE');
      expect(store.compareCarIds.length, 4);

      // Removing down to 2 is allowed
      expect(store.toggleCompareCar(store.compareCarIds.last), isNull);
      expect(store.toggleCompareCar(store.compareCarIds.last), isNull);
      expect(store.compareCarIds.length, 2);

      // Removing below 2 is blocked
      expect(store.toggleCompareCar(store.compareCarIds.last), isNotNull);
      expect(store.compareCarIds.length, 2);

      // Removing a car from garage updates store cleanly
      await store.removeCar(c1.id);
      expect(store.cars.length, 3);
      expect(store.cars.any((c) => c.id == c1.id), isFalse);
    });

    test('saves drive session and excludes voice samples from cabin average', () async {
      final store = StillStore();
      await store.load();
      final car = await store.addCar(
        year: 2025,
        makeModel: 'BMW i4',
        powertrain: 'EV',
      );
      final beforeSessions = car.sessionCount;

      final samples = <AcousticSample>[
        for (int i = 0; i < 6; i++)
          AcousticSample(
            timestamp: DateTime.now(),
            dbA: 62.0,
            speedMph: 60.0,
            gForce: 0.02,
            accelState: AccelState.cruise,
            roadType: RoadType.highway,
            breakdown: const FrequencyBreakdown(
              tireRoadPct: 45,
              enginePct: 25,
              windPct: 30,
            ),
            voiceExcluded: false,
            isWet: false,
            acOn: false,
          ),
        // Loud spoken voice spike that must be excluded
        AcousticSample(
          timestamp: DateTime.now(),
          dbA: 88.0,
          speedMph: 60.0,
          gForce: 0.02,
          accelState: AccelState.cruise,
          roadType: RoadType.highway,
          breakdown: const FrequencyBreakdown(
            tireRoadPct: 10,
            enginePct: 80,
            windPct: 10,
          ),
          voiceExcluded: true,
          isWet: false,
          acOn: false,
        ),
      ];

      await store.saveDriveSession(
        carId: car.id,
        samples: samples,
        durationSeconds: 30,
        isWet: false,
        acOn: false,
      );

      final updated = store.cars.firstWhere((c) => c.id == car.id);
      expect(updated.sessionCount, beforeSessions + 1);
      expect(store.sessions.first.avgDb, closeTo(62.0, 0.01));
      expect(store.sessions.first.voiceExcludedCount, 1);

      // Erasing collected data keeps the car but wipes its sessions & buckets
      await store.clearCarData(car.id);
      final cleared = store.cars.firstWhere((c) => c.id == car.id);
      expect(cleared.sessionCount, 0);
      expect(cleared.recordedRoads, isEmpty);
      expect(cleared.recordedBuckets, isEmpty);
      expect(store.sessions, isEmpty);
    });

    test('new car has no mock data and deleteSession accurately subtracts samples', () async {
      final store = StillStore();
      await store.load();
      final car = await store.addCar(
        year: 2025,
        makeModel: 'Rivian R1S',
        powertrain: 'EV',
      );
      expect(car.hasRecordedData, isFalse);
      expect(car.dbAt(road: RoadType.highway, speedMph: 70), isNull);
      expect(car.breakdownAt(road: RoadType.highway, speedMph: 70), isNull);
      expect(car.quietnessScore(), isNull);

      // Save session 1 at 60 mph highway = 60 dB
      await store.saveDriveSession(
        carId: car.id,
        samples: [
          AcousticSample(
            timestamp: DateTime.now(),
            dbA: 60.0,
            speedMph: 60.0,
            gForce: 0.02,
            accelState: AccelState.cruise,
            roadType: RoadType.highway,
            breakdown: const FrequencyBreakdown(tireRoadPct: 50, enginePct: 10, windPct: 40),
            voiceExcluded: false,
            isWet: false,
            acOn: false,
          ),
        ],
        durationSeconds: 10,
        isWet: false,
        acOn: false,
      );
      final sess1Id = store.sessions.first.id;

      // Save session 2 at 60 mph highway = 70 dB (combined avg = 65 dB)
      await store.saveDriveSession(
        carId: car.id,
        samples: [
          AcousticSample(
            timestamp: DateTime.now(),
            dbA: 70.0,
            speedMph: 60.0,
            gForce: 0.02,
            accelState: AccelState.cruise,
            roadType: RoadType.highway,
            breakdown: const FrequencyBreakdown(tireRoadPct: 30, enginePct: 30, windPct: 40),
            voiceExcluded: false,
            isWet: false,
            acOn: false,
          ),
        ],
        durationSeconds: 10,
        isWet: false,
        acOn: false,
      );
      final sess2Id = store.sessions.first.id;

      var updated = store.cars.firstWhere((c) => c.id == car.id);
      expect(updated.sessionCount, 2);
      expect(updated.dbAt(road: RoadType.highway, speedMph: 60), closeTo(65.0, 0.01));

      // Delete session 2 -> should revert cleanly to session 1's 60 dB
      await store.deleteSession(sess2Id);
      updated = store.cars.firstWhere((c) => c.id == car.id);
      expect(updated.sessionCount, 1);
      expect(updated.dbAt(road: RoadType.highway, speedMph: 60), closeTo(60.0, 0.01));

      // Delete session 1 -> back to no data
      await store.deleteSession(sess1Id);
      updated = store.cars.firstWhere((c) => c.id == car.id);
      expect(updated.sessionCount, 0);
      expect(updated.hasRecordedData, isFalse);
      expect(updated.dbAt(road: RoadType.highway, speedMph: 60), isNull);
    });

    test('persists averaging window selection (1s, 3s, 5s)', () async {
      final store = StillStore();
      await store.load();
      expect(store.averagingWindowSeconds, 1);
      store.setAveragingWindowSeconds(3);
      expect(store.averagingWindowSeconds, 3);
      store.setAveragingWindowSeconds(5);
      expect(store.averagingWindowSeconds, 5);
      // Invalid values are ignored
      store.setAveragingWindowSeconds(99);
      expect(store.averagingWindowSeconds, 5);
    });

    test('saveDriveSession stores avgPsycho and updateSessionNotes persists notes', () async {
      final store = StillStore();
      await store.load();
      final car = await store.addCar(
        year: 2025,
        makeModel: 'Lucid Air',
        powertrain: 'EV',
      );

      await store.saveDriveSession(
        carId: car.id,
        samples: [
          AcousticSample(
            timestamp: DateTime(2025, 3, 15, 14, 30),
            dbA: 58.0,
            speedMph: 60.0,
            gForce: 0.01,
            accelState: AccelState.cruise,
            roadType: RoadType.highway,
            breakdown: const FrequencyBreakdown(
              tireRoadPct: 50,
              enginePct: 20,
              windPct: 30,
            ),
            voiceExcluded: false,
            isWet: false,
            acOn: true,
            psycho: const PsychoacousticMetrics(
              tonality: 0.20,
              sharpness: 1.00,
              impulsiveness: 2.0,
            ),
          ),
          AcousticSample(
            timestamp: DateTime(2025, 3, 15, 14, 31),
            dbA: 62.0,
            speedMph: 60.0,
            gForce: 0.01,
            accelState: AccelState.cruise,
            roadType: RoadType.highway,
            breakdown: const FrequencyBreakdown(
              tireRoadPct: 40,
              enginePct: 30,
              windPct: 30,
            ),
            voiceExcluded: false,
            isWet: false,
            acOn: true,
            psycho: const PsychoacousticMetrics(
              tonality: 0.40,
              sharpness: 1.40,
              impulsiveness: 4.0,
            ),
          ),
        ],
        durationSeconds: 125,
        isWet: false,
        acOn: true,
      );

      final sess = store.sessions.first;
      expect(sess.avgPsycho, isNotNull);
      expect(sess.avgPsycho!.tonality, closeTo(0.30, 0.001));
      expect(sess.avgPsycho!.sharpness, closeTo(1.20, 0.001));
      expect(sess.avgPsycho!.impulsiveness, closeTo(3.0, 0.001));
      expect(sess.notes, isEmpty);

      await store.updateSessionNotes(sess.id, 'Michelin Pilot Sport EV on smooth asphalt');
      expect(
        store.sessions.first.notes,
        'Michelin Pilot Sport EV on smooth asphalt',
      );

      // Verify persistence across a fresh StillStore load
      final reloaded = StillStore();
      await reloaded.load();
      expect(reloaded.sessions.length, 1);
      expect(
        reloaded.sessions.first.notes,
        'Michelin Pilot Sport EV on smooth asphalt',
      );
      expect(reloaded.sessions.first.avgPsycho, isNotNull);
      expect(reloaded.sessions.first.avgPsycho!.tonality, closeTo(0.30, 0.001));

      // Verify backward-compatible DriveSessionRecord.fromJson without notes/avgPsycho
      final legacy = DriveSessionRecord.fromJson({
        'id': 'legacy-1',
        'carId': car.id,
        'recordedAt': DateTime(2025, 1, 1).toIso8601String(),
        'durationSeconds': 45,
        'avgDb': 61.5,
        'voiceExcludedCount': 0,
        'roads': ['city'],
        'isWet': false,
        'acOn': false,
      });
      expect(legacy.notes, '');
      expect(legacy.avgPsycho, isNull);
    });
  });

  testWidgets('SessionDetailScreen displays stats, bucket breakdown, and saves edited notes',
      (WidgetTester tester) async {
    final store = StillStore();
    await store.load();
    final car = await store.addCar(
      year: 2025,
      makeModel: 'BMW i4 eDrive40',
      powertrain: 'EV',
    );
    await store.saveDriveSession(
      carId: car.id,
      samples: [
        AcousticSample(
          timestamp: DateTime(2025, 4, 10, 9, 15),
          dbA: 63.4,
          speedMph: 60.0,
          gForce: 0.02,
          accelState: AccelState.cruise,
          roadType: RoadType.highway,
          breakdown: const FrequencyBreakdown(
            tireRoadPct: 50,
            enginePct: 20,
            windPct: 30,
          ),
          voiceExcluded: false,
          isWet: true,
          acOn: true,
          psycho: const PsychoacousticMetrics(
            tonality: 0.18,
            sharpness: 1.15,
            impulsiveness: 2.8,
          ),
        ),
        AcousticSample(
          timestamp: DateTime(2025, 4, 10, 9, 16),
          dbA: 82.0,
          speedMph: 60.0,
          gForce: 0.02,
          accelState: AccelState.cruise,
          roadType: RoadType.highway,
          breakdown: const FrequencyBreakdown(
            tireRoadPct: 10,
            enginePct: 80,
            windPct: 10,
          ),
          voiceExcluded: true,
          isWet: true,
          acOn: true,
        ),
      ],
      durationSeconds: 95,
      isWet: true,
      acOn: true,
    );
    final sessionId = store.sessions.first.id;

    await tester.pumpWidget(
      MaterialApp(
        theme: StillTheme.build(),
        home: SessionDetailScreen(store: store, sessionId: sessionId),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2025 BMW i4 eDrive40'), findsOneWidget);
    expect(find.text('63.4'), findsOneWidget);
    expect(find.text('01:35'), findsOneWidget);
    expect(find.text('Wet Road'), findsOneWidget);
    expect(find.text('AC On'), findsOneWidget);
    expect(find.text('1 speech muted'), findsOneWidget);

    // Sound Quality card
    expect(find.text('SOUND QUALITY'), findsOneWidget);
    expect(find.text('18%'), findsOneWidget);
    expect(find.text('1.15'), findsOneWidget);
    expect(find.text('2.8 dB'), findsOneWidget);

    // Speed & Road Breakdown card
    expect(find.text('SPEED & ROAD BREAKDOWN'), findsOneWidget);
    expect(find.text('Highway · 60 mph · Cruise'), findsOneWidget);
    expect(find.text('Tire 50% · Engine 20% · Wind 30%'), findsOneWidget);
    expect(find.text('63.4 dB'), findsOneWidget);
    expect(find.text('1 sample'), findsOneWidget);

    // Scroll to Test-Drive Notes card, enter text, and save
    await tester.scrollUntilVisible(
      find.text('Save Notes'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byType(TextField),
      'Wet concrete highway, AC fan speed 2',
    );
    await tester.tap(find.text('Save Notes'));
    await tester.pumpAndSettle();

    expect(find.text('Session notes saved.'), findsOneWidget);
    expect(
      store.sessions.first.notes,
      'Wet concrete highway, AC fan speed 2',
    );
  });

  testWidgets('Prompts to create first car on empty launch, then navigates tabs',
      (WidgetTester tester) async {
    await tester.pumpWidget(const StillApp());
    await tester.pumpAndSettle();

    expect(find.text('CAR NOISE'), findsOneWidget);
    // Create-car dialog appears automatically when garage is empty
    expect(find.text('ADD YOUR FIRST VEHICLE'), findsOneWidget);

    await tester.enterText(
      find.byType(EditableText).at(1),
      'Volvo EX30',
    );
    await tester.tap(find.text('Create Car Profile'));
    await tester.pumpAndSettle();

    expect(find.text('ROAD SURFACE (ONE-TAP)'), findsOneWidget);

    // Switch to Compare tab and verify all 4 sub-tabs
    await tester.tap(find.text('COMPARE'));
    await tester.pumpAndSettle();
    expect(find.text('PERCEIVED LOUDNESS RANKING'), findsOneWidget);

    await tester.tap(find.text('Comfort Map'));
    await tester.pumpAndSettle();
    expect(find.text('LOUDNESS VS. HARSHNESS MAP'), findsOneWidget);

    await tester.tap(find.text('Psycho'));
    await tester.pumpAndSettle();
    expect(find.text('PSYCHOACOUSTIC COMFORT SCORE'), findsOneWidget);

    await tester.tap(find.text('Mix'));
    await tester.pumpAndSettle();
    expect(find.text('ACCELERATION DELTA MATRIX'), findsOneWidget);

    // Switch to Garage tab and confirm created car is present
    await tester.tap(find.text('GARAGE'));
    await tester.pumpAndSettle();
    expect(find.text('LOCAL GARAGE'), findsOneWidget);
    expect(find.text('2025 Volvo EX30'), findsOneWidget);
  });
}
