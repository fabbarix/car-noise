import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

/// On-device neural voice separator powered by DTLN (`model_1.onnx`, MIT license).
///
/// Estimates a 257-bin frequency-domain speech mask M[k] in [0, 1] at 16 kHz
/// (512-sample FFT, 128-sample hop). Subtracting the speech mask via (1 - M[k])
/// recovers the underlying car cabin noise spectrum so dB(A) and 3-band
/// measurements can continue accurately even while people are speaking.
class VoiceSubtractorService {
  static const String modelAssetPath = 'assets/models/dtln_model_1.onnx';
  static const int sampleRate = 16000;
  static const int blockLen = 512;
  static const int blockShift = 128;
  static const int numBins = (blockLen ~/ 2) + 1; // 257 bins (0..8000 Hz)
  static const int _stateElements = 1 * 2 * 128 * 2; // [1, 2, 128, 2] = 512 floats

  final OnnxRuntime _ort = OnnxRuntime();
  OrtSession? _session;
  OrtValue? _stateTensor;
  String _magInputName = 'input_2';
  String _stateInputName = 'input_3';
  String _maskOutputName = 'activation';
  String _stateOutputName = 'tf_op_layer_stack_2';

  bool _isReady = false;
  bool _isDisposed = false;

  // Rolling 512-sample PCM buffer normalized to [-1.0, 1.0]
  final Float32List _inBuffer = Float32List(blockLen);
  final Float64List _fftRe = Float64List(blockLen);
  final Float64List _fftIm = Float64List(blockLen);
  final Float32List _magInput = Float32List(numBins);

  bool get isReady => _isReady;

  Future<bool> initialize() async {
    if (_isReady) return true;
    if (_isDisposed) return false;
    try {
      _session = await _ort.createSessionFromAsset(
        modelAssetPath,
        options: OrtSessionOptions(
          intraOpNumThreads: 1,
          interOpNumThreads: 1,
          // Prevent Arm SME / KleidiAI SIGILL crashes on modern ARM64 (Pixel Tensor) in ORT 1.28
          sessionConfigs: const {'mlas.disable_kleidiai': '1'},
        ),
      );
      if (_session!.inputNames.length >= 2) {
        _magInputName = _session!.inputNames[0];
        _stateInputName = _session!.inputNames[1];
      }
      if (_session!.outputNames.length >= 2) {
        _maskOutputName = _session!.outputNames[0];
        _stateOutputName = _session!.outputNames[1];
      }
      _stateTensor = await OrtValue.fromList(
        Float32List(_stateElements),
        [1, 2, 128, 2],
      );
      _isReady = true;
      return true;
    } catch (e) {
      debugPrint('VoiceSubtractorService: failed to initialize DTLN ($e)');
      _isReady = false;
      return false;
    }
  }

  Future<void> reset() async {
    _inBuffer.fillRange(0, _inBuffer.length, 0.0);
    if (_isReady && !_isDisposed) {
      final oldState = _stateTensor;
      _stateTensor = await OrtValue.fromList(
        Float32List(_stateElements),
        [1, 2, 128, 2],
      );
      await oldState?.dispose();
    }
  }

  /// Feeds a 512-sample (32 ms) PCM16 little-endian frame into the rolling buffer.
  ///
  /// When [estimateSpeechMask] is true (Silero VAD detected speech), runs DTLN
  /// across the 4 hops (128 samples each) and returns the averaged 257-bin
  /// speech mask M[k] in [0.0, 1.0] to subtract from the cabin spectrum.
  /// When false, simply updates the rolling buffer at zero ONNX cost and returns null.
  Future<Float32List?> process512Frame(
    Uint8List pcm512Bytes, {
    required bool estimateSpeechMask,
  }) async {
    if (pcm512Bytes.length < blockLen * 2) return null;

    final bd = ByteData.sublistView(pcm512Bytes);

    if (!estimateSpeechMask || !_isReady || _session == null || _stateTensor == null) {
      // Keep rolling 512-sample buffer warm at zero inference cost
      for (int i = 0; i < blockLen; i++) {
        _inBuffer[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
      }
      return null;
    }

    // Run 4 hops of 128 samples across this 512-sample frame and average the mask
    final avgMask = Float32List(numBins);
    int validHops = 0;

    for (int hop = 0; hop < blockLen ~/ blockShift; hop++) {
      // Shift rolling buffer left by 128 samples
      _inBuffer.setRange(0, blockLen - blockShift, _inBuffer, blockShift);
      final baseSample = hop * blockShift;
      for (int i = 0; i < blockShift; i++) {
        _inBuffer[blockLen - blockShift + i] =
            bd.getInt16((baseSample + i) * 2, Endian.little) / 32768.0;
      }

      final mask = await _inferHop();
      if (mask != null) {
        for (int k = 0; k < numBins; k++) {
          avgMask[k] += mask[k];
        }
        validHops++;
      }
    }

    if (validHops == 0) return null;
    final inv = 1.0 / validHops;
    for (int k = 0; k < numBins; k++) {
      avgMask[k] = (avgMask[k] * inv).clamp(0.0, 0.95);
    }
    return avgMask;
  }

  Future<Float32List?> _inferHop() async {
    final session = _session;
    final state = _stateTensor;
    if (session == null || state == null || _isDisposed) return null;

    // 512-point rectangular FFT matching DTLN's np.abs(np.fft.rfft(in_buffer))
    for (int i = 0; i < blockLen; i++) {
      _fftRe[i] = _inBuffer[i];
      _fftIm[i] = 0.0;
    }
    _fftInPlace(_fftRe, _fftIm);

    for (int k = 0; k < numBins; k++) {
      _magInput[k] = math.sqrt(_fftRe[k] * _fftRe[k] + _fftIm[k] * _fftIm[k]);
    }

    OrtValue? magTensor;
    try {
      magTensor = await OrtValue.fromList(
        Float32List.fromList(_magInput),
        [1, 1, numBins],
      );
      final outputs = await session.run({
        _magInputName: magTensor,
        _stateInputName: state,
      });

      final maskTensor = outputs[_maskOutputName];
      final nextState = outputs[_stateOutputName];
      Float32List? mask;
      if (maskTensor != null) {
        final flat = await maskTensor.asFlattenedList();
        if (flat.length >= numBins) {
          mask = Float32List(numBins);
          for (int k = 0; k < numBins; k++) {
            mask[k] = (flat[k] as num).toDouble().clamp(0.0, 1.0);
          }
        }
        await maskTensor.dispose();
      }
      if (nextState != null) {
        final oldState = _stateTensor;
        _stateTensor = nextState;
        await oldState?.dispose();
      }
      return mask;
    } catch (e) {
      debugPrint('VoiceSubtractorService: DTLN inference error ($e)');
      return null;
    } finally {
      await magTensor?.dispose();
    }
  }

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

  Future<void> dispose() async {
    _isDisposed = true;
    _isReady = false;
    final st = _stateTensor;
    final sess = _session;
    _stateTensor = null;
    _session = null;
    await st?.dispose();
    await sess?.close();
  }
}
