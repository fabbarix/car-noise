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
/// Computes A-weighted dB(A), physics- and literature-informed 3-source spectral mix
/// (Tire/Road, Engine or EV Motor, Wind/Aero), psychoacoustic comfort metrics,
/// and speech/voice activity detection (VAD) across configurable 1s, 3s, or 5s windows.
///
/// Uses 1024-sample (64 ms, 15.625 Hz/bin) overlapping Hann-windowed FFTs with a
/// 9-bin local median tonal-vs-broadband separator, IEC 61672 A-weighted perceptual
/// band attribution, operating-state speed/load conditioning (arXiv:2610.32310),
/// and distinct EV vs ICE powertrain acoustic models.
class AcousticDsp {
  static const int sampleRate = 16000;
  static const int fftSize = 1024;
  static const int hopSize = 512;
  static const int _frameBytes = fftSize * 2;
  static const int _hopBytes = hopSize * 2;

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

  /// Number of 512-sample (32 ms) overlapping hops that span [windowSeconds].
  static int framesForWindow(int windowSeconds) {
    final clamped = windowSeconds.clamp(1, 10);
    return math.max(1, (clamped * sampleRate - fftSize) ~/ hopSize + 1);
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
    bool isEv = false,
    bool isHybrid = false,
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
        isEv: isEv,
        isHybrid: isHybrid,
      );
      offset += _hopBytes;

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
            isEv: isEv,
            isHybrid: isHybrid,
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
    double gForce = 0.0,
    bool isEv = false,
    bool isHybrid = false,
  }) {
    final sampleCount = bytes.length ~/ 2;
    if (sampleCount < 256) {
      return const DspFrameResult(
        dbA: 42.0,
        breakdown: FrequencyBreakdown(tireRoadPct: 45, enginePct: 30, windPct: 25),
        isVoiceDetected: false,
        speechConfidence: 0.0,
      );
    }

    Uint8List frameBytes;
    int byteOffset;
    if (sampleCount >= fftSize) {
      frameBytes = bytes;
      byteOffset = (sampleCount - fftSize) * 2;
    } else {
      // Repeat short test buffers cleanly to fill 1024 samples without altering RMS energy
      frameBytes = Uint8List(_frameBytes);
      final srcLen = sampleCount * 2;
      int dst = 0;
      while (dst < _frameBytes) {
        final copyLen = math.min(srcLen, _frameBytes - dst);
        frameBytes.setRange(dst, dst + copyLen, bytes, 0);
        dst += copyLen;
      }
      byteOffset = 0;
    }

    final frame = _analyzeSingleFrame(
      frameBytes,
      byteOffset,
      calibrationOffsetDb: calibrationOffsetDb,
      isEv: isEv,
      isHybrid: isHybrid,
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
      gForce: gForce,
      isEv: isEv,
      isHybrid: isHybrid,
    );
  }

  _FrameEnergy _analyzeSingleFrame(
    Uint8List bytes,
    int byteOffset, {
    double calibrationOffsetDb = 0.0,
    Float32List? speechMask257,
    bool isEv = false,
    bool isHybrid = false,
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

    // Frequency resolution: 16000 / 1024 = 15.625 Hz per bin (resolves ICE firing orders & EV whine)
    const double binHz = sampleRate / fftSize;
    final half = fftSize ~/ 2;
    // Hann window mean-square energy gain is 3/8 (0.375); factor of 2.0 accounts
    // for the one-sided spectrum (positive + negative frequencies) per Parseval's theorem.
    const double oneSidedHannNorm = 2.0 / (fftSize * fftSize * 0.375);

    // Pass 1: compute per-bin unweighted and A-weighted power (applying DTLN speech mask if present)
    final magSqBins = Float64List(half);
    final aPowerBins = Float64List(half);
    for (int k = 1; k < half; k++) {
      double magSq = (re[k] * re[k] + im[k] * im[k]) * oneSidedHannNorm;
      if (speechMask257 != null) {
        // Map 512 bins (1024-pt FFT) onto 257-bin DTLN mask (512-pt FFT)
        final maskIdx = (k ~/ 2).clamp(0, speechMask257.length - 1);
        final cabinGain = 1.0 - speechMask257[maskIdx].clamp(0.0, 0.95);
        magSq *= cabinGain * cabinGain;
      }
      magSqBins[k] = magSq;
      final aWeightLinear = _aWeightGainLinear(k * binHz);
      aPowerBins[k] = magSq * aWeightLinear * aWeightLinear;
    }

    // Pass 2: separate narrowband tonal peaks (ICE firing orders / EV motor & inverter whine)
    // from broadband noise floor (tire/road & aero wind) via a 9-bin (±62.5 Hz) local median filter.
    // Source attribution uses A-weighted perceptual power (aPowerBins) so low-frequency
    // unweighted bass doesn't swamp audible wind/motor components.
    double aWeightedPower = 0.0;
    double tireEnergy = 1e-12;
    double engineEnergy = 1e-12;
    double windEnergy = 1e-12;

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

    final scratch9 = Float64List(9);

    for (int k = 1; k < half; k++) {
      final freq = k * binHz;
      final magSq = magSqBins[k];
      final aBinPower = aPowerBins[k];
      totalEnergy += magSq;
      aWeightedPower += aBinPower;

      // 9-bin local median spectral floor (±62.5 Hz at 15.625 Hz/bin, clears Hann main lobe)
      int count = 0;
      for (int d = -4; d <= 4; d++) {
        final idx = (k + d).clamp(1, half - 1);
        scratch9[count++] = aPowerBins[idx];
      }
      for (int i = 1; i < 9; i++) {
        final key = scratch9[i];
        int j = i - 1;
        while (j >= 0 && scratch9[j] > key) {
          scratch9[j + 1] = scratch9[j];
          j--;
        }
        scratch9[j + 1] = key;
      }
      final medianAFloor = scratch9[4];
      final broadbandA = math.min(aBinPower, medianAFloor * 1.6);
      final tonalA = math.max(0.0, aBinPower - broadbandA);

      // Unweighted broadband ratio for wet-spray flatness check
      final broadbandFraction = aBinPower > 1e-15 ? (broadbandA / aBinPower) : 1.0;
      final broadbandRaw = magSq * broadbandFraction;

      // Physical A-weighted source attribution (distinct EV vs ICE/Hybrid models)
      if (isEv) {
        // EV: No ICE combustion/exhaust rumble.
        // - 30–450 Hz broadband = Tire/Road (incl. 180–260 Hz tire cavity resonance)
        // - 450–6000 Hz narrowband tonal peaks = EV Motor / Inverter PWM / Gear whine
        // - 450–1200 Hz broadband = Tire tread & air-pumping (75%) + early Wind (25%)
        // - 1200–8000 Hz broadband = Wind aero turbulence (75%) + high-freq Tire/spray (25%)
        if (freq < 450) {
          tireEnergy += broadbandA + tonalA * 0.65;
          engineEnergy += tonalA * 0.35; // Low-freq e-drive torque/mount order
        } else if (freq < 1200) {
          tireEnergy += broadbandA * 0.72;
          windEnergy += broadbandA * 0.28;
          engineEnergy += tonalA; // EV gear-mesh / motor whine harmonics
        } else if (freq < 6000) {
          engineEnergy += tonalA; // High-freq EV inverter PWM & stator whine
          tireEnergy += broadbandA * 0.22;
          windEnergy += broadbandA * 0.78;
        } else {
          windEnergy += broadbandA * 0.85;
          tireEnergy += broadbandA * 0.15;
          engineEnergy += tonalA * 0.80;
        }
      } else {
        // ICE / Turbo / Hybrid:
        // - 30–220 Hz: Tonal firing orders -> Engine; broadband -> Engine rumble + Tire boom
        // - 220–900 Hz: Tire cavity (200-260 Hz) & tread roar dominate broadband; tonal -> Engine
        // - 900–2200 Hz: Broadband splits Tire air-pumping (~45%) & Wind (~55%); tonal -> Engine
        // - 2200–8000 Hz: Broadband -> Wind aero (~80%) + Tire micro-texture (~20%)
        final lowEngineShare = isHybrid ? 0.28 : 0.42;
        if (freq < 220) {
          engineEnergy += tonalA + broadbandA * lowEngineShare;
          tireEnergy += broadbandA * (1.0 - lowEngineShare);
        } else if (freq < 900) {
          engineEnergy += tonalA + broadbandA * (isHybrid ? 0.12 : 0.20);
          tireEnergy += broadbandA * (isHybrid ? 0.78 : 0.70);
          windEnergy += broadbandA * 0.10;
        } else if (freq < 2200) {
          engineEnergy += tonalA * 0.85;
          tireEnergy += broadbandA * 0.42;
          windEnergy += broadbandA * 0.58 + tonalA * 0.15;
        } else {
          windEnergy += broadbandA * 0.82 + tonalA * 0.35;
          tireEnergy += broadbandA * 0.18;
          engineEnergy += tonalA * 0.65;
        }
      }

      // Tonality ratio across 120–5000 Hz (catches EV inverter whine & ICE engine drone)
      if (freq >= 120 && freq <= 5000) {
        tonalSum += tonalA;
        tonalBandTotal += aBinPower;
      }

      // Zwicker / von Bismarck Bark-weighted sharpness proxy
      final z = _hzToBark(freq);
      final gZ = z <= 16.0 ? 1.0 : 0.066 * math.exp(0.171 * z);
      final loudnessProxy = math.sqrt(aBinPower);
      sharpnessNum += loudnessProxy * gZ * z;
      sharpnessDen += loudnessProxy;

      if (freq >= 120 && freq <= 800) {
        lowRoadBroadbandEnergy += broadbandRaw;
      } else if (freq >= 2000 && freq <= 7000) {
        sprayBroadbandEnergy += broadbandRaw;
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
    bool isEv = false,
    bool isHybrid = false,
  }) {
    // Convert A-weighted RMS power to approximate dB(A) SPL
    // Typical smartphone mic: 0 dBFS ≈ 96–100 dB SPL
    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final dbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // Operating-state physics conditioning (arXiv:2610.32310 + acoustic scaling laws):
    // - At 0 mph (parked/idle): Tire rolling noise is physically 0; aero wind is ~0.
    // - Tire/Road scales ~v^1.5 in RMS amplitude (v^3 in intensity) from 1.5 -> 35 mph.
    // - Wind (aero) is negligible below 20 mph and ramps steeply (~v^2.5) from 20 -> 75 mph.
    // - Powertrain scales with accel load (gForce); EVs have no ICE idle rumble and
    //   depend primarily on tonal motor/inverter whine + torque load.
    double tireWeight = 1.0;
    double engineWeight = isEv ? 0.85 : (isHybrid ? 0.95 : 1.15);
    double windWeight = 1.15;

    if (speedMph != null) {
      if (speedMph < 1.5) {
        // Stationary: wheels aren't rolling, no vehicle-induced aerodynamic wind
        tireWeight = 0.0;
        windWeight = isEv ? 0.20 : 0.05;
        engineWeight = isEv ? 0.80 : 1.50;
      } else {
        final rollingFactor =
            math.pow(((speedMph - 1.5) / 28.5).clamp(0.05, 1.0), 0.75).toDouble();
        final aeroFactor = speedMph <= 20.0
            ? 0.08
            : (0.08 +
                0.92 *
                    math.pow(((speedMph - 20.0) / 55.0).clamp(0.0, 1.0), 1.8));
        final loadFactor = isEv
            ? (0.65 + gForce.clamp(0.0, 0.6) * 2.4)
            : (0.90 + gForce.clamp(0.0, 0.6) * 1.9);
        tireWeight *= rollingFactor;
        engineWeight *= loadFactor;
        windWeight *= aeroFactor;
      }
    }

    final tireAdj = math.sqrt(math.max(tireEnergy, 1e-15)) * tireWeight;
    final engineAdj = math.sqrt(math.max(engineEnergy, 1e-15)) * engineWeight;
    final windAdj = math.sqrt(math.max(windEnergy, 1e-15)) * windWeight;
    final bandSum = tireAdj + engineAdj + windAdj;

    final breakdown = bandSum > 1e-15
        ? FrequencyBreakdown(
            tireRoadPct: (tireAdj / bandSum) * 100.0,
            enginePct: (engineAdj / bandSum) * 100.0,
            windPct: (windAdj / bandSum) * 100.0,
          )
        : const FrequencyBreakdown(
            tireRoadPct: 0.0,
            enginePct: 100.0,
            windPct: 0.0,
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
