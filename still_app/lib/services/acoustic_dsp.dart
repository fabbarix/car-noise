import 'dart:math' as math;
import 'dart:typed_data';

import '../models/car_profile.dart';

class DspFrameResult {
  const DspFrameResult({
    required this.dbA,
    required this.breakdown,
    required this.isVoiceDetected,
    required this.speechConfidence,
    this.voiceSubtracted = false,
    this.psycho = PsychoacousticMetrics.zero,
    this.wetRoadConfidence = 0.0,
  });

  final double dbA;
  final FrequencyBreakdown breakdown;
  final bool isVoiceDetected;
  final double speechConfidence;
  final bool voiceSubtracted;
  final PsychoacousticMetrics psycho;
  final double wetRoadConfidence;

  bool get isWetRoadLikely => wetRoadConfidence >= 0.65;
}

class _FrameEnergy {
  const _FrameEnergy({
    required this.aWeightedPower,
    required this.tireEnergy,
    required this.engineEnergy,
    required this.windEnergy,
    required this.tonality,
    required this.sharpness,
    required this.wetSprayScore,
    required this.isVoiceDetected,
    required this.speechConfidence,
  });

  final double aWeightedPower;
  final double tireEnergy;
  final double engineEnergy;
  final double windEnergy;
  final double tonality;
  final double sharpness;
  final double wetSprayScore;
  final bool isVoiceDetected;
  final double speechConfidence;
}

/// Pure-Dart on-device acoustic analyzer for 16 kHz mono 16-bit PCM frames.
/// Computes A-weighted dB(A), 3-band spectral mix (Tire/Road, Engine, Wind),
/// and speech/voice activity detection (VAD) to exclude people speaking.
/// Supports true RMS/energy integration across configurable 1s, 3s, or 5s windows.
class AcousticDsp {
  static const int sampleRate = 16000;
  static const int fftSize = 256;
  static const int _frameBytes = fftSize * 2;

  // Rolling baseline for speech modulation detection
  double _rollingMidEnergy = 1e-6;
  int _voiceHoldFrames = 0;
  bool _instantVoiceDetected = false;

  // Stream leftover bytes & window energy accumulators
  Uint8List _leftoverBytes = Uint8List(0);
  int _totalFrames = 0;
  int _cleanFrames = 0;
  int _voiceFrames = 0;
  int _subtractedFrames = 0;
  double _allAPowerSum = 0.0;
  double _allMaxAPower = 0.0;
  double _allTireSum = 0.0;
  double _allEngineSum = 0.0;
  double _allWindSum = 0.0;
  double _allTonalitySum = 0.0;
  double _allSharpnessSum = 0.0;
  double _allWetSpraySum = 0.0;

  double _cleanAPowerSum = 0.0;
  double _cleanMaxAPower = 0.0;
  double _cleanTireSum = 0.0;
  double _cleanEngineSum = 0.0;
  double _cleanWindSum = 0.0;
  double _cleanTonalitySum = 0.0;
  double _cleanSharpnessSum = 0.0;
  double _cleanWetSpraySum = 0.0;
  double _maxSpeechConfidence = 0.0;

  bool get instantVoiceDetected => _instantVoiceDetected;

  void reset() {
    _rollingMidEnergy = 1e-6;
    _voiceHoldFrames = 0;
    _instantVoiceDetected = false;
    resetWindow();
  }

  void resetWindow() {
    _leftoverBytes = Uint8List(0);
    _totalFrames = 0;
    _cleanFrames = 0;
    _voiceFrames = 0;
    _subtractedFrames = 0;
    _allAPowerSum = 0.0;
    _allMaxAPower = 0.0;
    _allTireSum = 0.0;
    _allEngineSum = 0.0;
    _allWindSum = 0.0;
    _allTonalitySum = 0.0;
    _allSharpnessSum = 0.0;
    _allWetSpraySum = 0.0;
    _cleanAPowerSum = 0.0;
    _cleanMaxAPower = 0.0;
    _cleanTireSum = 0.0;
    _cleanEngineSum = 0.0;
    _cleanWindSum = 0.0;
    _cleanTonalitySum = 0.0;
    _cleanSharpnessSum = 0.0;
    _cleanWetSpraySum = 0.0;
    _maxSpeechConfidence = 0.0;
  }

  /// Number of 256-sample frames (~16 ms each) that span [windowSeconds].
  static int framesForWindow(int windowSeconds) {
    final clamped = windowSeconds.clamp(1, 10);
    return math.max(1, (clamped * sampleRate) ~/ fftSize);
  }

  /// Feeds raw PCM16 little-endian audio bytes into the continuous window integrator.
  /// Returns 0 or more completed energy-averaged [DspFrameResult]s whenever a full
  /// [windowSeconds] (1s, 3s, or 5s) window finishes.
  ///
  /// When [voiceOverride] is provided (e.g. from neural Silero VAD v5), it is used
  /// authoritatively for speech gating instead of the legacy spectral heuristic.
  /// When [speechMask257] is also provided (from DTLN), the estimated speech bins
  /// are subtracted via (1 - M[k])² and the resulting residual cabin noise is kept
  /// in the measurement window so recording continues seamlessly during speech.
  List<DspFrameResult> addPcm16Chunk(
    Uint8List chunk, {
    int windowSeconds = 1,
    double calibrationOffsetDb = 0.0,
    bool forceVoice = false,
    bool? voiceOverride,
    double? speechConfidenceOverride,
    Float32List? speechMask257,
    double? speedMph,
    double gForce = 0.0,
  }) {
    if (chunk.isEmpty) return const [];

    // Combine any leftover bytes from previous chunk with incoming chunk
    Uint8List buffer;
    if (_leftoverBytes.isEmpty) {
      buffer = chunk;
    } else {
      buffer = Uint8List(_leftoverBytes.length + chunk.length);
      buffer.setRange(0, _leftoverBytes.length, _leftoverBytes);
      buffer.setRange(_leftoverBytes.length, buffer.length, chunk);
    }

    final targetFrames = framesForWindow(windowSeconds);
    final results = <DspFrameResult>[];

    int offset = 0;
    while (offset + _frameBytes <= buffer.length) {
      final frame = _analyzeSingleFrame(
        buffer,
        offset,
        calibrationOffsetDb: calibrationOffsetDb,
        speechMask257: speechMask257,
      );
      offset += _frameBytes;

      final bool subtracted = speechMask257 != null && !forceVoice;
      final bool frameVoice = forceVoice || (voiceOverride ?? frame.isVoiceDetected);
      final double frameConfidence =
          speechConfidenceOverride ?? frame.speechConfidence;

      _instantVoiceDetected = frameVoice;
      _totalFrames++;
      _allAPowerSum += frame.aWeightedPower;
      if (frame.aWeightedPower > _allMaxAPower) {
        _allMaxAPower = frame.aWeightedPower;
      }
      _allTireSum += frame.tireEnergy;
      _allEngineSum += frame.engineEnergy;
      _allWindSum += frame.windEnergy;
      _allTonalitySum += frame.tonality;
      _allSharpnessSum += frame.sharpness;
      _allWetSpraySum += frame.wetSprayScore;
      if (frameConfidence > _maxSpeechConfidence) {
        _maxSpeechConfidence = frameConfidence;
      }

      if (subtracted) {
        // Voice was neurally subtracted: include the cleaned cabin noise in average!
        _subtractedFrames++;
        _cleanFrames++;
        _cleanAPowerSum += frame.aWeightedPower;
        if (frame.aWeightedPower > _cleanMaxAPower) {
          _cleanMaxAPower = frame.aWeightedPower;
        }
        _cleanTireSum += frame.tireEnergy;
        _cleanEngineSum += frame.engineEnergy;
        _cleanWindSum += frame.windEnergy;
        _cleanTonalitySum += frame.tonality;
        _cleanSharpnessSum += frame.sharpness;
        _cleanWetSpraySum += frame.wetSprayScore;
      } else if (frameVoice) {
        _voiceFrames++;
      } else {
        _cleanFrames++;
        _cleanAPowerSum += frame.aWeightedPower;
        if (frame.aWeightedPower > _cleanMaxAPower) {
          _cleanMaxAPower = frame.aWeightedPower;
        }
        _cleanTireSum += frame.tireEnergy;
        _cleanEngineSum += frame.engineEnergy;
        _cleanWindSum += frame.windEnergy;
        _cleanTonalitySum += frame.tonality;
        _cleanSharpnessSum += frame.sharpness;
        _cleanWetSpraySum += frame.wetSprayScore;
      }

      if (_totalFrames >= targetFrames) {
        final mostlyVoice =
            forceVoice || _cleanFrames == 0 || (_voiceFrames > _totalFrames * 0.5);
        final denom = mostlyVoice ? _totalFrames : _cleanFrames;
        final meanAPower = (mostlyVoice ? _allAPowerSum : _cleanAPowerSum) / denom;
        final peakAPower = mostlyVoice ? _allMaxAPower : _cleanMaxAPower;
        final meanTire = (mostlyVoice ? _allTireSum : _cleanTireSum) / denom;
        final meanEngine = (mostlyVoice ? _allEngineSum : _cleanEngineSum) / denom;
        final meanWind = (mostlyVoice ? _allWindSum : _cleanWindSum) / denom;
        final meanTonality = (mostlyVoice ? _allTonalitySum : _cleanTonalitySum) / denom;
        final meanSharpness =
            (mostlyVoice ? _allSharpnessSum : _cleanSharpnessSum) / denom;
        final meanWetSpray =
            (mostlyVoice ? _allWetSpraySum : _cleanWetSpraySum) / denom;
        final impulsivenessDb = meanAPower > 1e-12
            ? (10.0 * math.log(math.max(peakAPower, meanAPower) / meanAPower) / math.ln10)
                .clamp(0.0, 15.0)
            : 0.0;
        final hadSubtraction = _subtractedFrames > 0;

        results.add(
          _buildResult(
            aWeightedPower: meanAPower,
            tireEnergy: meanTire,
            engineEnergy: meanEngine,
            windEnergy: meanWind,
            tonality: meanTonality,
            sharpness: meanSharpness,
            impulsiveness: impulsivenessDb,
            wetSprayScore: meanWetSpray,
            calibrationOffsetDb: calibrationOffsetDb,
            isVoiceDetected: mostlyVoice,
            speechConfidence: _maxSpeechConfidence,
            voiceSubtracted: hadSubtraction,
            speedMph: speedMph,
            gForce: gForce,
          ),
        );

        // Reset accumulators for next window while keeping leftover bytes
        _totalFrames = 0;
        _cleanFrames = 0;
        _voiceFrames = 0;
        _subtractedFrames = 0;
        _allAPowerSum = 0.0;
        _allMaxAPower = 0.0;
        _allTireSum = 0.0;
        _allEngineSum = 0.0;
        _allWindSum = 0.0;
        _allTonalitySum = 0.0;
        _allSharpnessSum = 0.0;
        _allWetSpraySum = 0.0;
        _cleanAPowerSum = 0.0;
        _cleanMaxAPower = 0.0;
        _cleanTireSum = 0.0;
        _cleanEngineSum = 0.0;
        _cleanWindSum = 0.0;
        _cleanTonalitySum = 0.0;
        _cleanSharpnessSum = 0.0;
        _cleanWetSpraySum = 0.0;
        _maxSpeechConfidence = 0.0;
      }
    }

    _leftoverBytes =
        offset < buffer.length ? Uint8List.fromList(buffer.sublist(offset)) : Uint8List(0);
    return results;
  }

  /// Processes a single raw PCM16 little-endian byte buffer and returns acoustic metrics.
  DspFrameResult analyzePcm16(
    Uint8List bytes, {
    double calibrationOffsetDb = 0.0,
    double? speedMph,
  }) {
    final sampleCount = bytes.length ~/ 2;
    if (sampleCount < fftSize) {
      return const DspFrameResult(
        dbA: 42.0,
        breakdown: FrequencyBreakdown(tireRoadPct: 45, enginePct: 30, windPct: 25),
        isVoiceDetected: false,
        speechConfidence: 0.0,
      );
    }

    final byteOffset = (sampleCount - fftSize) * 2;
    final frame = _analyzeSingleFrame(
      bytes,
      byteOffset,
      calibrationOffsetDb: calibrationOffsetDb,
    );
    return _buildResult(
      aWeightedPower: frame.aWeightedPower,
      tireEnergy: frame.tireEnergy,
      engineEnergy: frame.engineEnergy,
      windEnergy: frame.windEnergy,
      tonality: frame.tonality,
      sharpness: frame.sharpness,
      impulsiveness: 0.0,
      wetSprayScore: frame.wetSprayScore,
      calibrationOffsetDb: calibrationOffsetDb,
      isVoiceDetected: frame.isVoiceDetected,
      speechConfidence: frame.speechConfidence,
      speedMph: speedMph,
    );
  }

  _FrameEnergy _analyzeSingleFrame(
    Uint8List bytes,
    int byteOffset, {
    double calibrationOffsetDb = 0.0,
    Float32List? speechMask257,
  }) {
    final byteData = ByteData.sublistView(bytes, byteOffset, byteOffset + _frameBytes);
    final re = Float64List(fftSize);
    final im = Float64List(fftSize);

    for (int i = 0; i < fftSize; i++) {
      final raw = byteData.getInt16(i * 2, Endian.little);
      final normalized = raw / 32768.0;
      final window = 0.5 * (1.0 - math.cos(2.0 * math.pi * i / (fftSize - 1)));
      re[i] = normalized * window;
    }

    _fftInPlace(re, im);

    // Frequency resolution: 16000 / 256 = 62.5 Hz per bin
    const double binHz = sampleRate / fftSize;
    final half = fftSize ~/ 2;
    // Hann window mean-square energy gain is 3/8 (0.375); factor of 2.0 accounts
    // for the one-sided spectrum (positive + negative frequencies) per Parseval's theorem.
    const double oneSidedHannNorm = 2.0 / (fftSize * fftSize * 0.375);

    // Pass 1: compute per-bin power (applying neural speech mask if present)
    final magSqBins = Float64List(half);
    for (int k = 1; k < half; k++) {
      double magSq = (re[k] * re[k] + im[k] * im[k]) * oneSidedHannNorm;
      if (speechMask257 != null) {
        final maskIdx = k * 2;
        if (maskIdx < speechMask257.length) {
          final cabinGain = 1.0 - speechMask257[maskIdx].clamp(0.0, 0.95);
          magSq *= cabinGain * cabinGain;
        }
      }
      magSqBins[k] = magSq;
    }

    // Pass 2: separate narrowband tonal peaks (engine orders / EV whine) from
    // broadband noise floor (tire/road & aero wind) via a 5-bin local median filter,
    // and compute Zwicker-inspired sharpness & DIN-inspired tonality.
    double aWeightedPower = 0.0;
    double tireEnergy = 1e-9; // Broadband low-to-mid road & tire cavity (60–1200 Hz)
    double engineEnergy = 1e-9; // Tonal harmonics (60–2500 Hz) + mid powertrain
    double windEnergy = 1e-9; // Broadband aero turbulence (1200–8000 Hz)

    double tonalSum = 0.0;
    double tonalBandTotal = 1e-12;
    double sharpnessNum = 0.0;
    double sharpnessDen = 1e-12;

    double speechBandEnergy = 1e-9; // 300–3400 Hz
    double totalEnergy = 1e-9;
    double logSpeechMagSum = 0.0;
    int speechBins = 0;

    // Wet-road tire-spray acoustic signature (inspired by arXiv:1511.07035):
    // 2000–7000 Hz broadband hiss vs 120–800 Hz low-frequency road rumble.
    double lowRoadBroadbandEnergy = 1e-12;
    double sprayBroadbandEnergy = 1e-12;
    double sprayRawEnergy = 1e-12;
    double logSprayMagSum = 0.0;
    int sprayBins = 0;

    final scratch7 = Float64List(7);

    for (int k = 1; k < half; k++) {
      final freq = k * binHz;
      final magSq = magSqBins[k];
      totalEnergy += magSq;

      final aWeightLinear = _aWeightGainLinear(freq);
      final aBinPower = magSq * aWeightLinear * aWeightLinear;
      aWeightedPower += aBinPower;

      // 7-bin local median spectral floor (wide enough to clear the 3-bin Hann main lobe)
      int count = 0;
      for (int d = -3; d <= 3; d++) {
        final idx = (k + d).clamp(1, half - 1);
        scratch7[count++] = magSqBins[idx];
      }
      // Insertion sort 7 elements (fast, zero allocation)
      for (int i = 1; i < 7; i++) {
        final key = scratch7[i];
        int j = i - 1;
        while (j >= 0 && scratch7[j] > key) {
          scratch7[j + 1] = scratch7[j];
          j--;
        }
        scratch7[j + 1] = key;
      }
      final medianFloor = scratch7[3];
      final broadband = math.min(magSq, medianFloor * 1.4);
      final tonal = math.max(0.0, magSq - broadband);

      // Physical source attribution
      if (freq < 400) {
        tireEnergy += broadband;
        engineEnergy += tonal;
      } else if (freq < 1200) {
        tireEnergy += broadband * 0.65;
        engineEnergy += tonal + broadband * 0.35;
      } else if (freq < 2500) {
        engineEnergy += tonal;
        windEnergy += broadband;
      } else {
        windEnergy += magSq;
      }

      // Tonality ratio across 120–4000 Hz (catches EV inverter whine & engine drone)
      if (freq >= 120 && freq <= 4000) {
        tonalSum += tonal;
        tonalBandTotal += magSq;
      }

      // Zwicker / von Bismarck Bark-weighted sharpness proxy
      final z = _hzToBark(freq);
      final gZ = z <= 16.0 ? 1.0 : 0.066 * math.exp(0.171 * z);
      final loudnessProxy = math.sqrt(aBinPower);
      sharpnessNum += loudnessProxy * gZ * z;
      sharpnessDen += loudnessProxy;

      if (freq >= 120 && freq <= 800) {
        lowRoadBroadbandEnergy += broadband;
      } else if (freq >= 2000 && freq <= 7000) {
        sprayBroadbandEnergy += broadband;
        sprayRawEnergy += magSq;
        logSprayMagSum += math.log(math.max(magSq, 1e-12));
        sprayBins++;
      }

      if (freq >= 300 && freq <= 3400) {
        speechBandEnergy += magSq;
        logSpeechMagSum += math.log(math.max(magSq, 1e-12));
        speechBins++;
      }
    }

    final tonality = (tonalSum / tonalBandTotal).clamp(0.0, 1.0);
    final sharpness = (0.11 * (sharpnessNum / sharpnessDen)).clamp(0.0, 4.0);

    // Wet-road tire spray score (broadband 2–7 kHz energy vs 120–800 Hz, gated by spectral flatness)
    double wetSprayScore = 0.0;
    if (sprayBroadbandEnergy > 1e-8 && sprayBins > 0) {
      final sprayGeomMean = math.exp(logSprayMagSum / sprayBins);
      final sprayArithMean = sprayRawEnergy / sprayBins;
      final sprayFlatness =
          (sprayGeomMean / math.max(sprayArithMean, 1e-12)).clamp(0.0, 1.0);
      final sprayRatioDb = 10.0 *
          math.log(sprayBroadbandEnergy / math.max(lowRoadBroadbandEnergy, 1e-12)) /
          math.ln10;
      final ratioScore = ((sprayRatioDb + 12.0) / 12.0).clamp(0.0, 1.0);
      final flatnessScore = ((sprayFlatness - 0.18) / 0.27).clamp(0.0, 1.0);
      wetSprayScore = (ratioScore * flatnessScore).clamp(0.0, 1.0);
    }

    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final frameDbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // Legacy heuristic VAD (only used if neural Silero VAD override is not provided)
    final speechRatio = speechBandEnergy / totalEnergy;
    final geomMean = speechBins > 0 ? math.exp(logSpeechMagSum / speechBins) : 1e-12;
    final arithMean = speechBins > 0 ? speechBandEnergy / speechBins : 1e-12;
    final spectralFlatness = (geomMean / math.max(arithMean, 1e-12)).clamp(0.0, 1.0);

    final burstRatio = speechBandEnergy / math.max(_rollingMidEnergy, 1e-9);
    if (burstRatio < 2.4) {
      _rollingMidEnergy = _rollingMidEnergy * 0.94 + speechBandEnergy * 0.06;
    }

    double confidence = 0.0;
    if (frameDbA > 50.0 && speechRatio > 0.42) confidence += 0.35;
    if (spectralFlatness < 0.32) confidence += 0.35;
    if (burstRatio > 2.2) confidence += 0.30;

    final detectedNow = confidence >= 0.65;
    if (detectedNow) {
      _voiceHoldFrames = 36;
    } else if (_voiceHoldFrames > 0) {
      _voiceHoldFrames--;
    }

    return _FrameEnergy(
      aWeightedPower: aWeightedPower,
      tireEnergy: tireEnergy,
      engineEnergy: engineEnergy,
      windEnergy: windEnergy,
      tonality: tonality,
      sharpness: sharpness,
      wetSprayScore: wetSprayScore,
      isVoiceDetected: _voiceHoldFrames > 0,
      speechConfidence: confidence.clamp(0.0, 1.0),
    );
  }

  DspFrameResult _buildResult({
    required double aWeightedPower,
    required double tireEnergy,
    required double engineEnergy,
    required double windEnergy,
    required double tonality,
    required double sharpness,
    required double impulsiveness,
    required double wetSprayScore,
    required double calibrationOffsetDb,
    required bool isVoiceDetected,
    required double speechConfidence,
    bool voiceSubtracted = false,
    double? speedMph,
    double gForce = 0.0,
  }) {
    // Convert A-weighted RMS power to approximate dB(A) SPL
    // Typical smartphone mic: 0 dBFS ≈ 96–100 dB SPL
    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final dbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // Operating-state conditioning (arXiv:2610.32310):
    // When GPS speed is known, tire/road scales with rolling speed, wind ramps
    // aerodynamically above ~15-45 mph, and powertrain scales with accel load.
    double tireWeight = 0.78;
    double engineWeight = 1.05;
    double windWeight = 1.15;
    if (speedMph != null) {
      final rollingFactor = speedMph <= 2.0
          ? 0.12
          : (0.12 + 0.88 * (speedMph / 25.0).clamp(0.0, 1.0));
      final aeroFactor = speedMph <= 15.0
          ? 0.15
          : (0.15 +
              0.85 * math.pow(((speedMph - 15.0) / 55.0).clamp(0.0, 1.0), 1.6));
      final loadFactor = 1.0 + gForce.clamp(0.0, 0.5) * 1.6;
      tireWeight *= rollingFactor;
      engineWeight *= loadFactor;
      windWeight *= aeroFactor;
    }

    final tireAdj = math.sqrt(math.max(tireEnergy, 1e-12)) * tireWeight;
    final engineAdj = math.sqrt(math.max(engineEnergy, 1e-12)) * engineWeight;
    final windAdj = math.sqrt(math.max(windEnergy, 1e-12)) * windWeight;
    final bandSum = tireAdj + engineAdj + windAdj;

    final breakdown = FrequencyBreakdown(
      tireRoadPct: (tireAdj / bandSum) * 100.0,
      enginePct: (engineAdj / bandSum) * 100.0,
      windPct: (windAdj / bandSum) * 100.0,
    );

    double wetRoadConfidence = 0.0;
    if (speedMph != null && speedMph >= 20.0) {
      final speedRamp =
          0.85 + 0.15 * ((speedMph - 20.0) / 25.0).clamp(0.0, 1.0);
      wetRoadConfidence = (wetSprayScore * speedRamp).clamp(0.0, 1.0);
    }

    return DspFrameResult(
      dbA: dbA,
      breakdown: breakdown,
      isVoiceDetected: isVoiceDetected,
      speechConfidence: speechConfidence.clamp(0.0, 1.0),
      voiceSubtracted: voiceSubtracted,
      psycho: PsychoacousticMetrics(
        tonality: tonality.clamp(0.0, 1.0),
        sharpness: sharpness.clamp(0.0, 4.0),
        impulsiveness: impulsiveness.clamp(0.0, 15.0),
      ),
      wetRoadConfidence: wetRoadConfidence,
    );
  }

  /// Zwicker Hz -> Bark critical-band scale conversion.
  static double _hzToBark(double f) {
    return 13.0 * math.atan(0.00076 * f) +
        3.5 * math.atan(math.pow(f / 7500.0, 2.0));
  }

  /// Standard IEC 61672 A-weighting linear amplitude gain at frequency f (Hz).
  static double _aWeightGainLinear(double f) {
    final f2 = f * f;
    const c1 = 12194.0 * 12194.0;
    const c2 = 20.6 * 20.6;
    const c3 = 107.7 * 107.7;
    const c4 = 737.9 * 737.9;
    final num = c1 * f2 * f2;
    final den = (f2 + c2) * math.sqrt((f2 + c3) * (f2 + c4)) * (f2 + c1);
    if (den == 0) return 0.0;
    // Normalized so 1 kHz gain ≈ 1.0 (offset +2.0 dB)
    return (num / den) * 1.2589;
  }

  /// Iterative Cooley-Tukey radix-2 FFT in-place.
  static void _fftInPlace(Float64List re, Float64List im) {
    final n = re.length;
    int j = 0;
    for (int i = 1; i < n; i++) {
      int bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }

    for (int len = 2; len <= n; len <<= 1) {
      final ang = -2.0 * math.pi / len;
      final wlenRe = math.cos(ang);
      final wlenIm = math.sin(ang);
      for (int i = 0; i < n; i += len) {
        double wRe = 1.0;
        double wIm = 0.0;
        final halfLen = len >> 1;
        for (int k = 0; k < halfLen; k++) {
          final uRe = re[i + k];
          final uIm = im[i + k];
          final vRe = re[i + k + halfLen] * wRe - im[i + k + halfLen] * wIm;
          final vIm = re[i + k + halfLen] * wIm + im[i + k + halfLen] * wRe;
          re[i + k] = uRe + vRe;
          im[i + k] = uIm + vIm;
          re[i + k + halfLen] = uRe - vRe;
          im[i + k + halfLen] = uIm - vIm;
          final nextWRe = wRe * wlenRe - wIm * wlenIm;
          wIm = wRe * wlenIm + wIm * wlenRe;
          wRe = nextWRe;
        }
      }
    }
  }
}
