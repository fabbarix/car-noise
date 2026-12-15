import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:still_app/main.dart';
import 'package:still_app/models/car_profile.dart';
import 'package:still_app/services/acoustic_dsp.dart';
import 'package:still_app/state/still_store.dart';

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
      expect(res.dbA, greaterThan(55.0));
      expect(res.dbA, lessThan(95.0));

      final sum = res.breakdown.tireRoadPct +
          res.breakdown.enginePct +
          res.breakdown.windPct;
      expect(sum, closeTo(100.0, 0.5));
      // 1 kHz sits in the Mid (250–2000 Hz) band
      expect(res.breakdown.enginePct, greaterThan(res.breakdown.tireRoadPct));
    });
  });

  group('StillStore & CarProfile', () {
    test('enforces 2 to 4 cars for comparison', () async {
      final store = StillStore();
      await store.load();
      expect(store.compareCarIds.length, 4);

      // Removing down to 2 is allowed
      expect(store.toggleCompareCar(store.compareCarIds.last), isNull);
      expect(store.toggleCompareCar(store.compareCarIds.last), isNull);
      expect(store.compareCarIds.length, 2);

      // Removing below 2 is blocked
      expect(store.toggleCompareCar(store.compareCarIds.last), isNotNull);
      expect(store.compareCarIds.length, 2);
    });

    test('saves drive session and excludes voice samples from cabin average', () async {
      final store = StillStore();
      await store.load();
      final car = store.cars.first;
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
    });
  });

  testWidgets('STILL app renders Drive, Compare, and Garage tabs smoothly',
      (WidgetTester tester) async {
    await tester.pumpWidget(const StillApp());
    await tester.pumpAndSettle();

    expect(find.text('CAR NOISE'), findsOneWidget);
    expect(find.text('ROAD SURFACE (ONE-TAP)'), findsOneWidget);

    // Switch to Compare tab
    await tester.tap(find.text('COMPARE'));
    await tester.pumpAndSettle();
    expect(find.text('QUIETNESS INDEX LEADERBOARD'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('SPEED SLOPE CURVES'), findsOneWidget);

    // Switch to Garage tab
    await tester.tap(find.text('GARAGE'));
    await tester.pumpAndSettle();
    expect(find.text('LOCAL GARAGE'), findsOneWidget);
    expect(find.text('2024 Lexus ES 300h'), findsOneWidget);
  });
}
