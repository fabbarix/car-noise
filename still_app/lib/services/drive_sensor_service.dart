import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:record/record.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models/car_profile.dart';
import 'acoustic_dsp.dart';
import 'silero_vad_service.dart';
import 'voice_subtractor_service.dart';

class DriveSensorController extends ChangeNotifier {
  final AcousticDsp _dsp = AcousticDsp();
  final SileroVadService _vad = SileroVadService();
  final VoiceSubtractorService _voiceSubtractor = VoiceSubtractorService();
  final AudioRecorder _recorder = AudioRecorder();
  Future<void> _audioPipeline = Future<void>.value();

  bool _isRecording = false;
  bool _isPaused = false;
  bool _audioInterrupted = false;
  bool _nativeRecorderStopped = false;
  bool _expectingStop = false;
  String? _statusMessage;

  RoadType _roadType = RoadType.highway;
  bool _isWet = false;
  bool _acOn = false;
  bool _autoRoadTagging = true;
  bool _autoWetDetection = true;
  final List<double> _recentSpeedsMph = [];
  int _wetConsecutiveCount = 0;
  int _dryConsecutiveCount = 0;
  double _wetRoadConfidence = 0.0;

  // Live telemetry
  double _currentDb = 0.0;
  bool _hasReading = false;
  double _currentSpeedMph = 0.0;
  double _currentGForce = 0.0;
  AccelState _accelState = AccelState.idle;
  FrequencyBreakdown _breakdown = const FrequencyBreakdown(
    tireRoadPct: 0,
    enginePct: 0,
    windPct: 0,
  );
  PsychoacousticMetrics _psycho = PsychoacousticMetrics.zero;
  bool _voiceDetected = false;
  bool _voiceSubtracted = false;
  int _voiceSubtractedCount = 0;
  int _elapsedSeconds = 0;

  final List<AcousticSample> _sessionSamples = [];
  final List<AcousticSample> _ribbonHistory = [];

  Timer? _clockTimer;
  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<RecordState>? _recorderStateSub;
  StreamSubscription<Position>? _gpsSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;

  int _manualVoiceWindows = 0;
  double _calibrationDb = 0.0;
  int _averagingWindowSeconds = 1;
  String _powertrain = 'ICE';

  bool get isRecording => _isRecording;
  bool get isPaused => _isPaused;
  bool get audioInterrupted => _audioInterrupted;
  bool get isEffectivelyPaused => _isPaused || _audioInterrupted;
  String? get statusMessage => _statusMessage;
  String get powertrain => _powertrain;
  bool get isEv => _powertrain.toUpperCase() == 'EV';
  bool get isHybrid => _powertrain.toUpperCase() == 'HYBRID';
  RoadType get roadType => _roadType;
  bool get isWet => _isWet;
  bool get acOn => _acOn;
  bool get autoRoadTagging => _autoRoadTagging;
  bool get autoWetDetection => _autoWetDetection;
  double get wetRoadConfidence => _wetRoadConfidence;
  int get averagingWindowSeconds => _averagingWindowSeconds;

  double get currentDb => _currentDb;
  bool get hasReading => _hasReading;
  double get currentSpeedMph => _currentSpeedMph;
  double get currentGForce => _currentGForce;
  AccelState get accelState => _accelState;
  FrequencyBreakdown get breakdown => _breakdown;
  PsychoacousticMetrics get psycho => _psycho;
  bool get voiceDetected => _voiceDetected;
  bool get voiceSubtracted => _voiceSubtracted;
  int get voiceSubtractedCount => _voiceSubtractedCount;
  int get elapsedSeconds => _elapsedSeconds;

  List<AcousticSample> get sessionSamples => List.unmodifiable(_sessionSamples);
  List<AcousticSample> get ribbonHistory => List.unmodifiable(_ribbonHistory);

  double get sessionCleanAvgDb {
    final clean = _sessionSamples.where((s) => !s.voiceExcluded).toList();
    if (clean.isEmpty) return _currentDb;
    return clean.fold<double>(0, (sum, s) => sum + s.dbA) / clean.length;
  }

  int get voiceExcludedCount =>
      _sessionSamples.where((s) => s.voiceExcluded).length;

  void setRoadType(RoadType road) {
    _roadType = road;
    _autoRoadTagging = false;
    notifyListeners();
  }

  void toggleAutoRoadTagging() {
    setAutoRoadTagging(!_autoRoadTagging);
  }

  void setAutoRoadTagging(bool enabled) {
    if (_autoRoadTagging == enabled) return;
    _autoRoadTagging = enabled;
    if (_autoRoadTagging && _recentSpeedsMph.isNotEmpty) {
      _roadType = classifyRoadFromSpeedHistory(_recentSpeedsMph, _roadType);
    }
    notifyListeners();
  }

  void toggleAutoWetDetection() {
    _autoWetDetection = !_autoWetDetection;
    _wetConsecutiveCount = 0;
    _dryConsecutiveCount = 0;
    notifyListeners();
  }

  void toggleWet() {
    _isWet = !_isWet;
    _autoWetDetection = false;
    _wetConsecutiveCount = 0;
    _dryConsecutiveCount = 0;
    notifyListeners();
  }

  /// Speed-based road classifier with hysteresis over a rolling window of recent GPS speeds.
  @visibleForTesting
  RoadType classifyRoadFromSpeedHistory(
    List<double> recentSpeedsMph,
    RoadType current,
  ) {
    if (recentSpeedsMph.isEmpty) return current;
    final window = recentSpeedsMph.length > 12
        ? recentSpeedsMph.sublist(recentSpeedsMph.length - 12)
        : recentSpeedsMph;
    final avg = window.fold<double>(0.0, (sum, s) => sum + s) / window.length;

    if (avg >= 54.0) return RoadType.highway;
    if (avg <= 33.0) return RoadType.city;
    if (avg >= 36.0 && avg <= 53.0) return RoadType.countryside;
    return current;
  }

  void _updateAutoWetState(double wetConfidence) {
    if (!_autoWetDetection || _currentSpeedMph < 20.0) {
      return;
    }
    if (wetConfidence >= 0.65) {
      _wetConsecutiveCount++;
      _dryConsecutiveCount = 0;
      if (!_isWet && _wetConsecutiveCount >= 3) {
        _isWet = true;
      }
    } else if (wetConfidence < 0.35) {
      _dryConsecutiveCount++;
      _wetConsecutiveCount = 0;
      if (_isWet && _dryConsecutiveCount >= 4) {
        _isWet = false;
      }
    } else {
      _wetConsecutiveCount = 0;
      _dryConsecutiveCount = 0;
    }
  }

  void toggleAc() {
    _acOn = !_acOn;
    notifyListeners();
  }

  void triggerTestVoiceFilter() {
    _manualVoiceWindows = 1; // Exclude current averaging window as speech test
    _voiceDetected = true;
    notifyListeners();
  }

  void setAveragingWindowSeconds(int seconds) {
    if (seconds != 1 && seconds != 3 && seconds != 5) return;
    if (_averagingWindowSeconds == seconds) return;
    _averagingWindowSeconds = seconds;
    _dsp.resetWindow();
    notifyListeners();
  }

  void syncCar(
    CarProfile car, {
    double calibrationDb = 0.0,
    int? averagingWindowSeconds,
  }) {
    bool changed = false;
    if (_calibrationDb != calibrationDb) {
      _calibrationDb = calibrationDb;
      changed = true;
    }
    if (_powertrain != car.powertrain) {
      _powertrain = car.powertrain;
      changed = true;
    }
    if (averagingWindowSeconds != null &&
        (averagingWindowSeconds == 1 ||
            averagingWindowSeconds == 3 ||
            averagingWindowSeconds == 5) &&
        _averagingWindowSeconds != averagingWindowSeconds) {
      _averagingWindowSeconds = averagingWindowSeconds;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<bool> start(
    CarProfile car, {
    double calibrationDb = 0.0,
    int? averagingWindowSeconds,
  }) async {
    _calibrationDb = calibrationDb;
    _powertrain = car.powertrain;
    if (averagingWindowSeconds != null &&
        (averagingWindowSeconds == 1 ||
            averagingWindowSeconds == 3 ||
            averagingWindowSeconds == 5)) {
      _averagingWindowSeconds = averagingWindowSeconds;
    }
    _statusMessage = null;

    if (_isRecording && (_isPaused || _audioInterrupted)) {
      return await resume();
    }

    _audioInterrupted = false;
    _nativeRecorderStopped = false;
    _expectingStop = false;
    _sessionSamples.clear();
    _ribbonHistory.clear();
    _recentSpeedsMph.clear();
    _wetConsecutiveCount = 0;
    _dryConsecutiveCount = 0;
    _wetRoadConfidence = 0.0;
    _elapsedSeconds = 0;
    _voiceSubtracted = false;
    _voiceSubtractedCount = 0;
    _currentDb = 0.0;
    _hasReading = false;
    _currentSpeedMph = 0.0;
    _currentGForce = 0.0;
    _accelState = AccelState.idle;
    _recentSpeedsMph.clear();
    _wetConsecutiveCount = 0;
    _dryConsecutiveCount = 0;
    _wetRoadConfidence = 0.0;
    _breakdown = const FrequencyBreakdown(
      tireRoadPct: 0,
      enginePct: 0,
      windPct: 0,
    );
    _psycho = PsychoacousticMetrics.zero;
    _dsp.reset();
    await _vad.reset();
    await _voiceSubtractor.reset();

    final started = await _startLiveSensors();
    if (!started) {
      notifyListeners();
      return false;
    }

    _isRecording = true;
    _isPaused = false;

    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isRecording && !isEffectivelyPaused) {
        _elapsedSeconds++;
        notifyListeners();
      }
    });

    notifyListeners();
    return true;
  }

  Future<void> pause() async {
    if (!_isRecording) return;
    if (_isPaused || _audioInterrupted) {
      await resume();
      return;
    }
    _isPaused = true;
    _audioInterrupted = false;
    _statusMessage = null;
    try {
      await _recorder.pause();
    } catch (_) {
      // Keep logical pause state even if platform pause fails
    }
    notifyListeners();
  }

  Future<bool> resume() async {
    if (!_isRecording) return false;
    _isPaused = false;
    _audioInterrupted = false;
    _statusMessage = null;

    bool needsRestart = _nativeRecorderStopped;
    if (!needsRestart) {
      try {
        await _recorder.resume();
        final active = await _recorder.isRecording();
        if (!active) {
          needsRestart = true;
        }
      } catch (_) {
        needsRestart = true;
      }
    }

    if (needsRestart) {
      final restarted = await _startAudioCapture();
      if (!restarted) {
        _audioInterrupted = true;
        _nativeRecorderStopped = true;
        _statusMessage = 'Unable to restart microphone — tap Resume to retry.';
        notifyListeners();
        return false;
      }
      _nativeRecorderStopped = false;
    }

    notifyListeners();
    return true;
  }

  List<AcousticSample> stop({bool discard = false}) {
    final captured = List<AcousticSample>.from(_sessionSamples);
    _expectingStop = true;
    _isRecording = false;
    _isPaused = false;
    _audioInterrupted = false;
    _nativeRecorderStopped = false;
    _statusMessage = null;
    _voiceDetected = false;
    _voiceSubtracted = false;
    _manualVoiceWindows = 0;
    _currentSpeedMph = 0.0;
    _currentGForce = 0.0;
    _accelState = AccelState.idle;
    _recentSpeedsMph.clear();
    _wetConsecutiveCount = 0;
    _dryConsecutiveCount = 0;
    _wetRoadConfidence = 0.0;

    _clockTimer?.cancel();
    _clockTimer = null;

    _audioSub?.cancel();
    _audioSub = null;
    _recorderStateSub?.cancel();
    _recorderStateSub = null;
    _gpsSub?.cancel();
    _gpsSub = null;
    _accelSub?.cancel();
    _accelSub = null;

    _recorder.stop().catchError((_) => null);

    if (discard) {
      _sessionSamples.clear();
    }
    notifyListeners();
    return captured;
  }

  Future<bool> _startLiveSensors() async {
    try {
      final hasPerm = await _recorder.hasPermission();
      if (!hasPerm) {
        _statusMessage = 'Microphone permission required for live capture.';
        return false;
      }

      // Location is optional-graceful: if denied, we still record audio at 0 mph.
      // Use a short timeout so starting from Android Auto with a locked phone never hangs.
      try {
        final locPerm = await Geolocator.checkPermission();
        if (locPerm == LocationPermission.denied) {
          await Geolocator.requestPermission()
              .timeout(const Duration(seconds: 2));
        }
      } catch (_) {
        // Proceed with audio capture even if location permission dialog can't show
      }

      // Subscribe to linear acceleration
      _accelSub = userAccelerometerEventStream().listen((event) {
        final magMs2 = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        _currentGForce = (magMs2 / 9.80665).clamp(0.0, 1.2);
        _accelState = _classifyAccel(_currentSpeedMph, _currentGForce);
      });

      // Subscribe to GPS speed if permitted
      final finalLoc = await Geolocator.checkPermission();
      if (finalLoc == LocationPermission.whileInUse ||
          finalLoc == LocationPermission.always) {
        _gpsSub = Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 0,
          ),
        ).listen((pos) {
          final speedMs = math.max(0.0, pos.speed);
          _currentSpeedMph = speedMs * 2.23694;
          _accelState = _classifyAccel(_currentSpeedMph, _currentGForce);
          _recentSpeedsMph.add(_currentSpeedMph);
          if (_recentSpeedsMph.length > 10) {
            _recentSpeedsMph.removeAt(0);
          }
          if (_autoRoadTagging && _recentSpeedsMph.length >= 3) {
            final classified =
                classifyRoadFromSpeedHistory(_recentSpeedsMph, _roadType);
            if (classified != _roadType) {
              _roadType = classified;
              notifyListeners();
            }
          }
        });
      }

      // Initialize on-device Silero VAD v5 + DTLN neural voice subtractor
      await _vad.initialize();
      await _vad.reset();
      await _voiceSubtractor.initialize();
      await _voiceSubtractor.reset();

      return await _startAudioCapture();
    } catch (e) {
      _statusMessage = 'Live sensors unavailable on this device ($e).';
      return false;
    }
  }

  Future<bool> _startAudioCapture() async {
    try {
      await _audioSub?.cancel();
      _audioSub = null;
      await _recorderStateSub?.cancel();
      _recorderStateSub = null;

      // Monitor native recorder pause/resume/stop events (e.g. Maps announcements, notifications)
      _recorderStateSub = _recorder.onStateChanged().listen((state) {
        if (!_isRecording) return;
        switch (state) {
          case RecordState.pause:
            if (!_isPaused && !_audioInterrupted) {
              _audioInterrupted = true;
              _statusMessage =
                  'Paused for announcement — will auto-resume when finished.';
              notifyListeners();
            }
            break;
          case RecordState.record:
            if (_audioInterrupted || _nativeRecorderStopped || _isPaused) {
              _audioInterrupted = false;
              _nativeRecorderStopped = false;
              _isPaused = false;
              _statusMessage = null;
              notifyListeners();
            }
            break;
          case RecordState.stop:
            if (!_expectingStop && _isRecording) {
              _audioInterrupted = true;
              _nativeRecorderStopped = true;
              _statusMessage =
                  'Recording interrupted — tap Resume to continue.';
              notifyListeners();
            }
            break;
        }
      });

      // Always prefer the phone's built-in microphone (never a car/headset Bluetooth mic,
      // which applies aggressive noise cancellation and distorts cabin dB measurements).
      final builtInMic = await _findBuiltInMic();

      // Use AndroidAudioSource.mic (not unprocessed, which on Pixel has ~-25 dB lower
      // CDD gain causing readings to floor at 32 dB) with Bluetooth SCO and all
      // Android audio effects (AGC, AEC, NS) explicitly disabled.
      final stream = await _recorder.startStream(
        _buildRecordConfig(
          device: builtInMic,
          audioSource: AndroidAudioSource.mic,
        ),
      );

      _audioSub = stream.listen(
        (chunk) {
          if (!_isRecording || isEffectivelyPaused) return;
          // Serialize async Silero VAD v5 inference so frames stay strictly ordered
          _audioPipeline = _audioPipeline.then((_) async {
            if (!_isRecording || isEffectivelyPaused) return;
            final decisions = await _vad.processPcm16Chunk(chunk);
            if (!_isRecording || isEffectivelyPaused) return;

            for (final d in decisions) {
              final speechMask = await _voiceSubtractor.process512Frame(
                d.pcmBytes,
                estimateSpeechMask: d.isSpeech,
              );
              if (!_isRecording || isEffectivelyPaused) return;

              final results = _dsp.addPcm16Chunk(
                d.pcmBytes,
                windowSeconds: _averagingWindowSeconds,
                calibrationOffsetDb: _calibrationDb,
                forceVoice: _manualVoiceWindows > 0,
                voiceOverride: d.isSpeech,
                speechConfidenceOverride: d.probability,
                speechMask257: speechMask,
                speedMph: _currentSpeedMph,
                gForce: _currentGForce,
                isEv: isEv,
                isHybrid: isHybrid,
              );

              final instantVoice = d.isSpeech || _manualVoiceWindows > 0;
              final instantSubtracted =
                  speechMask != null && _manualVoiceWindows == 0;
              if (results.isEmpty) {
                if (instantVoice != _voiceDetected ||
                    instantSubtracted != _voiceSubtracted) {
                  _voiceDetected = instantVoice;
                  _voiceSubtracted = instantSubtracted;
                  notifyListeners();
                }
                continue;
              }

              final now = DateTime.now();
              for (final res in results) {
                _currentDb = res.dbA;
                _hasReading = true;
                _breakdown = res.breakdown;
                _psycho = res.psycho;
                _wetRoadConfidence = res.wetRoadConfidence;
                _updateAutoWetState(res.wetRoadConfidence);
                _voiceDetected = res.isVoiceDetected || instantVoice;
                _voiceSubtracted = res.voiceSubtracted;
                if (res.voiceSubtracted) _voiceSubtractedCount++;
                if (_manualVoiceWindows > 0) _manualVoiceWindows--;

                _recordSample(now, voiceExcluded: res.isVoiceDetected);
              }
            }
          });
        },
        onError: (_) {
          if (_isRecording && !_expectingStop) {
            _audioInterrupted = true;
            _nativeRecorderStopped = true;
            _statusMessage = 'Audio stream interrupted — tap Resume to continue.';
            notifyListeners();
          }
        },
        onDone: () {
          if (_isRecording && !_expectingStop) {
            _audioInterrupted = true;
            _nativeRecorderStopped = true;
            _statusMessage = 'Audio stream ended — tap Resume to continue.';
            notifyListeners();
          }
        },
      );

      return true;
    } catch (e) {
      _statusMessage = 'Live sensors unavailable on this device ($e).';
      return false;
    }
  }

  RecordConfig _buildRecordConfig({
    required InputDevice? device,
    required AndroidAudioSource audioSource,
  }) {
    return RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: AcousticDsp.sampleRate,
      numChannels: 1,
      device: device,
      autoGain: false,
      echoCancel: false,
      noiseSuppress: false,
      audioInterruption: AudioInterruptionMode.pauseResume,
      audioRouteChange: AudioRouteChangeMode.follow,
      androidConfig: AndroidRecordConfig(
        manageBluetooth: false,
        audioSource: audioSource,
      ),
      iosConfig: const IosRecordConfig(
        // Omit allowBluetooth so iOS always uses the iPhone's built-in microphone
        categoryOptions: [
          IosAudioCategoryOption.defaultToSpeaker,
          IosAudioCategoryOption.mixWithOthers,
        ],
      ),
    );
  }

  /// Selects the phone's built-in microphone, explicitly excluding Bluetooth/car/headset inputs.
  Future<InputDevice?> _findBuiltInMic() async {
    try {
      final devices = await _recorder.listInputDevices();
      if (devices.isEmpty) return null;

      bool isExternalOrBluetooth(InputDevice d) {
        final text = '${d.label} ${d.id}'.toLowerCase();
        return text.contains('bluetooth') ||
            text.contains('sco') ||
            text.contains('ble') ||
            text.contains('hfp') ||
            text.contains('hands') ||
            text.contains('headset') ||
            text.contains('airpod') ||
            text.contains('buds') ||
            text.contains('car') ||
            text.contains('usb');
      }

      // First pass: look for an explicit built-in / internal phone mic
      for (final d in devices) {
        if (isExternalOrBluetooth(d)) continue;
        final label = d.label.toLowerCase();
        if (label.contains('built-in') ||
            label.contains('builtin') ||
            label.contains('internal') ||
            label.contains('phone') ||
            label.contains('iphone') ||
            label.contains('mic')) {
          return d;
        }
      }

      // Second pass: any non-Bluetooth / non-external input device
      for (final d in devices) {
        if (!isExternalOrBluetooth(d)) return d;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  AccelState _classifyAccel(double speedMph, double gForce) {
    if (speedMph < 2.0 && gForce < 0.05) return AccelState.idle;
    if (gForce >= 0.18) return AccelState.hardAccel;
    if (gForce >= 0.07) return AccelState.lightAccel;
    return AccelState.cruise;
  }

  void _recordSample(DateTime now, {required bool voiceExcluded}) {
    final sample = AcousticSample(
      timestamp: now,
      dbA: _currentDb,
      speedMph: _currentSpeedMph,
      gForce: _currentGForce,
      accelState: _accelState,
      roadType: _roadType,
      breakdown: _breakdown,
      voiceExcluded: voiceExcluded,
      isWet: _isWet,
      acOn: _acOn,
      psycho: _psycho,
    );
    _sessionSamples.add(sample);
    _ribbonHistory.add(sample);
    if (_ribbonHistory.length > 65) {
      _ribbonHistory.removeAt(0);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    stop(discard: true);
    _vad.dispose();
    _voiceSubtractor.dispose();
    _recorder.dispose().catchError((_) {});
    super.dispose();
  }
}
