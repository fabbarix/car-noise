import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/car_profile.dart';
import '../state/still_store.dart';
import 'drive_sensor_service.dart';

/// Bridges live telemetry from Flutter's [StillStore] and [DriveSensorController]
/// to the native Android Auto CarAppService (`net.wedjaa.car_noise/android_auto`),
/// and dispatches head-unit button presses back to Flutter.
class AndroidAutoBridge {
  AndroidAutoBridge({
    required this.store,
    required this.controller,
  });

  static const MethodChannel _channel =
      MethodChannel('net.wedjaa.car_noise/android_auto');

  final StillStore store;
  final DriveSensorController controller;

  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    store.addListener(_pushState);
    controller.addListener(_pushState);
    _channel.setMethodCallHandler(_handleNativeCall);
    _pushState();
  }

  void dispose() {
    if (!_attached) return;
    _attached = false;
    store.removeListener(_pushState);
    controller.removeListener(_pushState);
    _channel.setMethodCallHandler(null);
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method != 'autoCommand') return null;
    final args = call.arguments as Map<dynamic, dynamic>?;
    final command = args?['command'] as String?;
    final arg = args?['arg'] as String?;

    switch (command) {
      case 'toggleRecordPause':
        final car = store.activeDriveCar;
        if (car == null) return null;
        if (!controller.isRecording) {
          await controller.start(
            car,
            calibrationDb: store.micCalibrationDb,
            averagingWindowSeconds: store.averagingWindowSeconds,
          );
        } else if (controller.isEffectivelyPaused) {
          await controller.resume();
        } else {
          await controller.pause();
        }
        await _pushState();
        break;
      case 'saveDrive':
        final car = store.activeDriveCar;
        if (car == null || !controller.isRecording) return null;
        final duration = controller.elapsedSeconds;
        final isWet = controller.isWet;
        final acOn = controller.acOn;
        final samples = controller.stop();
        if (samples.isNotEmpty) {
          await store.saveDriveSession(
            carId: car.id,
            samples: samples,
            durationSeconds: duration,
            isWet: isWet,
            acOn: acOn,
          );
        }
        await _pushState();
        break;
      case 'selectCar':
        if (arg != null && !controller.isRecording) {
          store.setActiveDriveCar(arg);
          final next = store.activeDriveCar;
          if (next != null) {
            controller.syncCar(
              next,
              calibrationDb: store.micCalibrationDb,
              averagingWindowSeconds: store.averagingWindowSeconds,
            );
          }
          await _pushState();
        }
        break;
      case 'toggleAutoRoad':
        controller.toggleAutoRoadTagging();
        await _pushState();
        break;
    }
    return null;
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _pushState() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!store.isLoaded) return;
    final activeCar = store.activeDriveCar;
    final unit = store.speedUnit;
    final speedVal = unit.convertFromMph(controller.currentSpeedMph).round();
    final b = controller.breakdown;
    final p = controller.psycho;

    final carItems = store.cars.map((car) {
      final hwy = car.dbAt(road: RoadType.highway, speedMph: 70);
      final q = car.quietnessScore();
      final psycho = car.psychoAt(road: RoadType.highway, speedMph: 70);
      final parts = <String>[
        hwy != null ? 'HWY 70: ${hwy.toStringAsFixed(1)} dB' : 'No highway data',
        if (q != null) 'IDX $q',
        if (psycho != null) 'Ton ${(psycho.tonality * 100).round()}%',
        if (psycho != null) 'Harsh ${psycho.impulsiveness.toStringAsFixed(1)} dB',
      ];
      return {
        'id': car.id,
        'fullName': car.fullName,
        'shortName': car.shortName,
        'subtitle': parts.join(' · '),
        'isActive': car.id == activeCar?.id,
      };
    }).toList();

    final payload = <String, dynamic>{
      'activeCarId': activeCar?.id,
      'activeCarName': activeCar?.shortName ?? 'No Vehicle',
      'isEv': activeCar?.isEv ?? false,
      'isRecording': controller.isRecording,
      'isPaused': controller.isPaused,
      'audioInterrupted': controller.audioInterrupted,
      'statusMessage': controller.statusMessage,
      'hasReading': controller.hasReading,
      'currentDb': controller.currentDb,
      'quietnessIndex': SoundAnchor.quietnessIndex(controller.currentDb),
      'speedDisplay': '$speedVal ${unit.label}',
      'accelLabel': controller.accelState.label,
      'roadLabel': controller.roadType.label,
      'autoRoad': controller.autoRoadTagging,
      'isWet': controller.isWet,
      'autoWet': controller.autoWetDetection,
      'tirePct': b.tireRoadPct.round(),
      'enginePct': b.enginePct.round(),
      'windPct': b.windPct.round(),
      'tonalityPct': (p.tonality * 100).round(),
      'sharpness': p.sharpness,
      'harshnessDb': p.impulsiveness,
      'soundCharacter':
          controller.hasReading ? p.characterLabel : 'Standby',
      'voiceDetected': controller.voiceDetected,
      'voiceSubtracted': controller.voiceSubtracted,
      'elapsedFormatted': _formatDuration(controller.elapsedSeconds),
      'averagingSeconds': controller.averagingWindowSeconds,
      'cars': carItems,
    };

    try {
      await _channel.invokeMethod<void>('updateState', payload);
    } on MissingPluginException {
      // Safe no-op in tests or non-Android environments
    } catch (_) {
      // Never disrupt live acoustic capture if head-unit channel is detached
    }
  }
}
