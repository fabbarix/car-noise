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
  });

  final double dbA;
  final FrequencyBreakdown breakdown;
  final bool isVoiceDetected;
  final double speechConfidence;
  final bool voiceSubtracted;
}

class _FrameEnergy {
  const _FrameEnergy({
    required this.aWeightedPower,
    required this.lowEnergy,
    required this.midEnergy,
    required this.highEnergy,
    required this.isVoiceDetected,
    required this.speechConfidence,
  });

  final double aWeightedPower;
  final double lowEnergy;
  final double midEnergy;
  final double highEnergy;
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
  double _allLowSum = 0.0;
  double _allMidSum = 0.0;
  double _allHighSum = 0.0;
  double _cleanAPowerSum = 0.0;
  double _cleanLowSum = 0.0;
  double _cleanMidSum = 0.0;
  double _cleanHighSum = 0.0;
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
    _allLowSum = 0.0;
    _allMidSum = 0.0;
    _allHighSum = 0.0;
    _cleanAPowerSum = 0.0;
    _cleanLowSum = 0.0;
    _cleanMidSum = 0.0;
    _cleanHighSum = 0.0;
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
      _allLowSum += frame.lowEnergy;
      _allMidSum += frame.midEnergy;
      _allHighSum += frame.highEnergy;
      if (frameConfidence > _maxSpeechConfidence) {
        _maxSpeechConfidence = frameConfidence;
      }

      if (subtracted) {
        // Voice was neurally subtracted: include the cleaned cabin noise in average!
        _subtractedFrames++;
        _cleanFrames++;
        _cleanAPowerSum += frame.aWeightedPower;
        _cleanLowSum += frame.lowEnergy;
        _cleanMidSum += frame.midEnergy;
        _cleanHighSum += frame.highEnergy;
      } else if (frameVoice) {
        _voiceFrames++;
      } else {
        _cleanFrames++;
        _cleanAPowerSum += frame.aWeightedPower;
        _cleanLowSum += frame.lowEnergy;
        _cleanMidSum += frame.midEnergy;
        _cleanHighSum += frame.highEnergy;
      }

      if (_totalFrames >= targetFrames) {
        final mostlyVoice =
            forceVoice || _cleanFrames == 0 || (_voiceFrames > _totalFrames * 0.5);
        final denom = mostlyVoice ? _totalFrames : _cleanFrames;
        final meanAPower = (mostlyVoice ? _allAPowerSum : _cleanAPowerSum) / denom;
        final meanLow = (mostlyVoice ? _allLowSum : _cleanLowSum) / denom;
        final meanMid = (mostlyVoice ? _allMidSum : _cleanMidSum) / denom;
        final meanHigh = (mostlyVoice ? _allHighSum : _cleanHighSum) / denom;
        final hadSubtraction = _subtractedFrames > 0;

        results.add(
          _buildResult(
            aWeightedPower: meanAPower,
            lowEnergy: meanLow,
            midEnergy: meanMid,
            highEnergy: meanHigh,
            calibrationOffsetDb: calibrationOffsetDb,
            isVoiceDetected: mostlyVoice,
            speechConfidence: _maxSpeechConfidence,
            voiceSubtracted: hadSubtraction,
          ),
        );

        // Reset accumulators for next window while keeping leftover bytes
        _totalFrames = 0;
        _cleanFrames = 0;
        _voiceFrames = 0;
        _subtractedFrames = 0;
        _allAPowerSum = 0.0;
        _allLowSum = 0.0;
        _allMidSum = 0.0;
        _allHighSum = 0.0;
        _cleanAPowerSum = 0.0;
        _cleanLowSum = 0.0;
        _cleanMidSum = 0.0;
        _cleanHighSum = 0.0;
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
      lowEnergy: frame.lowEnergy,
      midEnergy: frame.midEnergy,
      highEnergy: frame.highEnergy,
      calibrationOffsetDb: calibrationOffsetDb,
      isVoiceDetected: frame.isVoiceDetected,
      speechConfidence: frame.speechConfidence,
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

    double aWeightedPower = 0.0;
    double lowEnergy = 1e-9; // 20–250 Hz (Tire/Road rumble)
    double midEnergy = 1e-9; // 250–2000 Hz (Engine/Drivetrain)
    double highEnergy = 1e-9; // 2000–8000 Hz (Wind/Aero)

    double speechBandEnergy = 1e-9; // 300–3400 Hz
    double totalEnergy = 1e-9;
    double logSpeechMagSum = 0.0;
    int speechBins = 0;

    for (int k = 1; k < half; k++) {
      final freq = k * binHz;
      double magSq = (re[k] * re[k] + im[k] * im[k]) * oneSidedHannNorm;
      if (speechMask257 != null) {
        final maskIdx = k * 2;
        if (maskIdx < speechMask257.length) {
          final cabinGain = 1.0 - speechMask257[maskIdx].clamp(0.0, 0.95);
          magSq *= cabinGain * cabinGain;
        }
      }
      totalEnergy += magSq;

      final aWeightLinear = _aWeightGainLinear(freq);
      aWeightedPower += magSq * aWeightLinear * aWeightLinear;

      if (freq < 250) {
        lowEnergy += magSq;
      } else if (freq < 2000) {
        midEnergy += magSq;
      } else {
        highEnergy += magSq;
      }

      if (freq >= 300 && freq <= 3400) {
        speechBandEnergy += magSq;
        logSpeechMagSum += math.log(math.max(magSq, 1e-12));
        speechBins++;
      }
    }

    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final frameDbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // Voice Activity Detection (Speech Rejection):
    // Speech concentrates harmonic energy in 300–3400 Hz with low spectral flatness
    // (peaky formants) and sharp short-term bursts above rolling cabin noise.
    final speechRatio = speechBandEnergy / totalEnergy;
    final geomMean = speechBins > 0 ? math.exp(logSpeechMagSum / speechBins) : 1e-12;
    final arithMean = speechBins > 0 ? speechBandEnergy / speechBins : 1e-12;
    final spectralFlatness = (geomMean / math.max(arithMean, 1e-12)).clamp(0.0, 1.0);

    final burstRatio = speechBandEnergy / math.max(_rollingMidEnergy, 1e-9);
    // Slowly adapt cabin floor when not bursting
    if (burstRatio < 2.4) {
      _rollingMidEnergy = _rollingMidEnergy * 0.94 + speechBandEnergy * 0.06;
    }

    double confidence = 0.0;
    if (frameDbA > 50.0 && speechRatio > 0.42) confidence += 0.35;
    if (spectralFlatness < 0.32) confidence += 0.35;
    if (burstRatio > 2.2) confidence += 0.30;

    final detectedNow = confidence >= 0.65;
    if (detectedNow) {
      _voiceHoldFrames = 36; // Hold gate for ~0.58s (36 * 16ms) across inter-syllable gaps
    } else if (_voiceHoldFrames > 0) {
      _voiceHoldFrames--;
    }

    return _FrameEnergy(
      aWeightedPower: aWeightedPower,
      lowEnergy: lowEnergy,
      midEnergy: midEnergy,
      highEnergy: highEnergy,
      isVoiceDetected: _voiceHoldFrames > 0,
      speechConfidence: confidence.clamp(0.0, 1.0),
    );
  }

  DspFrameResult _buildResult({
    required double aWeightedPower,
    required double lowEnergy,
    required double midEnergy,
    required double highEnergy,
    required double calibrationOffsetDb,
    required bool isVoiceDetected,
    required double speechConfidence,
    bool voiceSubtracted = false,
  }) {
    // Convert A-weighted RMS power to approximate dB(A) SPL
    // Typical smartphone mic: 0 dBFS ≈ 96–100 dB SPL
    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final dbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // 3-band perceptual shares (scaled mildly so bass rumble doesn't swamp display)
    final lowAdj = math.sqrt(math.max(lowEnergy, 1e-12)) * 0.72;
    final midAdj = math.sqrt(math.max(midEnergy, 1e-12)) * 1.05;
    final highAdj = math.sqrt(math.max(highEnergy, 1e-12)) * 1.15;
    final bandSum = lowAdj + midAdj + highAdj;

    final breakdown = FrequencyBreakdown(
      tireRoadPct: (lowAdj / bandSum) * 100.0,
      enginePct: (midAdj / bandSum) * 100.0,
      windPct: (highAdj / bandSum) * 100.0,
    );

    return DspFrameResult(
      dbA: dbA,
      breakdown: breakdown,
      isVoiceDetected: isVoiceDetected,
      speechConfidence: speechConfidence.clamp(0.0, 1.0),
      voiceSubtracted: voiceSubtracted,
    );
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
