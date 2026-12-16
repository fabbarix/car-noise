import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

class VadFrameDecision {
  const VadFrameDecision({
    required this.pcmBytes,
    required this.isSpeech,
    required this.probability,
  });

  final Uint8List pcmBytes;
  final bool isSpeech;
  final double probability;
}

/// On-device neural Voice Activity Detection powered by Silero VAD v5 (ONNX Runtime).
///
/// Processes 16 kHz mono 16-bit PCM in 512-sample (32 ms) frames with the official
/// 64-sample context window and [2, 1, 128] recurrent LSTM state. Tuned with
/// hysteresis and minimum-duration gating specifically for noisy car cabins so
/// road rumble, engine harmonics, HVAC, and bumps do not false-trigger speech.
class SileroVadService {
  static const String modelAssetPath = 'assets/models/silero_vad.onnx';
  static const int sampleRate = 16000;
  static const int windowSamples = 512; // 32 ms at 16 kHz
  static const int contextSamples = 64; // Silero VAD v5 context prefix
  static const int frameBytes = windowSamples * 2;
  static const int _stateElements = 2 * 1 * 128;

  // Car-cabin tuned state machine thresholds
  static const double positiveThreshold = 0.65;
  static const double negativeThreshold = 0.45;
  static const int minSpeechFrames = 3; // ~96 ms consecutive speech to confirm
  static const int redemptionFrames = 10; // ~320 ms hold across syllable pauses

  final OnnxRuntime _ort = OnnxRuntime();
  OrtSession? _session;
  OrtValue? _srTensor;
  OrtValue? _stateTensor;

  bool _isReady = false;
  bool _isDisposed = false;

  // Audio framing & Silero v5 context buffer
  Uint8List _leftoverBytes = Uint8List(0);
  final Float32List _context = Float32List(contextSamples);
  final Float32List _inputBuffer = Float32List(contextSamples + windowSamples);

  // Hysteresis state machine
  bool _inSpeech = false;
  int _consecutiveSpeechFrames = 0;
  int _silenceFramesSinceSpeech = 0;
  double _lastProbability = 0.0;

  bool get isReady => _isReady;
  bool get isSpeechActive => _inSpeech;
  double get lastProbability => _lastProbability;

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
      try {
        _srTensor = await OrtValue.fromList(Int64List.fromList([sampleRate]), []);
      } catch (_) {
        _srTensor = await OrtValue.fromList(Int64List.fromList([sampleRate]), [1]);
      }
      _stateTensor = await OrtValue.fromList(
        Float32List(_stateElements),
        [2, 1, 128],
      );
      _isReady = true;
      return true;
    } catch (e) {
      debugPrint('SileroVadService: failed to initialize ONNX model ($e)');
      _isReady = false;
      return false;
    }
  }

  Future<void> reset() async {
    _leftoverBytes = Uint8List(0);
    _context.fillRange(0, _context.length, 0.0);
    _inSpeech = false;
    _consecutiveSpeechFrames = 0;
    _silenceFramesSinceSpeech = 0;
    _lastProbability = 0.0;

    if (_isReady && !_isDisposed) {
      final oldState = _stateTensor;
      _stateTensor = await OrtValue.fromList(
        Float32List(_stateElements),
        [2, 1, 128],
      );
      await oldState?.dispose();
    }
  }

  /// Processes an arbitrary-sized PCM16 little-endian byte chunk into 512-sample
  /// (32 ms) Silero VAD v5 decisions.
  Future<List<VadFrameDecision>> processPcm16Chunk(Uint8List chunk) async {
    if (chunk.isEmpty) return const [];

    Uint8List buffer;
    if (_leftoverBytes.isEmpty) {
      buffer = chunk;
    } else {
      buffer = Uint8List(_leftoverBytes.length + chunk.length);
      buffer.setRange(0, _leftoverBytes.length, _leftoverBytes);
      buffer.setRange(_leftoverBytes.length, buffer.length, chunk);
    }

    final decisions = <VadFrameDecision>[];
    int offset = 0;

    while (offset + frameBytes <= buffer.length) {
      final frameSlice = Uint8List.fromList(
        buffer.sublist(offset, offset + frameBytes),
      );
      offset += frameBytes;

      if (!_isReady || _session == null || _stateTensor == null || _srTensor == null) {
        decisions.add(
          VadFrameDecision(
            pcmBytes: frameSlice,
            isSpeech: false,
            probability: 0.0,
          ),
        );
        continue;
      }

      final prob = await _inferFrame(frameSlice);
      _lastProbability = prob;
      final isSpeech = _updateStateMachine(prob);
      decisions.add(
        VadFrameDecision(
          pcmBytes: frameSlice,
          isSpeech: isSpeech,
          probability: prob,
        ),
      );
    }

    _leftoverBytes = offset < buffer.length
        ? Uint8List.fromList(buffer.sublist(offset))
        : Uint8List(0);
    return decisions;
  }

  Future<double> _inferFrame(Uint8List pcmBytes) async {
    final session = _session;
    final state = _stateTensor;
    final sr = _srTensor;
    if (session == null || state == null || sr == null || _isDisposed) {
      return 0.0;
    }

    // Assemble [context(64), currentFrame(512)] normalized to [-1.0, 1.0]
    _inputBuffer.setRange(0, contextSamples, _context);
    final bd = ByteData.sublistView(pcmBytes);
    for (int i = 0; i < windowSamples; i++) {
      _inputBuffer[contextSamples + i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    // Save tail 64 samples as context for the next frame
    _context.setRange(
      0,
      contextSamples,
      _inputBuffer,
      windowSamples,
    );

    OrtValue? inputTensor;
    Map<String, OrtValue>? outputs;
    try {
      inputTensor = await OrtValue.fromList(
        Float32List.fromList(_inputBuffer),
        [1, contextSamples + windowSamples],
      );

      outputs = await session.run({
        'input': inputTensor,
        'state': state,
        'sr': sr,
      });

      final probTensor = outputs['output'];
      final nextState = outputs['stateN'];
      double prob = 0.0;
      if (probTensor != null) {
        final flat = await probTensor.asFlattenedList();
        if (flat.isNotEmpty) {
          prob = (flat.first as num).toDouble().clamp(0.0, 1.0);
        }
        await probTensor.dispose();
      }
      if (nextState != null) {
        final oldState = _stateTensor;
        _stateTensor = nextState;
        await oldState?.dispose();
      }
      return prob;
    } catch (e) {
      debugPrint('SileroVadService: inference error ($e)');
      return 0.0;
    } finally {
      await inputTensor?.dispose();
    }
  }

  bool _updateStateMachine(double probability) {
    if (probability >= positiveThreshold) {
      _consecutiveSpeechFrames++;
      _silenceFramesSinceSpeech = 0;
      if (_consecutiveSpeechFrames >= minSpeechFrames) {
        _inSpeech = true;
      }
    } else if (probability < negativeThreshold) {
      _consecutiveSpeechFrames = 0;
      if (_inSpeech) {
        _silenceFramesSinceSpeech++;
        if (_silenceFramesSinceSpeech >= redemptionFrames) {
          _inSpeech = false;
          _silenceFramesSinceSpeech = 0;
        }
      }
    } else {
      // Between negativeThreshold and positiveThreshold: keep current state
      if (_inSpeech) {
        _silenceFramesSinceSpeech = 0;
      }
    }
    return _inSpeech;
  }

  /// Pure state-machine helper exposed for unit testing threshold & hysteresis logic.
  @visibleForTesting
  bool evaluateProbabilityForTest(double probability) {
    _lastProbability = probability;
    return _updateStateMachine(probability);
  }

  Future<void> dispose() async {
    _isDisposed = true;
    _isReady = false;
    final st = _stateTensor;
    final sr = _srTensor;
    final sess = _session;
    _stateTensor = null;
    _srTensor = null;
    _session = null;
    await st?.dispose();
    await sr?.dispose();
    await sess?.close();
  }
}
