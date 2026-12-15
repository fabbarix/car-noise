import 'dart:math' as math;
import 'dart:typed_data';

import '../models/car_profile.dart';

class DspFrameResult {
  const DspFrameResult({
    required this.dbA,
    required this.breakdown,
    required this.isVoiceDetected,
    required this.speechConfidence,
  });

  final double dbA;
  final FrequencyBreakdown breakdown;
  final bool isVoiceDetected;
  final double speechConfidence;
}

/// Pure-Dart on-device acoustic analyzer for 16 kHz mono 16-bit PCM frames.
/// Computes A-weighted dB(A), 3-band spectral mix (Tire/Road, Engine, Wind),
/// and speech/voice activity detection (VAD) to exclude people speaking.
class AcousticDsp {
  static const int sampleRate = 16000;
  static const int fftSize = 256;

  // Rolling baseline for speech modulation detection
  double _rollingMidEnergy = 1e-6;
  int _voiceHoldFrames = 0;

  void reset() {
    _rollingMidEnergy = 1e-6;
    _voiceHoldFrames = 0;
  }

  /// Processes a raw PCM16 little-endian byte buffer and returns acoustic metrics.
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

    final byteData = ByteData.sublistView(bytes);
    final re = Float64List(fftSize);
    final im = Float64List(fftSize);

    // Take the most recent 256 samples with a Hann window
    final start = sampleCount - fftSize;
    for (int i = 0; i < fftSize; i++) {
      final raw = byteData.getInt16((start + i) * 2, Endian.little);
      final normalized = raw / 32768.0;
      final window = 0.5 * (1.0 - math.cos(2.0 * math.pi * i / (fftSize - 1)));
      re[i] = normalized * window;
    }

    _fftInPlace(re, im);

    // Frequency resolution: 16000 / 256 = 62.5 Hz per bin
    const double binHz = sampleRate / fftSize;
    final half = fftSize ~/ 2;

    double aWeightedPower = 0.0;
    double lowEnergy = 1e-9;   // 20–250 Hz (Tire/Road rumble)
    double midEnergy = 1e-9;   // 250–2000 Hz (Engine/Drivetrain)
    double highEnergy = 1e-9;  // 2000–8000 Hz (Wind/Aero)

    double speechBandEnergy = 1e-9; // 300–3400 Hz
    double totalEnergy = 1e-9;
    double logSpeechMagSum = 0.0;
    int speechBins = 0;

    for (int k = 1; k < half; k++) {
      final freq = k * binHz;
      final magSq = (re[k] * re[k] + im[k] * im[k]) / (fftSize * fftSize);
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

    // Convert A-weighted RMS power to approximate dB(A) SPL
    // Typical smartphone mic: 0 dBFS ≈ 96–100 dB SPL
    final aRms = math.sqrt(math.max(aWeightedPower, 1e-12));
    final dbFs = 20.0 * (math.log(aRms) / math.ln10);
    final dbA = (dbFs + 98.0 + calibrationOffsetDb).clamp(32.0, 105.0);

    // 3-band perceptual shares (scaled mildly so bass rumble doesn't swamp display)
    final lowAdj = math.sqrt(lowEnergy) * 0.72;
    final midAdj = math.sqrt(midEnergy) * 1.05;
    final highAdj = math.sqrt(highEnergy) * 1.15;
    final bandSum = lowAdj + midAdj + highAdj;

    final breakdown = FrequencyBreakdown(
      tireRoadPct: (lowAdj / bandSum) * 100.0,
      enginePct: (midAdj / bandSum) * 100.0,
      windPct: (highAdj / bandSum) * 100.0,
    );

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

    // Combine indicators into a 0..1 speech confidence
    double confidence = 0.0;
    if (dbA > 50.0 && speechRatio > 0.42) confidence += 0.35;
    if (spectralFlatness < 0.32) confidence += 0.35;
    if (burstRatio > 2.2) confidence += 0.30;

    final detectedNow = confidence >= 0.65;
    if (detectedNow) {
      _voiceHoldFrames = 6; // Hold gate for ~0.6s to cover inter-syllable gaps
    } else if (_voiceHoldFrames > 0) {
      _voiceHoldFrames--;
    }

    return DspFrameResult(
      dbA: dbA,
      breakdown: breakdown,
      isVoiceDetected: _voiceHoldFrames > 0,
      speechConfidence: confidence.clamp(0.0, 1.0),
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
