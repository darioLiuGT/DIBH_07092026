import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/micro_breathing_core.dart';

class FusedAngleTracker {
  FusedAngleTracker({this.recentWindowSize = 20});

  final int recentWindowSize;
  final List<double> _recentAnglesDeg = [];

  double accX = 0.0;
  double accY = 0.0;
  double accZ = 0.0;
  double gyroX = 0.0;
  double gyroY = 0.0;
  double gyroZ = 0.0;
  double accBreathAngleRad = 0.0;
  double fusedBreathAngleRad = 0.0;
  double smoothedAngleVelocityDegS = 0.0;

  DateTime? _lastFusionTime;
  DateTime? _lastAngleSampleTime;
  double _previousSignedAngleDeg = 0.0;

  void reset() {
    accX = 0.0;
    accY = 0.0;
    accZ = 0.0;
    gyroX = 0.0;
    gyroY = 0.0;
    gyroZ = 0.0;
    accBreathAngleRad = 0.0;
    fusedBreathAngleRad = 0.0;
    smoothedAngleVelocityDegS = 0.0;
    _lastFusionTime = null;
    _lastAngleSampleTime = null;
    _previousSignedAngleDeg = 0.0;
    _recentAnglesDeg.clear();
  }

  void updateAccelerometer(AccelerometerEvent event) {
    accX = event.x;
    accY = event.y;
    accZ = event.z;
  }

  void updateGyroscope({
    required GyroscopeEvent event,
    required String fusionAxis,
    required bool invertSign,
  }) {
    gyroX = event.x;
    gyroY = event.y;
    gyroZ = event.z;

    final DateTime now = DateTime.now();
    final double gyroRate = gyroscopeRateOnBreathAxis(
      fusionAxis: fusionAxis,
      event: event,
    );

    if (_lastFusionTime == null) {
      _lastFusionTime = now;
      accBreathAngleRad = accelerometerBreathAngleRad(
        fusionAxis: fusionAxis,
        accX: accX,
        accY: accY,
        accZ: accZ,
      );
      fusedBreathAngleRad = accBreathAngleRad;
      _pushAngle(signedAngleDeg(invertSign));
      return;
    }

    final double dt = now.difference(_lastFusionTime!).inMicroseconds / 1e6;
    _lastFusionTime = now;
    if (dt <= 0 || dt > 0.1) return;

    accBreathAngleRad = accelerometerBreathAngleRad(
      fusionAxis: fusionAxis,
      accX: accX,
      accY: accY,
      accZ: accZ,
    );
    fusedBreathAngleRad =
        0.98 * (fusedBreathAngleRad + gyroRate * dt) + 0.02 * accBreathAngleRad;

    final double angleDeg = signedAngleDeg(invertSign);
    _updateVelocity(angleDeg, now);
    _pushAngle(angleDeg);
  }

  void _updateVelocity(double angleDeg, DateTime now) {
    if (_lastAngleSampleTime == null) {
      _lastAngleSampleTime = now;
      _previousSignedAngleDeg = angleDeg;
      return;
    }

    final double dt =
        now.difference(_lastAngleSampleTime!).inMicroseconds / 1e6;
    _lastAngleSampleTime = now;
    if (dt <= 0 || dt > 0.1) return;

    final double rawVelocity = (angleDeg - _previousSignedAngleDeg) / dt;
    _previousSignedAngleDeg = angleDeg;
    smoothedAngleVelocityDegS =
        0.60 * smoothedAngleVelocityDegS + 0.40 * rawVelocity;
  }

  void _pushAngle(double angleDeg) {
    _recentAnglesDeg.add(angleDeg);
    if (_recentAnglesDeg.length > recentWindowSize) {
      _recentAnglesDeg.removeAt(0);
    }
  }

  double signedAngleDeg(bool invertSign) =>
      radToDeg(invertSign ? -fusedBreathAngleRad : fusedBreathAngleRad);

  double get recentMeanAngleDeg => meanOf(_recentAnglesDeg);

  double get recentVarianceDeg => stdDevOf(_recentAnglesDeg);

  double get gyroMagnitude =>
      sqrt(gyroX * gyroX + gyroY * gyroY + gyroZ * gyroZ);

  bool get hasRecentWindow => _recentAnglesDeg.length >= 5;
}

class HapticPulseController {
  static const int _pulseDurationMs = 80;

  bool hasAmplitudeControl = false;
  bool hasCustomVibrationSupport = false;
  Timer? _pulseTimer;
  bool _running = false;

  Future<void> initialize() async {
    try {
      hasAmplitudeControl = await Vibration.hasAmplitudeControl();
      hasCustomVibrationSupport = await Vibration.hasCustomVibrationsSupport();
    } catch (_) {
      hasAmplitudeControl = false;
      hasCustomVibrationSupport = false;
    }
  }

  Future<void> preview({
    required int amplitude,
    required double pitchHz,
  }) async {
    await _emitPulse(amplitude: amplitude);
    if (pitchHz > 0) {
      await Future<void>.delayed(
        Duration(milliseconds: pulsePeriodMsFromPitchHz(pitchHz)),
      );
    }
  }

  Future<void> start({required int amplitude, required double pitchHz}) async {
    if (_running) return;
    _running = true;
    await _emitPulse(amplitude: amplitude);
    _pulseTimer = Timer.periodic(
      Duration(milliseconds: pulsePeriodMsFromPitchHz(pitchHz)),
      (_) => unawaited(_emitPulse(amplitude: amplitude)),
    );
  }

  Future<void> stop({bool cancelActivePulse = true}) async {
    _running = false;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    if (cancelActivePulse) {
      await Vibration.cancel();
    }
  }

  Future<void> _emitPulse({required int amplitude}) async {
    try {
      if (hasCustomVibrationSupport) {
        if (hasAmplitudeControl) {
          await Vibration.vibrate(
            pattern: [0, _pulseDurationMs],
            intensities: [0, amplitude],
          );
        } else {
          await Vibration.vibrate(duration: _pulseDurationMs);
        }
      } else {
        await Vibration.vibrate(duration: _pulseDurationMs);
      }

      if (amplitude >= 200) {
        await HapticFeedback.heavyImpact();
      } else if (amplitude >= 140) {
        await HapticFeedback.mediumImpact();
      } else {
        await HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }
}

class HoldToneController {
  static const int _sampleRate = 44100;
  static const int _fadeDurationMs = 14;

  final AudioPlayer _holdPlayer = AudioPlayer(playerId: 'dibh-hold-tone');
  final AudioPlayer _alertPlayer = AudioPlayer(playerId: 'dibh-dropout-alert');
  final AudioPlayer _warningPlayer = AudioPlayer(
    playerId: 'dibh-stability-warning',
  );

  String? _cachedTonePath;
  int? _cachedPitchKey;
  String? _cachedAlertPath;
  int? _cachedAlertPitchKey;
  String? _cachedWarningPath;
  int? _cachedWarningPitchKey;
  bool _warningLoopActive = false;
  double? _activeHoldPitchHz;
  bool _resumeHoldToneAfterWarning = false;

  Future<void> start({required double pitchHz}) async {
    final String tonePath = await _ensureToneFile(pitchHz: pitchHz);
    _activeHoldPitchHz = pitchHz;
    if (_warningLoopActive) {
      _resumeHoldToneAfterWarning = true;
      return;
    }

    try {
      await _alertPlayer.stop();
      await _holdPlayer.stop();
      await _holdPlayer.setReleaseMode(ReleaseMode.loop);
      await _holdPlayer.setVolume(0.85);
      await _holdPlayer.setSourceDeviceFile(tonePath, mimeType: 'audio/wav');
      await _holdPlayer.resume();
    } catch (error) {
      debugPrint('Hold tone start failed: $error');
    }
  }

  Future<void> stop() async {
    _activeHoldPitchHz = null;
    _resumeHoldToneAfterWarning = false;
    try {
      await _holdPlayer.stop();
    } catch (error) {
      debugPrint('Hold tone stop failed: $error');
    }
  }

  Future<void> playDropoutAlert({required double pitchHz}) async {
    final String alertPath = await _ensureAlertFile(pitchHz: pitchHz);

    try {
      await _alertPlayer.stop();
      await _alertPlayer.setReleaseMode(ReleaseMode.stop);
      await _alertPlayer.setVolume(1.0);
      await _alertPlayer.setSourceDeviceFile(alertPath, mimeType: 'audio/wav');
      await _alertPlayer.resume();
    } catch (error) {
      debugPrint('Dropout alert failed: $error');
    }
  }

  Future<void> playStabilityWarningAlert({required double pitchHz}) async {
    final String warningPath = await _ensureWarningFile(pitchHz: pitchHz);

    try {
      _warningLoopActive = false;
      await _warningPlayer.stop();
      await _warningPlayer.setReleaseMode(ReleaseMode.stop);
      await _warningPlayer.setVolume(1.0);
      await _warningPlayer.setSourceDeviceFile(
        warningPath,
        mimeType: 'audio/wav',
      );
      await _warningPlayer.resume();
    } catch (error) {
      debugPrint('Stability warning alert failed: $error');
    }
  }

  Future<void> startStabilityWarningLoop({required double pitchHz}) async {
    final String warningPath = await _ensureWarningFile(pitchHz: pitchHz);
    final int pitchKey = (pitchHz.clamp(1.0, 20.0).toDouble() * 10).round();
    if (_warningLoopActive && _cachedWarningPitchKey == pitchKey) {
      return;
    }

    try {
      _resumeHoldToneAfterWarning = _activeHoldPitchHz != null;
      if (_resumeHoldToneAfterWarning) {
        await _holdPlayer.stop();
      }
      await _warningPlayer.stop();
      await _warningPlayer.setReleaseMode(ReleaseMode.loop);
      await _warningPlayer.setVolume(1.0);
      await _warningPlayer.setSourceDeviceFile(
        warningPath,
        mimeType: 'audio/wav',
      );
      await _warningPlayer.resume();
      _warningLoopActive = true;
    } catch (error) {
      debugPrint('Stability warning loop start failed: $error');
    }
  }

  Future<void> stopStabilityWarningLoop() async {
    if (!_warningLoopActive) return;
    try {
      await _warningPlayer.stop();
      final double? resumePitchHz = _resumeHoldToneAfterWarning
          ? _activeHoldPitchHz
          : null;
      _resumeHoldToneAfterWarning = false;
      if (resumePitchHz != null) {
        final String tonePath = await _ensureToneFile(pitchHz: resumePitchHz);
        await _holdPlayer.stop();
        await _holdPlayer.setReleaseMode(ReleaseMode.loop);
        await _holdPlayer.setVolume(0.85);
        await _holdPlayer.setSourceDeviceFile(tonePath, mimeType: 'audio/wav');
        await _holdPlayer.resume();
      }
    } catch (error) {
      debugPrint('Stability warning loop stop failed: $error');
    } finally {
      _warningLoopActive = false;
    }
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _alertPlayer.stop();
      _warningLoopActive = false;
      await _warningPlayer.stop();
      await _holdPlayer.dispose();
      await _alertPlayer.dispose();
      await _warningPlayer.dispose();
    } catch (error) {
      debugPrint('Hold tone dispose failed: $error');
    }
  }

  Future<String> _ensureToneFile({required double pitchHz}) async {
    final int pitchKey = (pitchHz.clamp(1.0, 20.0).toDouble() * 10).round();
    if (_cachedTonePath != null &&
        _cachedPitchKey == pitchKey &&
        File(_cachedTonePath!).existsSync()) {
      return _cachedTonePath!;
    }

    final Directory directory = await getTemporaryDirectory();
    final File file = File('${directory.path}/dibh_hold_tone_$pitchKey.wav');
    if (!file.existsSync()) {
      await file.writeAsBytes(_buildWaveFile(pitchHz: pitchHz), flush: true);
    }

    _cachedTonePath = file.path;
    _cachedPitchKey = pitchKey;
    return file.path;
  }

  Future<String> _ensureAlertFile({required double pitchHz}) async {
    final int pitchKey = (pitchHz.clamp(1.0, 20.0).toDouble() * 10).round();
    if (_cachedAlertPath != null &&
        _cachedAlertPitchKey == pitchKey &&
        File(_cachedAlertPath!).existsSync()) {
      return _cachedAlertPath!;
    }

    final Directory directory = await getTemporaryDirectory();
    final File file = File(
      '${directory.path}/dibh_dropout_alert_$pitchKey.wav',
    );
    if (!file.existsSync()) {
      await file.writeAsBytes(
        _buildAlertWaveFile(pitchHz: pitchHz),
        flush: true,
      );
    }

    _cachedAlertPath = file.path;
    _cachedAlertPitchKey = pitchKey;
    return file.path;
  }

  Future<String> _ensureWarningFile({required double pitchHz}) async {
    final int pitchKey = (pitchHz.clamp(1.0, 20.0).toDouble() * 10).round();
    if (_cachedWarningPath != null &&
        _cachedWarningPitchKey == pitchKey &&
        File(_cachedWarningPath!).existsSync()) {
      return _cachedWarningPath!;
    }

    final Directory directory = await getTemporaryDirectory();
    final File file = File(
      '${directory.path}/dibh_stability_warning_$pitchKey.wav',
    );
    if (!file.existsSync()) {
      await file.writeAsBytes(
        _buildWarningWaveFile(pitchHz: pitchHz),
        flush: true,
      );
    }

    _cachedWarningPath = file.path;
    _cachedWarningPitchKey = pitchKey;
    return file.path;
  }

  Uint8List _buildWaveFile({required double pitchHz}) {
    final double safePitch = pitchHz.clamp(1.0, 20.0).toDouble();
    final double firstToneHz = 360.0 + safePitch * 28.0;
    final double secondToneHz = firstToneHz * 1.28;
    final List<int> samples = <int>[];

    _appendTone(
      samples,
      frequencyHz: firstToneHz,
      durationMs: 180,
      amplitude: 0.34,
    );
    _appendSilence(samples, durationMs: 110);
    _appendTone(
      samples,
      frequencyHz: secondToneHz,
      durationMs: 180,
      amplitude: 0.28,
    );
    _appendSilence(samples, durationMs: 530);

    return _encodeWave(samples);
  }

  Uint8List _buildAlertWaveFile({required double pitchHz}) {
    final double safePitch = pitchHz.clamp(1.0, 20.0).toDouble();
    final double baseHz = 720.0 + safePitch * 36.0;
    final List<int> samples = <int>[];

    _appendTone(samples, frequencyHz: baseHz, durationMs: 130, amplitude: 0.78);
    _appendSilence(samples, durationMs: 40);
    _appendTone(
      samples,
      frequencyHz: baseHz * 1.18,
      durationMs: 150,
      amplitude: 0.72,
    );
    _appendSilence(samples, durationMs: 50);
    _appendTone(
      samples,
      frequencyHz: baseHz * 1.36,
      durationMs: 220,
      amplitude: 0.68,
    );
    _appendSilence(samples, durationMs: 80);

    return _encodeWave(samples);
  }

  Uint8List _buildWarningWaveFile({required double pitchHz}) {
    final double safePitch = pitchHz.clamp(1.0, 20.0).toDouble();
    final double baseHz = 780.0 + safePitch * 30.0;
    final List<int> samples = <int>[];

    _appendTone(samples, frequencyHz: baseHz, durationMs: 120, amplitude: 1.0);
    _appendSilence(samples, durationMs: 70);
    _appendTone(
      samples,
      frequencyHz: baseHz * 1.18,
      durationMs: 125,
      amplitude: 0.96,
    );
    _appendSilence(samples, durationMs: 90);
    _appendTone(
      samples,
      frequencyHz: baseHz * 1.34,
      durationMs: 140,
      amplitude: 0.92,
    );
    _appendSilence(samples, durationMs: 180);

    return _encodeWave(samples);
  }

  void _appendTone(
    List<int> samples, {
    required double frequencyHz,
    required int durationMs,
    required double amplitude,
  }) {
    final int sampleCount = (_sampleRate * durationMs / 1000).round();
    final int fadeSamples = max(
      1,
      (_sampleRate * _fadeDurationMs / 1000).round(),
    );
    for (int i = 0; i < sampleCount; i += 1) {
      double envelope = 1.0;
      if (i < fadeSamples) {
        envelope = i / fadeSamples;
      } else if (i >= sampleCount - fadeSamples) {
        envelope = (sampleCount - i - 1) / fadeSamples;
      }
      envelope = envelope.clamp(0.0, 1.0);

      final double waveform =
          sin(2 * pi * frequencyHz * i / _sampleRate) * amplitude * envelope;
      samples.add((waveform * 32767).round().clamp(-32767, 32767));
    }
  }

  void _appendSilence(List<int> samples, {required int durationMs}) {
    final int sampleCount = (_sampleRate * durationMs / 1000).round();
    samples.addAll(List<int>.filled(sampleCount, 0));
  }

  Uint8List _encodeWave(List<int> samples) {
    final int dataLength = samples.length * 2;
    final ByteData bytes = ByteData(44 + dataLength);

    void writeAscii(int offset, String value) {
      for (int i = 0; i < value.length; i += 1) {
        bytes.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataLength, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, 1, Endian.little);
    bytes.setUint32(24, _sampleRate, Endian.little);
    bytes.setUint32(28, _sampleRate * 2, Endian.little);
    bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    bytes.setUint32(40, dataLength, Endian.little);

    for (int i = 0; i < samples.length; i += 1) {
      bytes.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return bytes.buffer.asUint8List();
  }
}
