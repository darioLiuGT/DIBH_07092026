import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:vibration/vibration.dart';

void main() {
  runApp(const DibhApp());
}

enum BreathPhase { idle, inhaling, holding, exhaling }

enum CalibrationStage { idle, inhale, hold, exhale, complete }

const int defaultHoldStableRequiredMs = 350;
const int defaultHoldReentryStableRequiredMs = 120;
const double defaultHoldEntryVelocityThresholdDegS = 8.0;
const double defaultHoldReentryVelocityThresholdDegS = 14.0;
const double defaultHoldExitVarianceMultiplier = 1.5;
const int defaultHoldDropoutGraceMs = 220;
const int defaultMaximumHoldStableRequiredMs = 350;
const int defaultMaximumHoldExitRequiredMs = 260;
const double defaultMaximumHoldEntryVelocityThresholdDegS = 7.0;
const double defaultMaximumHoldCandidateVarianceThresholdDeg = 1.7;
const double defaultMaximumHoldBandToleranceFloorDeg = 4.5;
const double defaultMaximumHoldBandToleranceVarianceMultiplier = 4.5;
const double defaultMaximumHoldBandToleranceOffsetDeg = 2.0;
const double defaultMaximumHoldVarianceLimitFloorDeg = 2.4;
const double defaultMaximumHoldVarianceLimitVarianceMultiplier = 3.8;
const double defaultMaximumHoldVarianceLimitOffsetDeg = 1.0;
const String missionCompletePromptMessage =
    "You could optionally stop holding and finish today's session, but you can continue if you want to.";

double radToDeg(double radians) => radians * 180.0 / pi;

double meanOf(List<double> values) {
  if (values.isEmpty) return 0.0;
  return values.reduce((a, b) => a + b) / values.length;
}

double stdDevOf(List<double> values) {
  if (values.length < 2) return 0.0;
  final double mean = meanOf(values);
  final double variance =
      values.map((value) => pow(value - mean, 2)).reduce((a, b) => a + b) /
      values.length;
  return sqrt(variance);
}

double parsePositiveDouble(String value) {
  final double? parsed = double.tryParse(value.trim());
  if (parsed == null || parsed <= 0) {
    throw FormatException('Please enter a positive number.');
  }
  return parsed;
}

int parseIntInRange(String value, {required int min, required int max}) {
  final int? parsed = int.tryParse(value.trim());
  if (parsed == null || parsed < min || parsed > max) {
    throw FormatException('Please enter a value between $min and $max.');
  }
  return parsed;
}

double accelerometerBreathAngleRad({
  required String fusionAxis,
  required double accX,
  required double accY,
  required double accZ,
}) {
  switch (fusionAxis) {
    case 'X':
      return atan2(accY, accZ);
    case 'Y':
      return atan2(accX, accZ);
    case 'Z':
      return atan2(accY, accX);
    default:
      return atan2(accY, accZ);
  }
}

double gyroscopeRateOnBreathAxis({
  required String fusionAxis,
  required GyroscopeEvent event,
}) {
  switch (fusionAxis) {
    case 'X':
      return event.x;
    case 'Y':
      return event.y;
    case 'Z':
      return event.z;
    default:
      return event.x;
  }
}

int pulsePeriodMsFromPitchHz(double pitchHz) {
  final double safeHz = pitchHz.clamp(1.0, 20.0).toDouble();
  return (1000.0 / safeHz).round().clamp(50, 1000);
}

String formatSeconds(double seconds) => '${seconds.toStringAsFixed(2)} s';

String csvEscape(String value) => '"${value.replaceAll('"', '""')}"';

String safeFileToken(String value) {
  final String cleaned = value.trim().replaceAll(
    RegExp(r'[^A-Za-z0-9_-]+'),
    '_',
  );
  return cleaned
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
}

class UserRegistration {
  final String name;
  final String participantId;

  const UserRegistration({required this.name, required this.participantId});
}

class MaximumHoldTrialResult {
  final double durationSeconds;

  const MaximumHoldTrialResult({required this.durationSeconds});
}

class MaximumHoldThresholdSettings {
  final int holdStableRequiredMs;
  final int holdExitRequiredMs;
  final double holdEntryVelocityThresholdDegS;
  final double candidateVarianceThresholdDeg;
  final double bandToleranceFloorDeg;
  final double bandToleranceVarianceMultiplier;
  final double bandToleranceOffsetDeg;
  final double varianceLimitFloorDeg;
  final double varianceLimitVarianceMultiplier;
  final double varianceLimitOffsetDeg;

  const MaximumHoldThresholdSettings({
    required this.holdStableRequiredMs,
    required this.holdExitRequiredMs,
    required this.holdEntryVelocityThresholdDegS,
    required this.candidateVarianceThresholdDeg,
    required this.bandToleranceFloorDeg,
    required this.bandToleranceVarianceMultiplier,
    required this.bandToleranceOffsetDeg,
    required this.varianceLimitFloorDeg,
    required this.varianceLimitVarianceMultiplier,
    required this.varianceLimitOffsetDeg,
  });

  factory MaximumHoldThresholdSettings.defaults() {
    return const MaximumHoldThresholdSettings(
      holdStableRequiredMs: defaultMaximumHoldStableRequiredMs,
      holdExitRequiredMs: defaultMaximumHoldExitRequiredMs,
      holdEntryVelocityThresholdDegS:
          defaultMaximumHoldEntryVelocityThresholdDegS,
      candidateVarianceThresholdDeg:
          defaultMaximumHoldCandidateVarianceThresholdDeg,
      bandToleranceFloorDeg: defaultMaximumHoldBandToleranceFloorDeg,
      bandToleranceVarianceMultiplier:
          defaultMaximumHoldBandToleranceVarianceMultiplier,
      bandToleranceOffsetDeg: defaultMaximumHoldBandToleranceOffsetDeg,
      varianceLimitFloorDeg: defaultMaximumHoldVarianceLimitFloorDeg,
      varianceLimitVarianceMultiplier:
          defaultMaximumHoldVarianceLimitVarianceMultiplier,
      varianceLimitOffsetDeg: defaultMaximumHoldVarianceLimitOffsetDeg,
    );
  }
}

class TrialHoldStats {
  final double durationSeconds;
  final double minAngleDeg;
  final double maxAngleDeg;
  final double meanAngleDeg;
  final double stdDevDeg;

  const TrialHoldStats({
    required this.durationSeconds,
    required this.minAngleDeg,
    required this.maxAngleDeg,
    required this.meanAngleDeg,
    required this.stdDevDeg,
  });

  double get widthDeg => maxAngleDeg - minAngleDeg;
}

class PredeterminedSetupResult {
  final double averageMaximumHoldSeconds;
  final double targetHoldRatio;
  final double targetHoldSeconds;
  final int hapticAmplitude;
  final double hapticPitchHz;
  final int hapticPulsePeriodMs;
  final String fusionAxis;
  final bool invertFusionSign;
  final List<MaximumHoldTrialResult> trials;

  const PredeterminedSetupResult({
    required this.averageMaximumHoldSeconds,
    required this.targetHoldRatio,
    required this.targetHoldSeconds,
    required this.hapticAmplitude,
    required this.hapticPitchHz,
    required this.hapticPulsePeriodMs,
    required this.fusionAxis,
    required this.invertFusionSign,
    required this.trials,
  });

  PredeterminedSetupResult copyWith({
    double? averageMaximumHoldSeconds,
    double? targetHoldRatio,
    double? targetHoldSeconds,
    int? hapticAmplitude,
    double? hapticPitchHz,
    int? hapticPulsePeriodMs,
    String? fusionAxis,
    bool? invertFusionSign,
    List<MaximumHoldTrialResult>? trials,
  }) {
    return PredeterminedSetupResult(
      averageMaximumHoldSeconds:
          averageMaximumHoldSeconds ?? this.averageMaximumHoldSeconds,
      targetHoldRatio: targetHoldRatio ?? this.targetHoldRatio,
      targetHoldSeconds: targetHoldSeconds ?? this.targetHoldSeconds,
      hapticAmplitude: hapticAmplitude ?? this.hapticAmplitude,
      hapticPitchHz: hapticPitchHz ?? this.hapticPitchHz,
      hapticPulsePeriodMs: hapticPulsePeriodMs ?? this.hapticPulsePeriodMs,
      fusionAxis: fusionAxis ?? this.fusionAxis,
      invertFusionSign: invertFusionSign ?? this.invertFusionSign,
      trials: trials ?? this.trials,
    );
  }
}

class HoldCalibrationResult {
  final int inhaleSeconds;
  final int holdSeconds;
  final int exhaleSeconds;
  final double holdMinAngleDeg;
  final double holdMaxAngleDeg;
  final double holdEntryPaddingDeg;
  final double holdExitPaddingDeg;
  final double holdVarianceThresholdDeg;
  final double holdExitVarianceMultiplier;
  final double holdEntryVelocityThresholdDegS;
  final double holdReentryVelocityThresholdDegS;
  final int holdStableRequiredMs;
  final int holdReentryStableRequiredMs;
  final int dropoutGraceMs;
  final String fusionAxis;
  final bool invertFusionSign;
  final List<TrialHoldStats> trials;

  const HoldCalibrationResult({
    required this.inhaleSeconds,
    required this.holdSeconds,
    required this.exhaleSeconds,
    required this.holdMinAngleDeg,
    required this.holdMaxAngleDeg,
    required this.holdEntryPaddingDeg,
    required this.holdExitPaddingDeg,
    required this.holdVarianceThresholdDeg,
    required this.holdExitVarianceMultiplier,
    required this.holdEntryVelocityThresholdDegS,
    required this.holdReentryVelocityThresholdDegS,
    required this.holdStableRequiredMs,
    required this.holdReentryStableRequiredMs,
    required this.dropoutGraceMs,
    required this.fusionAxis,
    required this.invertFusionSign,
    required this.trials,
  });

  HoldCalibrationResult copyWith({
    int? inhaleSeconds,
    int? holdSeconds,
    int? exhaleSeconds,
    double? holdMinAngleDeg,
    double? holdMaxAngleDeg,
    double? holdEntryPaddingDeg,
    double? holdExitPaddingDeg,
    double? holdVarianceThresholdDeg,
    double? holdExitVarianceMultiplier,
    double? holdEntryVelocityThresholdDegS,
    double? holdReentryVelocityThresholdDegS,
    int? holdStableRequiredMs,
    int? holdReentryStableRequiredMs,
    int? dropoutGraceMs,
    String? fusionAxis,
    bool? invertFusionSign,
    List<TrialHoldStats>? trials,
  }) {
    return HoldCalibrationResult(
      inhaleSeconds: inhaleSeconds ?? this.inhaleSeconds,
      holdSeconds: holdSeconds ?? this.holdSeconds,
      exhaleSeconds: exhaleSeconds ?? this.exhaleSeconds,
      holdMinAngleDeg: holdMinAngleDeg ?? this.holdMinAngleDeg,
      holdMaxAngleDeg: holdMaxAngleDeg ?? this.holdMaxAngleDeg,
      holdEntryPaddingDeg: holdEntryPaddingDeg ?? this.holdEntryPaddingDeg,
      holdExitPaddingDeg: holdExitPaddingDeg ?? this.holdExitPaddingDeg,
      holdVarianceThresholdDeg:
          holdVarianceThresholdDeg ?? this.holdVarianceThresholdDeg,
      holdExitVarianceMultiplier:
          holdExitVarianceMultiplier ?? this.holdExitVarianceMultiplier,
      holdEntryVelocityThresholdDegS:
          holdEntryVelocityThresholdDegS ?? this.holdEntryVelocityThresholdDegS,
      holdReentryVelocityThresholdDegS:
          holdReentryVelocityThresholdDegS ??
          this.holdReentryVelocityThresholdDegS,
      holdStableRequiredMs: holdStableRequiredMs ?? this.holdStableRequiredMs,
      holdReentryStableRequiredMs:
          holdReentryStableRequiredMs ?? this.holdReentryStableRequiredMs,
      dropoutGraceMs: dropoutGraceMs ?? this.dropoutGraceMs,
      fusionAxis: fusionAxis ?? this.fusionAxis,
      invertFusionSign: invertFusionSign ?? this.invertFusionSign,
      trials: trials ?? this.trials,
    );
  }
}

class RecorderSensitivitySettings {
  final double holdMinAngleDeg;
  final double holdMaxAngleDeg;
  final double holdEntryPaddingDeg;
  final double holdExitPaddingDeg;
  final double holdVarianceThresholdDeg;
  final double holdExitVarianceMultiplier;
  final double holdEntryVelocityThresholdDegS;
  final double holdReentryVelocityThresholdDegS;
  final int holdStableRequiredMs;
  final int holdReentryStableRequiredMs;
  final int dropoutGraceMs;

  const RecorderSensitivitySettings({
    required this.holdMinAngleDeg,
    required this.holdMaxAngleDeg,
    required this.holdEntryPaddingDeg,
    required this.holdExitPaddingDeg,
    required this.holdVarianceThresholdDeg,
    required this.holdExitVarianceMultiplier,
    required this.holdEntryVelocityThresholdDegS,
    required this.holdReentryVelocityThresholdDegS,
    required this.holdStableRequiredMs,
    required this.holdReentryStableRequiredMs,
    required this.dropoutGraceMs,
  });

  factory RecorderSensitivitySettings.fromCalibration(
    HoldCalibrationResult calibration,
  ) {
    return RecorderSensitivitySettings(
      holdMinAngleDeg: calibration.holdMinAngleDeg,
      holdMaxAngleDeg: calibration.holdMaxAngleDeg,
      holdEntryPaddingDeg: calibration.holdEntryPaddingDeg,
      holdExitPaddingDeg: calibration.holdExitPaddingDeg,
      holdVarianceThresholdDeg: calibration.holdVarianceThresholdDeg,
      holdExitVarianceMultiplier: calibration.holdExitVarianceMultiplier,
      holdEntryVelocityThresholdDegS:
          calibration.holdEntryVelocityThresholdDegS,
      holdReentryVelocityThresholdDegS:
          calibration.holdReentryVelocityThresholdDegS,
      holdStableRequiredMs: calibration.holdStableRequiredMs,
      holdReentryStableRequiredMs: calibration.holdReentryStableRequiredMs,
      dropoutGraceMs: calibration.dropoutGraceMs,
    );
  }

  double get holdEnterMinDeg => holdMinAngleDeg - holdEntryPaddingDeg;

  double get holdEnterMaxDeg => holdMaxAngleDeg + holdEntryPaddingDeg;

  double get holdExitMinDeg => holdMinAngleDeg - holdExitPaddingDeg;

  double get holdExitMaxDeg => holdMaxAngleDeg + holdExitPaddingDeg;

  double get holdExitVarianceThresholdDeg =>
      holdVarianceThresholdDeg * holdExitVarianceMultiplier;
}

class LiveStreamSnapshot {
  final double accX;
  final double accY;
  final double accZ;
  final double gyroX;
  final double gyroY;
  final double gyroZ;
  final double gyroMagnitude;
  final double accelerometerAngleDeg;
  final double fusedAngleDeg;
  final double angleVelocityDegS;
  final double varianceDeg;
  final BreathPhase phase;

  const LiveStreamSnapshot({
    required this.accX,
    required this.accY,
    required this.accZ,
    required this.gyroX,
    required this.gyroY,
    required this.gyroZ,
    required this.gyroMagnitude,
    required this.accelerometerAngleDeg,
    required this.fusedAngleDeg,
    required this.angleVelocityDegS,
    required this.varianceDeg,
    required this.phase,
  });

  const LiveStreamSnapshot.empty()
    : accX = 0.0,
      accY = 0.0,
      accZ = 0.0,
      gyroX = 0.0,
      gyroY = 0.0,
      gyroZ = 0.0,
      gyroMagnitude = 0.0,
      accelerometerAngleDeg = 0.0,
      fusedAngleDeg = 0.0,
      angleVelocityDegS = 0.0,
      varianceDeg = 0.0,
      phase = BreathPhase.idle;
}

class GuidedPageScaffold extends StatelessWidget {
  final String appBarTitle;
  final String stepLabel;
  final String title;
  final String subtitle;
  final UserRegistration? userInfo;
  final List<Widget> children;
  final List<Widget>? appBarActions;

  const GuidedPageScaffold({
    super.key,
    required this.appBarTitle,
    required this.stepLabel,
    required this.title,
    required this.subtitle,
    this.userInfo,
    required this.children,
    this.appBarActions,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(appBarTitle), actions: appBarActions),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF4F7FB), Color(0xFFEAF3F2), Color(0xFFF9FBFD)],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0F766E), Color(0xFF1D4ED8)],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.12),
                        blurRadius: 24,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          stepLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.white.withValues(alpha: 0.88),
                          height: 1.45,
                        ),
                      ),
                      if (userInfo != null) ...[
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _InfoBadge(
                              icon: Icons.person_outline,
                              text: userInfo!.name,
                            ),
                            _InfoBadge(
                              icon: Icons.badge_outlined,
                              text: userInfo!.participantId,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SectionPanel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const SectionPanel({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFD9E3F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: const TextStyle(fontSize: 14, color: Colors.black54),
            ),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;

  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: const TextStyle(fontSize: 12, color: Colors.black45),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoBadge({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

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

  String? _cachedTonePath;
  int? _cachedPitchKey;
  String? _cachedAlertPath;
  int? _cachedAlertPitchKey;

  Future<void> start({required double pitchHz}) async {
    final String tonePath = await _ensureToneFile(pitchHz: pitchHz);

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

  Future<void> dispose() async {
    await stop();
    try {
      await _alertPlayer.stop();
      await _holdPlayer.dispose();
      await _alertPlayer.dispose();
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

class DibhApp extends StatelessWidget {
  const DibhApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F766E),
      brightness: Brightness.light,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DIBH Recorder',
      theme: ThemeData(
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF6F8FC),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 18,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFD9E3F0)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFD9E3F0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            side: const BorderSide(color: Color(0xFFD0DBEA)),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      home: const UserRegistrationPage(),
    );
  }
}

class UserRegistrationPage extends StatefulWidget {
  const UserRegistrationPage({super.key});

  @override
  State<UserRegistrationPage> createState() => _UserRegistrationPageState();
}

class _UserRegistrationPageState extends State<UserRegistrationPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _participantIdController =
      TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _participantIdController.dispose();
    super.dispose();
  }

  void _continue() {
    final String name = _nameController.text.trim();
    final String participantId = _participantIdController.text.trim();
    if (name.isEmpty || participantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both the user name and participant ID.'),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CalibrationTimingPage(
          userInfo: UserRegistration(name: name, participantId: participantId),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuidedPageScaffold(
      appBarTitle: 'Page 1: Registration',
      stepLabel: 'Step 1 of 5',
      title: 'Register This Session',
      subtitle:
          'Collect the participant details first so every setup step and recorded CSV file stays tied to the correct user.',
      children: [
        SectionPanel(
          title: 'Participant Information',
          subtitle: 'Enter the participant details before moving into setup.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'User name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _participantIdController,
                decoration: const InputDecoration(
                  labelText: 'Registration / participant ID',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFD9E3F0)),
                ),
                child: const Text(
                  'This information will be associated with the setup flow and included in the recorder CSV.',
                  style: TextStyle(fontSize: 14, color: Colors.black54),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _continue,
                child: const Text('Continue to Page 2'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class PredeterminedSetupPage extends StatefulWidget {
  const PredeterminedSetupPage({
    super.key,
    required this.userInfo,
    required this.calibrationResult,
  });

  final UserRegistration userInfo;
  final HoldCalibrationResult calibrationResult;

  @override
  State<PredeterminedSetupPage> createState() => _PredeterminedSetupPageState();
}

class _PredeterminedSetupPageState extends State<PredeterminedSetupPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);
  static const int _requiredTrials = 3;
  static const int _holdCandidateGlitchTolerance =
      4; //在候选 hold 期间, 允许 几次小 glitch, 不会立刻取消候选状态

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final HapticPulseController _haptics = HapticPulseController();

  final TextEditingController _ratioController = TextEditingController(
    text: '70',
  );
  final TextEditingController _targetDurationController =
      TextEditingController();
  final TextEditingController _amplitudeController = TextEditingController(
    text: '180',
  );
  final TextEditingController _pitchController = TextEditingController(
    text: '6.0',
  );
  final TextEditingController _trialReviewController = TextEditingController();

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSub;

  final List<MaximumHoldTrialResult> _trials = [];
  late RecorderSensitivitySettings _benchmarkSensitivity;

  bool _isTesting = false;
  bool _trialActive = false;
  bool _isMaximumThresholdComplete = false;
  bool _isFinalizingMaximumHoldTrial = false;
  bool _isSetupConfirmed = false;
  bool _isSyncingTarget = false;
  bool _isSyncingRatio = false;
  String _fusionAxis = 'X';
  bool _invertFusionSign = false;
  String _statusMessage =
      'Start Trial 1 when you are ready. Page 3 now uses the confirmed benchmark hold thresholds from Page 2.';

  DateTime? _holdCandidateStartedAt;
  int _holdCandidateGlitches = 0;
  DateTime? _holdExitStartedAt;
  DateTime? _trialStartedAt;
  double _currentTrialElapsedSeconds = 0.0;
  int? _pendingTrialNumber;
  double? _pendingMeasuredDurationSeconds;

  @override
  void initState() {
    super.initState();
    _fusionAxis = widget.calibrationResult.fusionAxis;
    _invertFusionSign = widget.calibrationResult.invertFusionSign;
    _benchmarkSensitivity = RecorderSensitivitySettings.fromCalibration(
      widget.calibrationResult,
    );
    unawaited(
      _haptics.initialize().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    _ratioController.dispose();
    _targetDurationController.dispose();
    _amplitudeController.dispose();
    _pitchController.dispose();
    _trialReviewController.dispose();
    unawaited(_stopSensors());
    unawaited(_haptics.stop());
    super.dispose();
  }

  double get _signedAngleDeg => _tracker.signedAngleDeg(_invertFusionSign);

  double get _averageMaximumThresholdSeconds =>
      meanOf(_trials.map((trial) => trial.durationSeconds).toList());

  bool get _hasPendingTrialReview => _pendingTrialNumber != null;

  int get _nextTrialNumber => (_trials.length + 1).clamp(1, _requiredTrials);

  Future<void> _startSensors() async {
    await _stopSensors();
    _accelerometerSub = accelerometerEventStream(samplingPeriod: _samplePeriod)
        .listen(
          _tracker.updateAccelerometer,
          onError: (Object error) =>
              debugPrint('Predetermined setup accelerometer error: $error'),
          cancelOnError: true,
        );
    _gyroscopeSub = gyroscopeEventStream(samplingPeriod: _samplePeriod).listen(
      (GyroscopeEvent event) async {
        if (!_isTesting) return;

        _tracker.updateGyroscope(
          event: event,
          fusionAxis: _fusionAxis,
          invertSign: _invertFusionSign,
        );
        await _processMaximumThresholdSample();

        if (mounted) {
          setState(() {});
        }
      },
      onError: (Object error) =>
          debugPrint('Predetermined setup gyroscope error: $error'),
      cancelOnError: true,
    );
  }

  Future<void> _stopSensors() async {
    await _accelerometerSub?.cancel();
    await _gyroscopeSub?.cancel();
    _accelerometerSub = null;
    _gyroscopeSub = null;
  }

  int _currentAmplitude() {
    return parseIntInRange(_amplitudeController.text, min: 1, max: 255);
  }

  double _currentPitchHz() {
    return parsePositiveDouble(_pitchController.text);
  }

  double? _currentTargetHoldSeconds() {
    final double? parsed = double.tryParse(
      _targetDurationController.text.trim(),
    );
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  double? _currentTargetRatio() {
    final double? percent = double.tryParse(_ratioController.text.trim());
    if (percent == null || percent <= 0) return null;
    return (percent / 100.0).clamp(0.05, 1.0).toDouble();
  }

  double get _holdEnterMinDeg => _benchmarkSensitivity.holdEnterMinDeg;

  double get _holdEnterMaxDeg => _benchmarkSensitivity.holdEnterMaxDeg;

  double get _holdExitMinDeg => _benchmarkSensitivity.holdExitMinDeg;

  double get _holdExitMaxDeg => _benchmarkSensitivity.holdExitMaxDeg;

  double _reviewedTrialDurationSeconds() {
    return parsePositiveDouble(_trialReviewController.text);
  }

  void _markSetupUnconfirmed() {
    if (_isSetupConfirmed && mounted) {
      setState(() => _isSetupConfirmed = false);
      return;
    }
    _isSetupConfirmed = false;
  }

  void _syncTargetDurationFromRatio() {
    if (_trials.length != _requiredTrials) return;
    final double? ratio = _currentTargetRatio();
    if (ratio == null) return;
    final double target = _averageMaximumThresholdSeconds * ratio;
    _isSyncingTarget = true;
    _targetDurationController.text = target.toStringAsFixed(2);
    _isSyncingTarget = false;
  }

  void _syncRatioFromTargetDuration() {
    if (_isSyncingTarget || _trials.length != _requiredTrials) return;
    final double? target = _currentTargetHoldSeconds();
    if (target == null || _averageMaximumThresholdSeconds <= 0) return;
    final double percent = (target / _averageMaximumThresholdSeconds) * 100.0;
    _isSyncingRatio = true;
    _ratioController.text = percent.clamp(5.0, 100.0).toStringAsFixed(1);
    _isSyncingRatio = false;
  }

  Future<void> _previewHaptics() async {
    try {
      await _haptics.preview(
        amplitude: _currentAmplitude(),
        pitchHz: _currentPitchHz(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Haptic preview sent.')));
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _startTest() async {
    if (_hasPendingTrialReview) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Confirm or retake the current trial before starting the next one.',
          ),
        ),
      );
      return;
    }
    if (_isMaximumThresholdComplete || _trials.length >= _requiredTrials) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All 3 maximum-hold trials are already complete.'),
        ),
      );
      return;
    }

    try {
      _currentAmplitude();
      _currentPitchHz();
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    await _haptics.stop();
    _tracker.reset();
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    _holdExitStartedAt = null;
    _trialStartedAt = null;
    _trialActive = false;
    _isFinalizingMaximumHoldTrial = false;
    _currentTrialElapsedSeconds = 0.0;

    setState(() {
      _isTesting = true;
      _statusMessage = 'Waiting for Trial $_nextTrialNumber hold entry...';
    });

    await _startSensors();
  }

  Future<void> _finalizeTrialForReview({required double elapsedSeconds}) async {
    if (_isFinalizingMaximumHoldTrial || _isMaximumThresholdComplete) return;

    _isFinalizingMaximumHoldTrial = true;
    final int trialNumber = _nextTrialNumber;

    await _stopSensors();
    await _haptics.stop();

    _isTesting = false;
    _trialActive = false;
    _trialStartedAt = null;
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    _holdExitStartedAt = null;
    _currentTrialElapsedSeconds = 0.0;
    _pendingTrialNumber = trialNumber;
    _pendingMeasuredDurationSeconds = elapsedSeconds;
    _trialReviewController.text = elapsedSeconds.toStringAsFixed(2);
    _statusMessage =
        'Trial $trialNumber measured. Review and confirm the duration before continuing.';

    if (mounted) {
      setState(() {});
    }

    _isFinalizingMaximumHoldTrial = false;
  }

  Future<void> _confirmPendingTrial() async {
    if (!_hasPendingTrialReview || _pendingTrialNumber == null) return;

    final double durationSeconds;
    try {
      durationSeconds = _reviewedTrialDurationSeconds();
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    _trials.add(MaximumHoldTrialResult(durationSeconds: durationSeconds));
    final int confirmedTrialNumber = _pendingTrialNumber!;
    _pendingTrialNumber = null;
    _pendingMeasuredDurationSeconds = null;
    _trialReviewController.clear();
    _isSetupConfirmed = false;

    if (_trials.length >= _requiredTrials) {
      _isMaximumThresholdComplete = true;
      _statusMessage =
          'Maximum hold duration ready. 3 confirmed trials saved. Review the computed values, adjust if needed, then confirm Page 3.';
      _ratioController.text = '70';
      _syncTargetDurationFromRatio();
    } else {
      _statusMessage =
          'Trial $confirmedTrialNumber confirmed. Start Trial ${confirmedTrialNumber + 1} when you are ready.';
    }

    if (mounted) {
      setState(() {});
    }
  }

  void _retakePendingTrial() {
    if (!_hasPendingTrialReview || _pendingTrialNumber == null) return;

    final int trialNumber = _pendingTrialNumber!;
    _pendingTrialNumber = null;
    _pendingMeasuredDurationSeconds = null;
    _trialReviewController.clear();
    _statusMessage =
        'Trial $trialNumber discarded. Start Trial $trialNumber again when you are ready.';
    setState(() {});
  }

  Future<void> _resetTrials() async {
    await _stopSensors();
    await _haptics.stop();
    _tracker.reset();
    _trials.clear();
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    _holdExitStartedAt = null;
    _trialStartedAt = null;
    _trialActive = false;
    _isTesting = false;
    _isMaximumThresholdComplete = false;
    _isSetupConfirmed = false;
    _isFinalizingMaximumHoldTrial = false;
    _currentTrialElapsedSeconds = 0.0;
    _pendingTrialNumber = null;
    _pendingMeasuredDurationSeconds = null;
    _trialReviewController.clear();
    _ratioController.text = '70';
    _targetDurationController.clear();
    _statusMessage =
        'Maximum-hold trials reset. Start Trial 1 when you are ready.';

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _processMaximumThresholdSample() async {
    if (_isMaximumThresholdComplete || _isFinalizingMaximumHoldTrial) return;
    if (_hasPendingTrialReview) return;
    if (!_tracker.hasRecentWindow) return;

    final DateTime now = DateTime.now();
    final double angleDeg = _signedAngleDeg;
    final double angleVariance = _tracker.recentVarianceDeg;
    final bool flatEnough =
        _tracker.smoothedAngleVelocityDegS.abs() <=
        _benchmarkSensitivity.holdEntryVelocityThresholdDegS;

    if (_trialActive) {
      _currentTrialElapsedSeconds =
          now.difference(_trialStartedAt!).inMilliseconds / 1000.0;
      final bool insideBand =
          angleDeg >= _holdExitMinDeg && angleDeg <= _holdExitMaxDeg;
      final bool varianceOk =
          angleVariance <= _benchmarkSensitivity.holdExitVarianceThresholdDeg;

      if (insideBand && varianceOk) {
        _holdExitStartedAt = null;
        return;
      }

      _holdExitStartedAt ??= now;
      if (now.difference(_holdExitStartedAt!).inMilliseconds <
          _benchmarkSensitivity.dropoutGraceMs) {
        return;
      }

      await _finalizeTrialForReview(
        elapsedSeconds: _currentTrialElapsedSeconds,
      );
      return;
    }

    if (_trials.length >= _requiredTrials) return;

    final bool candidateReady =
        flatEnough &&
        angleVariance <= _benchmarkSensitivity.holdVarianceThresholdDeg &&
        angleDeg >= _holdEnterMinDeg &&
        angleDeg <= _holdEnterMaxDeg;
    if (candidateReady) {
      _holdCandidateStartedAt ??= now;
      _holdCandidateGlitches = 0;
      if (now.difference(_holdCandidateStartedAt!).inMilliseconds >=
          _benchmarkSensitivity.holdStableRequiredMs) {
        _trialActive = true;
        _trialStartedAt = now;
        _currentTrialElapsedSeconds = 0.0;
        _holdExitStartedAt = null;
        _statusMessage =
            'Trial $_nextTrialNumber active. Timing now uses the benchmark hold thresholds confirmed on Page 2.';
        await _haptics.start(
          amplitude: _currentAmplitude(),
          pitchHz: _currentPitchHz(),
        );
      }
      return;
    }

    if (_holdCandidateStartedAt != null) {
      _holdCandidateGlitches += 1;
      if (_holdCandidateGlitches > _holdCandidateGlitchTolerance) {
        _holdCandidateStartedAt = null;
        _holdCandidateGlitches = 0;
      }
    }
  }

  PredeterminedSetupResult? _buildSetupResult() {
    if (!_isMaximumThresholdComplete || _trials.length != _requiredTrials) {
      return null;
    }

    final double? targetHoldSeconds = _currentTargetHoldSeconds();
    final double? targetRatio = _currentTargetRatio();
    if (targetHoldSeconds == null || targetRatio == null) return null;

    return PredeterminedSetupResult(
      averageMaximumHoldSeconds: _averageMaximumThresholdSeconds,
      targetHoldRatio: targetRatio,
      targetHoldSeconds: targetHoldSeconds,
      hapticAmplitude: _currentAmplitude(),
      hapticPitchHz: _currentPitchHz(),
      hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(_currentPitchHz()),
      fusionAxis: widget.calibrationResult.fusionAxis,
      invertFusionSign: widget.calibrationResult.invertFusionSign,
      trials: List<MaximumHoldTrialResult>.from(_trials),
    );
  }

  void _confirmPage3Results() {
    if (!_isMaximumThresholdComplete || _trials.length != _requiredTrials) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Complete and confirm all 3 maximum-hold trials first.',
          ),
        ),
      );
      return;
    }

    PredeterminedSetupResult? result;
    try {
      result = _buildSetupResult();
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    if (result == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Check the target duration and haptic inputs before continuing.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isSetupConfirmed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Page 3 maximum-hold settings confirmed.')),
    );
  }

  void _goToFinalConfirmationPage() {
    if (!_isSetupConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Confirm the Page 3 maximum-hold results before moving on.',
          ),
        ),
      );
      return;
    }

    final PredeterminedSetupResult? result = _buildSetupResult();
    if (result == null) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => FinalConfirmationPage(
          userInfo: widget.userInfo,
          setupResult: result,
          calibrationResult: widget.calibrationResult,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int activeTrialNumber = (_trials.length + (_trialActive ? 1 : 0) + 1)
        .clamp(1, _requiredTrials);
    final String targetValue = _targetDurationController.text.isEmpty
        ? '--'
        : '${_targetDurationController.text} s';
    final String trialStatusLabel;
    final String trialStatusSubtitle;

    if (_isMaximumThresholdComplete) {
      trialStatusLabel = 'COMPLETED';
      trialStatusSubtitle = '3 / 3 trials confirmed';
    } else if (_isFinalizingMaximumHoldTrial) {
      trialStatusLabel = 'SAVING';
      trialStatusSubtitle = 'Finalizing current trial';
    } else if (_hasPendingTrialReview) {
      trialStatusLabel = 'REVIEW';
      trialStatusSubtitle = 'Trial $_pendingTrialNumber ready to confirm';
    } else if (_trialActive) {
      trialStatusLabel = 'HOLDING';
      trialStatusSubtitle = formatSeconds(_currentTrialElapsedSeconds);
    } else if (_isTesting) {
      trialStatusLabel = 'WAITING';
      trialStatusSubtitle = 'Trial $activeTrialNumber / $_requiredTrials';
    } else {
      trialStatusLabel = 'READY';
      trialStatusSubtitle = 'Trial $_nextTrialNumber / $_requiredTrials';
    }

    return GuidedPageScaffold(
      appBarTitle: 'Page 3: Maximum Hold Duration',
      stepLabel: 'Step 3 of 5',
      title: 'Determine Maximum Hold Duration',
      subtitle:
          'Use the confirmed Page 2 benchmark thresholds to measure 3 maximum breath-hold trials, review the computed target values, and confirm them before formal recording.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Confirmed Benchmark From Page 2',
          subtitle:
              'These thresholds now control when Page 3 starts and ends each maximum-hold trial.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hold angle range: ${widget.calibrationResult.holdMinAngleDeg.toStringAsFixed(1)}° to ${widget.calibrationResult.holdMaxAngleDeg.toStringAsFixed(1)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Dropout controls: exit padding ${widget.calibrationResult.holdExitPaddingDeg.toStringAsFixed(2)}°, variance ${widget.calibrationResult.holdVarianceThresholdDeg.toStringAsFixed(2)}°, buffer ${widget.calibrationResult.dropoutGraceMs} ms',
              ),
              const SizedBox(height: 6),
              Text(
                'Entry / re-entry velocity: ${widget.calibrationResult.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${widget.calibrationResult.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Maximum Breath-Hold Test',
          subtitle:
              'Each Start Trial begins one trial only. The timer runs only while the confirmed Page 2 hold benchmark remains valid.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _statusMessage,
                style: const TextStyle(fontSize: 15, color: Colors.black87),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Live angle',
                      value: _isTesting || _trialActive
                          ? '${_signedAngleDeg.toStringAsFixed(1)}°'
                          : 'Paused',
                      subtitle: _isTesting || _trialActive
                          ? 'Velocity ${_tracker.smoothedAngleVelocityDegS.toStringAsFixed(1)}°/s'
                          : 'Sensors stop between maximum-hold trials',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricTile(
                      label: 'Trial status',
                      value: trialStatusLabel,
                      subtitle: trialStatusSubtitle,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Benchmark hold band: ${_holdEnterMinDeg.toStringAsFixed(1)}° to ${_holdEnterMaxDeg.toStringAsFixed(1)}° to enter, and ${_holdExitMinDeg.toStringAsFixed(1)}° to ${_holdExitMaxDeg.toStringAsFixed(1)}° to remain in hold.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.black.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _isTesting || _hasPendingTrialReview
                          ? null
                          : _startTest,
                      child: Text(
                        _isTesting
                            ? 'Testing...'
                            : 'Start Trial $_nextTrialNumber',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _isTesting ||
                              (_trials.isEmpty && !_hasPendingTrialReview)
                          ? null
                          : _resetTrials,
                      child: const Text('Reset Trials'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_hasPendingTrialReview) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Review Trial $_pendingTrialNumber',
            subtitle:
                'Confirm the duration before the next trial unlocks. You can edit the measured value if needed.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_pendingMeasuredDurationSeconds != null) ...[
                  Text(
                    'Measured automatically: ${formatSeconds(_pendingMeasuredDurationSeconds!)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _trialReviewController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => _markSetupUnconfirmed(),
                  decoration: const InputDecoration(
                    labelText: 'Confirmed duration (seconds)',
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _retakePendingTrial,
                        child: const Text('Retake Trial'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _confirmPendingTrial,
                        child: const Text('Confirm Trial'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Measured Trial Durations',
          subtitle:
              'The average of the 3 confirmed durations becomes the user’s maximum hold duration.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...List<Widget>.generate(_requiredTrials, (int index) {
                final String value = index < _trials.length
                    ? formatSeconds(_trials[index].durationSeconds)
                    : '--';
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFD9E3F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Trial ${index + 1}'),
                      Text(
                        value,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Average maximum duration',
                      value: _trials.length == _requiredTrials
                          ? formatSeconds(_averageMaximumThresholdSeconds)
                          : '--',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricTile(
                      label: 'Predetermined target',
                      value: targetValue,
                      subtitle: _ratioController.text.isEmpty
                          ? null
                          : '${_ratioController.text}% of average maximum',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Review Computed Target and Haptic Settings',
          subtitle:
              'The target defaults to 70% of the averaged maximum hold duration. You can manually adjust these values, then confirm Page 3 before formal recording.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _ratioController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingRatio) return;
                  _syncTargetDurationFromRatio();
                  _markSetupUnconfirmed();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Target percentage (%)',
                  helperText:
                      'Default is 70% of the averaged maximum hold duration',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _targetDurationController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingTarget) return;
                  _syncRatioFromTargetDuration();
                  _markSetupUnconfirmed();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Final target duration (seconds)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amplitudeController,
                keyboardType: TextInputType.number,
                onChanged: (_) => _markSetupUnconfirmed(),
                decoration: const InputDecoration(
                  labelText: 'Haptic amplitude (1-255)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pitchController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => _markSetupUnconfirmed(),
                decoration: const InputDecoration(
                  labelText: 'Haptic and tone pitch (Hz)',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _previewHaptics,
                child: const Text('Preview Haptics'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed:
                    _isMaximumThresholdComplete &&
                        _trials.length == _requiredTrials &&
                        !_isFinalizingMaximumHoldTrial &&
                        !_hasPendingTrialReview
                    ? _confirmPage3Results
                    : null,
                child: Text(
                  _isSetupConfirmed
                      ? 'Page 3 Results Confirmed'
                      : 'Confirm Page 3 Results',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed:
              _isSetupConfirmed &&
                  _isMaximumThresholdComplete &&
                  _trials.length == _requiredTrials &&
                  !_isFinalizingMaximumHoldTrial &&
                  !_hasPendingTrialReview
              ? _goToFinalConfirmationPage
              : null,
          child: const Text('Go to Final Confirmation'),
        ),
      ],
    );
  }
}

class _SheetNumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool signed;

  const _SheetNumberField({
    required this.controller,
    required this.label,
    this.helper,
    this.signed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(
          decimal: true,
          signed: signed,
        ),
        decoration: InputDecoration(labelText: label, helperText: helper),
      ),
    );
  }
}

class MaximumHoldThresholdSheet extends StatefulWidget {
  final MaximumHoldThresholdSettings initialSettings;

  const MaximumHoldThresholdSheet({super.key, required this.initialSettings});

  @override
  State<MaximumHoldThresholdSheet> createState() =>
      _MaximumHoldThresholdSheetState();
}

class _MaximumHoldThresholdSheetState extends State<MaximumHoldThresholdSheet> {
  late final TextEditingController _holdStableController;
  late final TextEditingController _holdExitController;
  late final TextEditingController _entryVelocityController;
  late final TextEditingController _varianceController;
  late final TextEditingController _bandFloorController;
  late final TextEditingController _bandMultiplierController;
  late final TextEditingController _bandOffsetController;
  late final TextEditingController _varianceFloorController;
  late final TextEditingController _varianceMultiplierController;
  late final TextEditingController _varianceOffsetController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final MaximumHoldThresholdSettings baseline = widget.initialSettings;
    _holdStableController = TextEditingController(
      text: baseline.holdStableRequiredMs.toString(),
    );
    _holdExitController = TextEditingController(
      text: baseline.holdExitRequiredMs.toString(),
    );
    _entryVelocityController = TextEditingController(
      text: baseline.holdEntryVelocityThresholdDegS.toStringAsFixed(1),
    );
    _varianceController = TextEditingController(
      text: baseline.candidateVarianceThresholdDeg.toStringAsFixed(2),
    );
    _bandFloorController = TextEditingController(
      text: baseline.bandToleranceFloorDeg.toStringAsFixed(2),
    );
    _bandMultiplierController = TextEditingController(
      text: baseline.bandToleranceVarianceMultiplier.toStringAsFixed(2),
    );
    _bandOffsetController = TextEditingController(
      text: baseline.bandToleranceOffsetDeg.toStringAsFixed(2),
    );
    _varianceFloorController = TextEditingController(
      text: baseline.varianceLimitFloorDeg.toStringAsFixed(2),
    );
    _varianceMultiplierController = TextEditingController(
      text: baseline.varianceLimitVarianceMultiplier.toStringAsFixed(2),
    );
    _varianceOffsetController = TextEditingController(
      text: baseline.varianceLimitOffsetDeg.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _holdStableController.dispose();
    _holdExitController.dispose();
    _entryVelocityController.dispose();
    _varianceController.dispose();
    _bandFloorController.dispose();
    _bandMultiplierController.dispose();
    _bandOffsetController.dispose();
    _varianceFloorController.dispose();
    _varianceMultiplierController.dispose();
    _varianceOffsetController.dispose();
    super.dispose();
  }

  double _parseFiniteDouble(String value, String label) {
    final double? parsed = double.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite) {
      throw FormatException('$label must be a valid number.');
    }
    return parsed;
  }

  double _parsePositiveDouble(String value, String label) {
    final double parsed = _parseFiniteDouble(value, label);
    if (parsed <= 0) {
      throw FormatException('$label must be greater than 0.');
    }
    return parsed;
  }

  int _parseNonNegativeInt(String value, String label) {
    final int? parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < 0) {
      throw FormatException('$label must be 0 or greater.');
    }
    return parsed;
  }

  void _resetToDefaults() {
    final MaximumHoldThresholdSettings defaults =
        MaximumHoldThresholdSettings.defaults();
    _holdStableController.text = defaults.holdStableRequiredMs.toString();
    _holdExitController.text = defaults.holdExitRequiredMs.toString();
    _entryVelocityController.text = defaults.holdEntryVelocityThresholdDegS
        .toStringAsFixed(1);
    _varianceController.text = defaults.candidateVarianceThresholdDeg
        .toStringAsFixed(2);
    _bandFloorController.text = defaults.bandToleranceFloorDeg.toStringAsFixed(
      2,
    );
    _bandMultiplierController.text = defaults.bandToleranceVarianceMultiplier
        .toStringAsFixed(2);
    _bandOffsetController.text = defaults.bandToleranceOffsetDeg
        .toStringAsFixed(2);
    _varianceFloorController.text = defaults.varianceLimitFloorDeg
        .toStringAsFixed(2);
    _varianceMultiplierController.text = defaults
        .varianceLimitVarianceMultiplier
        .toStringAsFixed(2);
    _varianceOffsetController.text = defaults.varianceLimitOffsetDeg
        .toStringAsFixed(2);
    setState(() => _errorText = null);
  }

  void _apply() {
    try {
      final MaximumHoldThresholdSettings nextSettings =
          MaximumHoldThresholdSettings(
            holdStableRequiredMs: _parseNonNegativeInt(
              _holdStableController.text,
              'Hold confirm time',
            ),
            holdExitRequiredMs: _parseNonNegativeInt(
              _holdExitController.text,
              'Exit confirm time',
            ),
            holdEntryVelocityThresholdDegS: _parsePositiveDouble(
              _entryVelocityController.text,
              'Entry velocity threshold',
            ),
            candidateVarianceThresholdDeg: _parsePositiveDouble(
              _varianceController.text,
              'Entry variance threshold',
            ),
            bandToleranceFloorDeg: _parsePositiveDouble(
              _bandFloorController.text,
              'Minimum hold band tolerance',
            ),
            bandToleranceVarianceMultiplier: _parsePositiveDouble(
              _bandMultiplierController.text,
              'Hold band variance multiplier',
            ),
            bandToleranceOffsetDeg: _parsePositiveDouble(
              _bandOffsetController.text,
              'Hold band offset',
            ),
            varianceLimitFloorDeg: _parsePositiveDouble(
              _varianceFloorController.text,
              'Minimum active variance limit',
            ),
            varianceLimitVarianceMultiplier: _parsePositiveDouble(
              _varianceMultiplierController.text,
              'Active variance multiplier',
            ),
            varianceLimitOffsetDeg: _parsePositiveDouble(
              _varianceOffsetController.text,
              'Active variance offset',
            ),
          );
      Navigator.of(context).pop(nextSettings);
    } on FormatException catch (error) {
      setState(() => _errorText = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Page 2 Manual Threshold Tuning',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'These values affect only Page 2 maximum-hold testing. Lower thresholds are stricter; larger buffers are more tolerant of small micromovements.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 18),
            _SheetNumberField(
              controller: _holdStableController,
              label: 'Hold confirm time (ms)',
              helper:
                  'How long the signal must stay stable before a trial starts.',
            ),
            _SheetNumberField(
              controller: _holdExitController,
              label: 'Exit confirm time (ms)',
              helper:
                  'How long the signal must stay outside hold before the trial ends.',
            ),
            _SheetNumberField(
              controller: _entryVelocityController,
              label: 'Entry velocity threshold (deg/s)',
              helper:
                  'Lower values require a calmer, more stable hold to begin.',
            ),
            _SheetNumberField(
              controller: _varianceController,
              label: 'Entry variance threshold (deg)',
              helper:
                  'Lower values require less angle fluctuation before hold starts.',
            ),
            _SheetNumberField(
              controller: _bandFloorController,
              label: 'Minimum hold band tolerance (deg)',
              helper: 'The smallest hold band allowed once a trial starts.',
            ),
            _SheetNumberField(
              controller: _bandMultiplierController,
              label: 'Hold band variance multiplier',
              helper: 'Scales the active hold band from the live variance.',
            ),
            _SheetNumberField(
              controller: _bandOffsetController,
              label: 'Hold band offset (deg)',
              helper: 'Extra buffer added to the active hold band.',
            ),
            _SheetNumberField(
              controller: _varianceFloorController,
              label: 'Minimum active variance limit (deg)',
              helper:
                  'The smallest allowed fluctuation once a trial is active.',
            ),
            _SheetNumberField(
              controller: _varianceMultiplierController,
              label: 'Active variance multiplier',
              helper:
                  'Scales the allowed in-trial variance from the live variance.',
            ),
            _SheetNumberField(
              controller: _varianceOffsetController,
              label: 'Active variance offset (deg)',
              helper: 'Extra margin added to the in-trial variance limit.',
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 4),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: Color(0xFFB42318),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetToDefaults,
                    child: const Text('Reset Defaults'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _apply,
                    child: const Text('Apply'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CalibrationTimingPage extends StatefulWidget {
  const CalibrationTimingPage({super.key, required this.userInfo});

  final UserRegistration userInfo;

  @override
  State<CalibrationTimingPage> createState() => _CalibrationTimingPageState();
}

class _CalibrationTimingPageState extends State<CalibrationTimingPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);
  static const int _requiredTrials = 3;

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final FlutterTts _calibrationTts = FlutterTts();
  final TextEditingController _inhaleController = TextEditingController(
    text: '4',
  );
  final TextEditingController _holdController = TextEditingController(
    text: '4',
  );
  final TextEditingController _exhaleController = TextEditingController(
    text: '4',
  );

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSub;

  bool _isCalibrating = false;
  bool _isBenchmarkConfirmed = false;
  int _currentTrial = 1;
  int _stageSecondsRemaining = 0;
  int _inhaleSeconds = 4;
  int _holdSeconds = 4;
  int _exhaleSeconds = 4;
  String _fusionAxis = 'X';
  bool _invertFusionSign = false;
  bool _calibrationSpeechReady = false;

  CalibrationStage _stage = CalibrationStage.idle;
  DateTime? _stageStartedAt;
  final List<double> _currentHoldSamplesDeg = [];
  final List<TrialHoldStats> _trialResults = [];
  HoldCalibrationResult? _calibrationResult;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeCalibrationSpeech());
  }

  @override
  void dispose() {
    _inhaleController.dispose();
    _holdController.dispose();
    _exhaleController.dispose();
    unawaited(_stopSensors());
    unawaited(_calibrationTts.stop());
    super.dispose();
  }

  double get _signedAngleDeg => _tracker.signedAngleDeg(_invertFusionSign);

  RecorderSensitivitySettings? get _estimatedSensitivitySettings =>
      _calibrationResult == null
      ? null
      : RecorderSensitivitySettings.fromCalibration(_calibrationResult!);

  int _parsePositiveInt(TextEditingController controller, String label) {
    final int? parsed = int.tryParse(controller.text.trim());
    if (parsed == null || parsed <= 0) {
      throw FormatException('$label must be a positive whole number.');
    }
    return parsed;
  }

  Future<void> _initializeCalibrationSpeech() async {
    try {
      await _calibrationTts.setLanguage('en-US');
      await _calibrationTts.setSpeechRate(0.42);
      await _calibrationTts.setVolume(1.0);
      await _calibrationTts.setPitch(1.0);
      _calibrationSpeechReady = true;
    } catch (error) {
      debugPrint('Calibration TTS init failed: $error');
    }
  }

  Future<void> _announceCalibrationStage(CalibrationStage stage) async {
    final String? prompt = switch (stage) {
      CalibrationStage.inhale => 'Inhale',
      CalibrationStage.hold => 'Hold',
      CalibrationStage.exhale => 'Exhale',
      CalibrationStage.idle => null,
      CalibrationStage.complete => null,
    };
    if (prompt == null) return;

    try {
      if (!_calibrationSpeechReady) {
        await _initializeCalibrationSpeech();
      }
      await _calibrationTts.stop();
      await _calibrationTts.speak(prompt);
    } catch (error) {
      debugPrint('Calibration TTS speak failed: $error');
    }
  }

  Future<void> _startSensors() async {
    await _stopSensors();
    _accelerometerSub = accelerometerEventStream(samplingPeriod: _samplePeriod)
        .listen(
          _tracker.updateAccelerometer,
          onError: (Object error) =>
              debugPrint('Calibration accelerometer error: $error'),
          cancelOnError: true,
        );
    _gyroscopeSub = gyroscopeEventStream(samplingPeriod: _samplePeriod).listen(
      (GyroscopeEvent event) async {
        if (!_isCalibrating) return;

        _tracker.updateGyroscope(
          event: event,
          fusionAxis: _fusionAxis,
          invertSign: _invertFusionSign,
        );
        await _advanceCalibration();

        if (mounted) {
          setState(() {});
        }
      },
      onError: (Object error) =>
          debugPrint('Calibration gyroscope error: $error'),
      cancelOnError: true,
    );
  }

  Future<void> _stopSensors() async {
    await _accelerometerSub?.cancel();
    await _gyroscopeSub?.cancel();
    _accelerometerSub = null;
    _gyroscopeSub = null;
  }

  Future<void> _startCalibration() async {
    try {
      _inhaleSeconds = _parsePositiveInt(_inhaleController, 'Inhale time');
      _holdSeconds = _parsePositiveInt(_holdController, 'Hold time');
      _exhaleSeconds = _parsePositiveInt(_exhaleController, 'Exhale time');
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    _tracker.reset();
    _currentTrial = 1;
    _stage = CalibrationStage.inhale;
    _stageStartedAt = DateTime.now();
    _stageSecondsRemaining = _inhaleSeconds;
    _currentHoldSamplesDeg.clear();
    _trialResults.clear();
    _calibrationResult = null;
    _isBenchmarkConfirmed = false;

    setState(() {
      _isCalibrating = true;
    });

    await _startSensors();
    unawaited(_announceCalibrationStage(_stage));
  }

  String _stageTitle(CalibrationStage stage) {
    switch (stage) {
      case CalibrationStage.inhale:
        return 'Inhale';
      case CalibrationStage.hold:
        return 'Hold';
      case CalibrationStage.exhale:
        return 'Exhale';
      case CalibrationStage.complete:
        return 'Complete';
      case CalibrationStage.idle:
        return 'Idle';
    }
  }

  String _stageInstruction(CalibrationStage stage) {
    switch (stage) {
      case CalibrationStage.inhale:
        return 'Breathe in smoothly.';
      case CalibrationStage.hold:
        return 'Hold still while the app records your angle band.';
      case CalibrationStage.exhale:
        return 'Breathe out and relax.';
      case CalibrationStage.complete:
        return 'Calibration finished.';
      case CalibrationStage.idle:
        return 'Press Start Calibrate when you are ready.';
    }
  }

  Future<void> _advanceCalibration() async {
    if (!_isCalibrating || _stageStartedAt == null) return;

    final DateTime now = DateTime.now();
    final int stageDuration = switch (_stage) {
      CalibrationStage.inhale => _inhaleSeconds,
      CalibrationStage.hold => _holdSeconds,
      CalibrationStage.exhale => _exhaleSeconds,
      CalibrationStage.idle => 0,
      CalibrationStage.complete => 0,
    };

    if (_stage == CalibrationStage.hold) {
      _currentHoldSamplesDeg.add(_signedAngleDeg);
    }

    final double elapsedSeconds =
        now.difference(_stageStartedAt!).inMilliseconds / 1000.0;
    _stageSecondsRemaining = max(0, stageDuration - elapsedSeconds.ceil());
    if (elapsedSeconds < stageDuration) return;

    switch (_stage) {
      case CalibrationStage.inhale:
        _stage = CalibrationStage.hold;
        _stageStartedAt = now;
        _stageSecondsRemaining = _holdSeconds;
        _currentHoldSamplesDeg.clear();
        unawaited(_announceCalibrationStage(_stage));
        return;
      case CalibrationStage.hold:
        if (_currentHoldSamplesDeg.length < 5) {
          await _stopCalibrationWithMessage(
            'Trial $_currentTrial did not collect enough hold data.',
          );
          return;
        }
        _trialResults.add(
          TrialHoldStats(
            durationSeconds: _holdSeconds.toDouble(),
            minAngleDeg: _currentHoldSamplesDeg.reduce(min),
            maxAngleDeg: _currentHoldSamplesDeg.reduce(max),
            meanAngleDeg: meanOf(_currentHoldSamplesDeg),
            stdDevDeg: stdDevOf(_currentHoldSamplesDeg),
          ),
        );
        _stage = CalibrationStage.exhale;
        _stageStartedAt = now;
        _stageSecondsRemaining = _exhaleSeconds;
        unawaited(_announceCalibrationStage(_stage));
        return;
      case CalibrationStage.exhale:
        if (_currentTrial >= _requiredTrials) {
          await _finishCalibration();
        } else {
          _currentTrial += 1;
          _stage = CalibrationStage.inhale;
          _stageStartedAt = now;
          _stageSecondsRemaining = _inhaleSeconds;
          unawaited(_announceCalibrationStage(_stage));
        }
        return;
      case CalibrationStage.idle:
      case CalibrationStage.complete:
        return;
    }
  }

  Future<void> _stopCalibrationWithMessage(String message) async {
    await _stopSensors();
    await _calibrationTts.stop();
    if (!mounted) return;
    setState(() {
      _isCalibrating = false;
      _stage = CalibrationStage.idle;
      _stageSecondsRemaining = 0;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _finishCalibration() async {
    await _stopSensors();
    await _calibrationTts.stop();
    if (_trialResults.length != _requiredTrials) {
      await _stopCalibrationWithMessage(
        'Complete all 3 calibration trials first.',
      );
      return;
    }

    final double averageMin =
        _trialResults
            .map((trial) => trial.minAngleDeg)
            .reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageMax =
        _trialResults
            .map((trial) => trial.maxAngleDeg)
            .reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageStdDev =
        _trialResults.map((trial) => trial.stdDevDeg).reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageWidth =
        _trialResults.map((trial) => trial.widthDeg).reduce((a, b) => a + b) /
        _trialResults.length;
    final double estimatedEntryVelocity =
        (averageWidth * 0.8 + averageStdDev * 2.4).clamp(3.5, 12.0).toDouble();
    final double estimatedReentryVelocity = max(
      estimatedEntryVelocity + 2.0,
      estimatedEntryVelocity * 1.45,
    );
    final int estimatedDropoutGraceMs =
        (180 + averageStdDev * 55 + averageWidth * 12).round().clamp(180, 420);
    final double estimatedExitVarianceMultiplier = (1.35 + averageStdDev * 0.18)
        .clamp(1.35, 2.2)
        .toDouble();

    setState(() {
      _isCalibrating = false;
      _stage = CalibrationStage.complete;
      _stageSecondsRemaining = 0;
      _isBenchmarkConfirmed = false;
      _calibrationResult = HoldCalibrationResult(
        inhaleSeconds: _inhaleSeconds,
        holdSeconds: _holdSeconds,
        exhaleSeconds: _exhaleSeconds,
        holdMinAngleDeg: averageMin,
        holdMaxAngleDeg: averageMax,
        holdEntryPaddingDeg: max(2.0, averageWidth * 0.40),
        holdExitPaddingDeg: max(3.0, averageWidth * 0.60),
        holdVarianceThresholdDeg: max(1.2, averageStdDev * 2.0 + 0.5),
        holdExitVarianceMultiplier: estimatedExitVarianceMultiplier,
        holdEntryVelocityThresholdDegS: estimatedEntryVelocity,
        holdReentryVelocityThresholdDegS: estimatedReentryVelocity,
        holdStableRequiredMs: defaultHoldStableRequiredMs,
        holdReentryStableRequiredMs: defaultHoldReentryStableRequiredMs,
        dropoutGraceMs: estimatedDropoutGraceMs,
        fusionAxis: _fusionAxis,
        invertFusionSign: _invertFusionSign,
        trials: List<TrialHoldStats>.from(_trialResults),
      );
    });
  }

  Future<void> _openBenchmarkThresholdReview() async {
    if (_calibrationResult == null) return;

    final RecorderSensitivitySettings?
    updatedSettings = await showModalBottomSheet<RecorderSensitivitySettings>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext _) => RecorderSensitivitySheet(
        initialSettings: RecorderSensitivitySettings.fromCalibration(
          _calibrationResult!,
        ),
        calibrationResult: _calibrationResult!,
        title: 'Page 2 Benchmark Threshold Review',
        subtitle:
            'Review the automatically estimated hold-triggering settings before moving to Page 3. The top controls most strongly affect hold dropout and vibration stability.',
        applyLabel: 'Apply Benchmark Thresholds',
      ),
    );

    if (updatedSettings != null && mounted) {
      setState(() {
        _calibrationResult = _calibrationResult!.copyWith(
          holdMinAngleDeg: updatedSettings.holdMinAngleDeg,
          holdMaxAngleDeg: updatedSettings.holdMaxAngleDeg,
          holdEntryPaddingDeg: updatedSettings.holdEntryPaddingDeg,
          holdExitPaddingDeg: updatedSettings.holdExitPaddingDeg,
          holdVarianceThresholdDeg: updatedSettings.holdVarianceThresholdDeg,
          holdExitVarianceMultiplier:
              updatedSettings.holdExitVarianceMultiplier,
          holdEntryVelocityThresholdDegS:
              updatedSettings.holdEntryVelocityThresholdDegS,
          holdReentryVelocityThresholdDegS:
              updatedSettings.holdReentryVelocityThresholdDegS,
          holdStableRequiredMs: updatedSettings.holdStableRequiredMs,
          holdReentryStableRequiredMs:
              updatedSettings.holdReentryStableRequiredMs,
          dropoutGraceMs: updatedSettings.dropoutGraceMs,
        );
        _isBenchmarkConfirmed = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Benchmark thresholds updated. Please confirm them.'),
        ),
      );
    }
  }

  void _confirmBenchmarkCalibration() {
    if (_calibrationResult == null) return;
    setState(() {
      _isBenchmarkConfirmed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Benchmark calibration confirmed for Page 3.'),
      ),
    );
  }

  void _goToMaximumHoldPage() {
    if (_calibrationResult == null || !_isBenchmarkConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Review and confirm the benchmark thresholds before moving to Page 3.',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PredeterminedSetupPage(
          userInfo: widget.userInfo,
          calibrationResult: _calibrationResult!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final RecorderSensitivitySettings? sensitivity =
        _estimatedSensitivitySettings;

    return GuidedPageScaffold(
      appBarTitle: 'Page 2: Benchmark Calibration',
      stepLabel: 'Step 2 of 5',
      title: 'Calibrate The Hold Benchmark',
      subtitle:
          'Run the inhale, hold, and exhale timing trials first. Then review the estimated hold-triggering parameters, especially the dropout-sensitive values, before moving to maximum-hold testing.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Calibration Timing',
          subtitle:
              'This page stays focused on timing the inhale, hold, and exhale stages for each calibration trial.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _inhaleController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Inhale seconds'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _holdController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Hold seconds'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _exhaleController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Exhale seconds'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _fusionAxis,
                decoration: const InputDecoration(labelText: 'Fusion axis'),
                items: const [
                  DropdownMenuItem(value: 'X', child: Text('X')),
                  DropdownMenuItem(value: 'Y', child: Text('Y')),
                  DropdownMenuItem(value: 'Z', child: Text('Z')),
                ],
                onChanged: _isCalibrating
                    ? null
                    : (String? value) {
                        if (value == null) return;
                        setState(() => _fusionAxis = value);
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invert sign'),
                value: _invertFusionSign,
                onChanged: _isCalibrating
                    ? null
                    : (bool value) {
                        setState(() => _invertFusionSign = value);
                      },
              ),
              ElevatedButton(
                onPressed: _isCalibrating ? null : _startCalibration,
                child: Text(
                  _isCalibrating ? 'Calibrating...' : 'Start Calibrate',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Live Calibration Status',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Trial',
                      value:
                          '${_currentTrial.clamp(1, _requiredTrials)} / $_requiredTrials',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricTile(
                      label: 'Stage',
                      value: _stageTitle(_stage),
                      subtitle: _isCalibrating
                          ? '$_stageSecondsRemaining s left'
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(_stageInstruction(_stage)),
              const SizedBox(height: 10),
              Text('Fused angle: ${_signedAngleDeg.toStringAsFixed(1)}°'),
            ],
          ),
        ),
        if (_trialResults.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Calibration Trial Results',
            subtitle:
                'These 3 trials are used to estimate the personalized hold-triggering benchmark.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._trialResults.asMap().entries.map((entry) {
                  final TrialHoldStats trial = entry.value;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'Trial ${entry.key + 1}: ${trial.minAngleDeg.toStringAsFixed(1)}° to '
                      '${trial.maxAngleDeg.toStringAsFixed(1)}° • std dev ${trial.stdDevDeg.toStringAsFixed(2)}°',
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
        if (_calibrationResult != null && sensitivity != null) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Review Dropout-Sensitive Parameters First',
            subtitle:
                'These settings most strongly affect whether hold is maintained or dropped during vibration triggering.',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MetricTile(
                        label: 'Micromovement buffer',
                        value: '${sensitivity.dropoutGraceMs} ms',
                        subtitle: 'Time outside hold before dropout',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MetricTile(
                        label: 'Exit padding',
                        value:
                            '${sensitivity.holdExitPaddingDeg.toStringAsFixed(2)}°',
                        subtitle: 'How far angle can drift before exit',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MetricTile(
                  label: 'Hold variance threshold',
                  value:
                      '${sensitivity.holdVarianceThresholdDeg.toStringAsFixed(2)}°',
                  subtitle:
                      'Lower values are stricter; higher values tolerate more fluctuation.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Estimated Benchmark Thresholds',
            subtitle:
                'These automatically estimated values will feed Page 3 maximum-hold testing and the final recorder settings after you confirm them.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hold angle range: ${_calibrationResult!.holdMinAngleDeg.toStringAsFixed(1)}° to ${_calibrationResult!.holdMaxAngleDeg.toStringAsFixed(1)}°',
                ),
                const SizedBox(height: 6),
                Text(
                  'Entry / exit padding: ${_calibrationResult!.holdEntryPaddingDeg.toStringAsFixed(2)}° / ${_calibrationResult!.holdExitPaddingDeg.toStringAsFixed(2)}°',
                ),
                const SizedBox(height: 6),
                Text(
                  'Entry / re-entry velocity: ${_calibrationResult!.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${_calibrationResult!.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
                ),
                const SizedBox(height: 6),
                Text(
                  'Variance / exit variance: ${_calibrationResult!.holdVarianceThresholdDeg.toStringAsFixed(2)}° / ${_calibrationResult!.holdExitVarianceMultiplier.toStringAsFixed(2)}x',
                ),
                const SizedBox(height: 6),
                Text(
                  'Confirm / re-entry / dropout timing: ${_calibrationResult!.holdStableRequiredMs} ms / ${_calibrationResult!.holdReentryStableRequiredMs} ms / ${_calibrationResult!.dropoutGraceMs} ms',
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openBenchmarkThresholdReview,
                        icon: const Icon(Icons.tune),
                        label: const Text('Review / Adjust'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _confirmBenchmarkCalibration,
                        child: Text(
                          _isBenchmarkConfirmed
                              ? 'Benchmark Confirmed'
                              : 'Confirm Benchmark',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isBenchmarkConfirmed ? _goToMaximumHoldPage : null,
          child: const Text('Go to Page 3: Maximum Hold Duration'),
        ),
      ],
    );
  }
}

class FinalConfirmationPage extends StatefulWidget {
  const FinalConfirmationPage({
    super.key,
    required this.userInfo,
    required this.setupResult,
    required this.calibrationResult,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;
  final HoldCalibrationResult calibrationResult;

  @override
  State<FinalConfirmationPage> createState() => _FinalConfirmationPageState();
}

class _FinalConfirmationPageState extends State<FinalConfirmationPage> {
  late HoldCalibrationResult _calibrationResult;
  late PredeterminedSetupResult _setupResult;
  late final TextEditingController _averageController;
  late final TextEditingController _ratioController;
  late final TextEditingController _targetController;
  late final TextEditingController _amplitudeController;
  late final TextEditingController _pitchController;
  bool _isSyncingTarget = false;
  bool _isSyncingRatio = false;

  @override
  void initState() {
    super.initState();
    _calibrationResult = widget.calibrationResult;
    _setupResult = widget.setupResult;
    _averageController = TextEditingController(
      text: widget.setupResult.averageMaximumHoldSeconds.toStringAsFixed(2),
    );
    _ratioController = TextEditingController(
      text: (widget.setupResult.targetHoldRatio * 100).toStringAsFixed(1),
    );
    _targetController = TextEditingController(
      text: widget.setupResult.targetHoldSeconds.toStringAsFixed(2),
    );
    _amplitudeController = TextEditingController(
      text: widget.setupResult.hapticAmplitude.toString(),
    );
    _pitchController = TextEditingController(
      text: widget.setupResult.hapticPitchHz.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    _averageController.dispose();
    _ratioController.dispose();
    _targetController.dispose();
    _amplitudeController.dispose();
    _pitchController.dispose();
    super.dispose();
  }

  double? _currentAverageMaximumSeconds() {
    final double? parsed = double.tryParse(_averageController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  double? _currentTargetRatio() {
    final double? percent = double.tryParse(_ratioController.text.trim());
    if (percent == null || percent <= 0) return null;
    return (percent / 100.0).clamp(0.05, 1.5).toDouble();
  }

  double? _currentTargetHoldSeconds() {
    final double? parsed = double.tryParse(_targetController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  void _syncTargetDurationFromRatio() {
    final double? average = _currentAverageMaximumSeconds();
    final double? ratio = _currentTargetRatio();
    if (average == null || ratio == null) return;
    _isSyncingTarget = true;
    _targetController.text = (average * ratio).toStringAsFixed(2);
    _isSyncingTarget = false;
  }

  void _syncRatioFromTargetDuration() {
    if (_isSyncingTarget) return;
    final double? average = _currentAverageMaximumSeconds();
    final double? target = _currentTargetHoldSeconds();
    if (average == null || average <= 0 || target == null) return;
    _isSyncingRatio = true;
    _ratioController.text = ((target / average) * 100.0).toStringAsFixed(1);
    _isSyncingRatio = false;
  }

  Future<void> _openBenchmarkThresholdReview() async {
    final RecorderSensitivitySettings?
    updatedSettings = await showModalBottomSheet<RecorderSensitivitySettings>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext _) => RecorderSensitivitySheet(
        initialSettings: RecorderSensitivitySettings.fromCalibration(
          _calibrationResult,
        ),
        calibrationResult: _calibrationResult,
        title: 'Final Benchmark Adjustment',
        subtitle:
            'Make any last benchmark-threshold adjustments here before formal recording.',
        applyLabel: 'Apply Final Benchmark',
      ),
    );

    if (updatedSettings != null && mounted) {
      setState(() {
        _calibrationResult = _calibrationResult.copyWith(
          holdMinAngleDeg: updatedSettings.holdMinAngleDeg,
          holdMaxAngleDeg: updatedSettings.holdMaxAngleDeg,
          holdEntryPaddingDeg: updatedSettings.holdEntryPaddingDeg,
          holdExitPaddingDeg: updatedSettings.holdExitPaddingDeg,
          holdVarianceThresholdDeg: updatedSettings.holdVarianceThresholdDeg,
          holdExitVarianceMultiplier:
              updatedSettings.holdExitVarianceMultiplier,
          holdEntryVelocityThresholdDegS:
              updatedSettings.holdEntryVelocityThresholdDegS,
          holdReentryVelocityThresholdDegS:
              updatedSettings.holdReentryVelocityThresholdDegS,
          holdStableRequiredMs: updatedSettings.holdStableRequiredMs,
          holdReentryStableRequiredMs:
              updatedSettings.holdReentryStableRequiredMs,
          dropoutGraceMs: updatedSettings.dropoutGraceMs,
        );
        _setupResult = _setupResult.copyWith(
          fusionAxis: _calibrationResult.fusionAxis,
          invertFusionSign: _calibrationResult.invertFusionSign,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Final benchmark thresholds updated.')),
      );
    }
  }

  bool _applyFinalAdjustments({bool showFeedback = true}) {
    try {
      final double averageMaximumSeconds = parsePositiveDouble(
        _averageController.text,
      );
      final double targetHoldSeconds = parsePositiveDouble(
        _targetController.text,
      );
      final double targetRatio =
          _currentTargetRatio() ?? (targetHoldSeconds / averageMaximumSeconds);
      final int amplitude = parseIntInRange(
        _amplitudeController.text,
        min: 1,
        max: 255,
      );
      final double pitchHz = parsePositiveDouble(_pitchController.text);

      setState(() {
        _setupResult = _setupResult.copyWith(
          averageMaximumHoldSeconds: averageMaximumSeconds,
          targetHoldRatio: targetRatio,
          targetHoldSeconds: targetHoldSeconds,
          hapticAmplitude: amplitude,
          hapticPitchHz: pitchHz,
          hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(pitchHz),
          fusionAxis: _calibrationResult.fusionAxis,
          invertFusionSign: _calibrationResult.invertFusionSign,
        );
      });

      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Final confirmation settings updated.')),
        );
      }
      return true;
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return false;
    }
  }

  void _goToRecorder() {
    if (!_applyFinalAdjustments(showFeedback: false)) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RecorderPage(
          userInfo: widget.userInfo,
          setupResult: _setupResult,
          calibrationResult: _calibrationResult,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuidedPageScaffold(
      appBarTitle: 'Final Confirmation',
      stepLabel: 'Step 4 of 5',
      title: 'Confirm The Full Recording Setup',
      subtitle:
          'Review the benchmark thresholds, maximum-hold results, and vibration-triggering setup one final time before formal data collection.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Page 2 Benchmark Thresholds',
          subtitle:
              'These settings most directly affect hold dropout and vibration triggering. You can still adjust them here before entering Page 4.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hold angle range: ${_calibrationResult.holdMinAngleDeg.toStringAsFixed(1)}° to ${_calibrationResult.holdMaxAngleDeg.toStringAsFixed(1)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Dropout buffer / exit padding: ${_calibrationResult.dropoutGraceMs} ms / ${_calibrationResult.holdExitPaddingDeg.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Variance / exit variance: ${_calibrationResult.holdVarianceThresholdDeg.toStringAsFixed(2)}° / ${_calibrationResult.holdExitVarianceMultiplier.toStringAsFixed(2)}x',
              ),
              const SizedBox(height: 6),
              Text(
                'Entry / re-entry velocity: ${_calibrationResult.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${_calibrationResult.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _calibrationResult.fusionAxis,
                decoration: const InputDecoration(labelText: 'Fusion axis'),
                items: const [
                  DropdownMenuItem(value: 'X', child: Text('X')),
                  DropdownMenuItem(value: 'Y', child: Text('Y')),
                  DropdownMenuItem(value: 'Z', child: Text('Z')),
                ],
                onChanged: (String? value) {
                  if (value == null) return;
                  setState(() {
                    _calibrationResult = _calibrationResult.copyWith(
                      fusionAxis: value,
                    );
                  });
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invert sign'),
                value: _calibrationResult.invertFusionSign,
                onChanged: (bool value) {
                  setState(() {
                    _calibrationResult = _calibrationResult.copyWith(
                      invertFusionSign: value,
                    );
                  });
                },
              ),
              OutlinedButton.icon(
                onPressed: _openBenchmarkThresholdReview,
                icon: const Icon(Icons.tune),
                label: const Text('Adjust Benchmark Thresholds'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Page 3 Maximum Hold Duration',
          subtitle:
              'You can still override the computed maximum duration and target values for this session before Page 4 starts.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._setupResult.trials.asMap().entries.map(
                (MapEntry<int, MaximumHoldTrialResult> entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Trial ${entry.key + 1}: ${formatSeconds(entry.value.durationSeconds)}',
                  ),
                ),
              ),
              const Divider(height: 24),
              TextField(
                controller: _averageController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  _syncTargetDurationFromRatio();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Average maximum duration (seconds)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ratioController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingRatio) return;
                  _syncTargetDurationFromRatio();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Target ratio (%)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _targetController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingTarget) return;
                  _syncRatioFromTargetDuration();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Target duration (seconds)',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Haptic / Vibration Triggering Setup',
          subtitle:
              'These final values are what Page 4 will use for haptic vibration and tone timing.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _amplitudeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Haptic amplitude (1-255)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pitchController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Haptic / tone pitch (Hz)',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _applyFinalAdjustments,
                child: const Text('Apply Final Adjustments'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _goToRecorder,
                child: const Text('Confirm and Open Page 4 Recorder'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class RecorderSensitivitySheet extends StatefulWidget {
  final RecorderSensitivitySettings initialSettings;
  final HoldCalibrationResult calibrationResult;
  final String title;
  final String subtitle;
  final String applyLabel;

  const RecorderSensitivitySheet({
    super.key,
    required this.initialSettings,
    required this.calibrationResult,
    this.title = 'Recorder Hold Sensitivity',
    this.subtitle =
        'Adjust how strict the hold detector should be while deciding whether you are still inside the hold phase.',
    this.applyLabel = 'Apply',
  });

  @override
  State<RecorderSensitivitySheet> createState() =>
      _RecorderSensitivitySheetState();
}

class _RecorderSensitivitySheetState extends State<RecorderSensitivitySheet> {
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late final TextEditingController _entryPaddingController;
  late final TextEditingController _exitPaddingController;
  late final TextEditingController _varianceController;
  late final TextEditingController _exitVarianceController;
  late final TextEditingController _entryVelocityController;
  late final TextEditingController _reentryVelocityController;
  late final TextEditingController _holdStableController;
  late final TextEditingController _reentryStableController;
  late final TextEditingController _dropoutGraceController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final RecorderSensitivitySettings baseline = widget.initialSettings;
    _minController = TextEditingController(
      text: baseline.holdMinAngleDeg.toStringAsFixed(2),
    );
    _maxController = TextEditingController(
      text: baseline.holdMaxAngleDeg.toStringAsFixed(2),
    );
    _entryPaddingController = TextEditingController(
      text: baseline.holdEntryPaddingDeg.toStringAsFixed(2),
    );
    _exitPaddingController = TextEditingController(
      text: baseline.holdExitPaddingDeg.toStringAsFixed(2),
    );
    _varianceController = TextEditingController(
      text: baseline.holdVarianceThresholdDeg.toStringAsFixed(2),
    );
    _exitVarianceController = TextEditingController(
      text: baseline.holdExitVarianceMultiplier.toStringAsFixed(2),
    );
    _entryVelocityController = TextEditingController(
      text: baseline.holdEntryVelocityThresholdDegS.toStringAsFixed(1),
    );
    _reentryVelocityController = TextEditingController(
      text: baseline.holdReentryVelocityThresholdDegS.toStringAsFixed(1),
    );
    _holdStableController = TextEditingController(
      text: baseline.holdStableRequiredMs.toString(),
    );
    _reentryStableController = TextEditingController(
      text: baseline.holdReentryStableRequiredMs.toString(),
    );
    _dropoutGraceController = TextEditingController(
      text: baseline.dropoutGraceMs.toString(),
    );
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    _entryPaddingController.dispose();
    _exitPaddingController.dispose();
    _varianceController.dispose();
    _exitVarianceController.dispose();
    _entryVelocityController.dispose();
    _reentryVelocityController.dispose();
    _holdStableController.dispose();
    _reentryStableController.dispose();
    _dropoutGraceController.dispose();
    super.dispose();
  }

  double _parseFiniteDouble(String value, String label) {
    final double? parsed = double.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite) {
      throw FormatException('$label must be a valid number.');
    }
    return parsed;
  }

  double _parsePositiveDouble(String value, String label) {
    final double parsed = _parseFiniteDouble(value, label);
    if (parsed <= 0) {
      throw FormatException('$label must be greater than 0.');
    }
    return parsed;
  }

  int _parseNonNegativeInt(String value, String label) {
    final int? parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < 0) {
      throw FormatException('$label must be 0 or greater.');
    }
    return parsed;
  }

  void _resetToCalibrationDefaults() {
    final RecorderSensitivitySettings defaults =
        RecorderSensitivitySettings.fromCalibration(widget.calibrationResult);
    _minController.text = defaults.holdMinAngleDeg.toStringAsFixed(2);
    _maxController.text = defaults.holdMaxAngleDeg.toStringAsFixed(2);
    _entryPaddingController.text = defaults.holdEntryPaddingDeg.toStringAsFixed(
      2,
    );
    _exitPaddingController.text = defaults.holdExitPaddingDeg.toStringAsFixed(
      2,
    );
    _varianceController.text = defaults.holdVarianceThresholdDeg
        .toStringAsFixed(2);
    _exitVarianceController.text = defaults.holdExitVarianceMultiplier
        .toStringAsFixed(2);
    _entryVelocityController.text = defaults.holdEntryVelocityThresholdDegS
        .toStringAsFixed(1);
    _reentryVelocityController.text = defaults.holdReentryVelocityThresholdDegS
        .toStringAsFixed(1);
    _holdStableController.text = defaults.holdStableRequiredMs.toString();
    _reentryStableController.text = defaults.holdReentryStableRequiredMs
        .toString();
    _dropoutGraceController.text = defaults.dropoutGraceMs.toString();
    setState(() => _errorText = null);
  }

  void _apply() {
    try {
      final double holdMin = _parseFiniteDouble(
        _minController.text,
        'Hold minimum angle',
      );
      final double holdMax = _parseFiniteDouble(
        _maxController.text,
        'Hold maximum angle',
      );
      if (holdMax <= holdMin) {
        throw const FormatException(
          'Hold maximum angle must be greater than hold minimum angle.',
        );
      }

      final RecorderSensitivitySettings nextSettings =
          RecorderSensitivitySettings(
            holdMinAngleDeg: holdMin,
            holdMaxAngleDeg: holdMax,
            holdEntryPaddingDeg: _parsePositiveDouble(
              _entryPaddingController.text,
              'Entry padding',
            ),
            holdExitPaddingDeg: _parsePositiveDouble(
              _exitPaddingController.text,
              'Dropout / micromovement buffer',
            ),
            holdVarianceThresholdDeg: _parsePositiveDouble(
              _varianceController.text,
              'Variance threshold',
            ),
            holdExitVarianceMultiplier: _parsePositiveDouble(
              _exitVarianceController.text,
              'Dropout variance multiplier',
            ),
            holdEntryVelocityThresholdDegS: _parsePositiveDouble(
              _entryVelocityController.text,
              'Entry velocity threshold',
            ),
            holdReentryVelocityThresholdDegS: _parsePositiveDouble(
              _reentryVelocityController.text,
              'Re-entry velocity threshold',
            ),
            holdStableRequiredMs: _parseNonNegativeInt(
              _holdStableController.text,
              'Hold confirm time',
            ),
            holdReentryStableRequiredMs: _parseNonNegativeInt(
              _reentryStableController.text,
              'Re-entry confirm time',
            ),
            dropoutGraceMs: _parseNonNegativeInt(
              _dropoutGraceController.text,
              'Dropout grace time',
            ),
          );
      Navigator.of(context).pop(nextSettings);
    } on FormatException catch (error) {
      setState(() => _errorText = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.subtitle,
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFD9E3F0)),
              ),
              child: const Text(
                'Review these dropout-sensitive controls first: dropout grace time, exit padding, and variance threshold.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 16),
            _SheetNumberField(
              controller: _dropoutGraceController,
              label: 'Dropout grace time (ms)',
              helper: 'Short grace window for small micromovements.',
            ),
            _SheetNumberField(
              controller: _exitPaddingController,
              label: 'Dropout / micromovement buffer (deg)',
              helper: 'Extra range allowed before hold is considered lost.',
            ),
            _SheetNumberField(
              controller: _varianceController,
              label: 'Variance threshold (deg)',
              helper: 'How much angle fluctuation is allowed during hold.',
            ),
            _SheetNumberField(
              controller: _exitVarianceController,
              label: 'Dropout variance multiplier',
              helper: 'Multiplier for the looser dropout check.',
            ),
            _SheetNumberField(
              controller: _minController,
              label: 'Hold minimum angle (deg)',
              signed: true,
            ),
            _SheetNumberField(
              controller: _maxController,
              label: 'Hold maximum angle (deg)',
              signed: true,
            ),
            _SheetNumberField(
              controller: _entryPaddingController,
              label: 'Entry padding (deg)',
              helper: 'Extra range allowed when entering hold.',
            ),
            _SheetNumberField(
              controller: _entryVelocityController,
              label: 'Entry velocity threshold (deg/s)',
            ),
            _SheetNumberField(
              controller: _reentryVelocityController,
              label: 'Re-entry velocity threshold (deg/s)',
            ),
            _SheetNumberField(
              controller: _holdStableController,
              label: 'Hold confirm time (ms)',
              helper: 'How long the signal must stay valid before hold starts.',
            ),
            _SheetNumberField(
              controller: _reentryStableController,
              label: 'Re-entry confirm time (ms)',
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 4),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: Color(0xFFB42318),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetToCalibrationDefaults,
                    child: const Text('Reset to Calibration'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _apply,
                    child: Text(widget.applyLabel),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class LiveStreamPanel extends StatelessWidget {
  final ValueListenable<LiveStreamSnapshot> liveDataListenable;
  final RecorderSensitivitySettings sensitivitySettings;

  const LiveStreamPanel({
    super.key,
    required this.liveDataListenable,
    required this.sensitivitySettings,
  });

  Widget _streamCard({required String title, required List<String> lines}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          ...lines.map(
            (String line) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(line),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: ValueListenableBuilder<LiveStreamSnapshot>(
          valueListenable: liveDataListenable,
          builder: (BuildContext context, LiveStreamSnapshot snapshot, _) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Live Gyroscope and IMU Stream',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'This view updates during recording without cluttering the main recorder screen.',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 16),
                  _streamCard(
                    title: 'Gyroscope',
                    lines: [
                      'X: ${snapshot.gyroX.toStringAsFixed(4)} rad/s',
                      'Y: ${snapshot.gyroY.toStringAsFixed(4)} rad/s',
                      'Z: ${snapshot.gyroZ.toStringAsFixed(4)} rad/s',
                      'Magnitude: ${snapshot.gyroMagnitude.toStringAsFixed(4)} rad/s',
                    ],
                  ),
                  const SizedBox(height: 12),
                  _streamCard(
                    title: 'IMU / Angle State',
                    lines: [
                      'Accel X/Y/Z: ${snapshot.accX.toStringAsFixed(3)}, ${snapshot.accY.toStringAsFixed(3)}, ${snapshot.accZ.toStringAsFixed(3)}',
                      'Accelerometer angle: ${snapshot.accelerometerAngleDeg.toStringAsFixed(2)}°',
                      'Fused angle: ${snapshot.fusedAngleDeg.toStringAsFixed(2)}°',
                      'Angle velocity: ${snapshot.angleVelocityDegS.toStringAsFixed(2)}°/s',
                      'Variance: ${snapshot.varianceDeg.toStringAsFixed(2)}°',
                      'Phase: ${snapshot.phase.name.toUpperCase()}',
                    ],
                  ),
                  const SizedBox(height: 12),
                  _streamCard(
                    title: 'Recorder Hold Settings',
                    lines: [
                      'Hold min / max: ${sensitivitySettings.holdMinAngleDeg.toStringAsFixed(2)}° to ${sensitivitySettings.holdMaxAngleDeg.toStringAsFixed(2)}°',
                      'Entry padding: ${sensitivitySettings.holdEntryPaddingDeg.toStringAsFixed(2)}°',
                      'Exit padding: ${sensitivitySettings.holdExitPaddingDeg.toStringAsFixed(2)}°',
                      'Variance threshold: ${sensitivitySettings.holdVarianceThresholdDeg.toStringAsFixed(2)}°',
                      'Exit variance multiplier: ${sensitivitySettings.holdExitVarianceMultiplier.toStringAsFixed(2)}x',
                      'Entry / re-entry velocity: ${sensitivitySettings.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${sensitivitySettings.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
                      'Hold confirm / dropout grace: ${sensitivitySettings.holdStableRequiredMs} ms / ${sensitivitySettings.dropoutGraceMs} ms',
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class RecorderPage extends StatefulWidget {
  const RecorderPage({
    super.key,
    required this.userInfo,
    required this.setupResult,
    required this.calibrationResult,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;
  final HoldCalibrationResult calibrationResult;

  @override
  State<RecorderPage> createState() => _RecorderPageState();
}

class _RecorderPageState extends State<RecorderPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);
  static const int _holdCandidateGlitchTolerance = 5;
  static const double _motionVelocityThresholdDegS = 1.0;
  static const MethodChannel _downloadsChannel = MethodChannel(
    'dibh_demo/downloads',
  );

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final HapticPulseController _haptics = HapticPulseController();
  final HoldToneController _holdTone = HoldToneController();
  final FlutterTts _missionTts = FlutterTts();
  final List<String> _csvLines = <String>[];
  final ValueNotifier<LiveStreamSnapshot> _liveStreamNotifier =
      ValueNotifier<LiveStreamSnapshot>(const LiveStreamSnapshot.empty());

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSub;

  late RecorderSensitivitySettings _sensitivitySettings;
  bool _isRecording = false;
  bool _missionCompleted = false;
  bool _missionCompletionLogged = false;
  bool _missionSpeechReady = false;
  bool _awaitingHoldReentry = false;
  BreathPhase _phase = BreathPhase.idle;
  String _statusMessage = 'Ready to record.';
  String? _lastCsvPath;

  DateTime? _recordingStartedAt;
  DateTime? _holdCandidateStartedAt;
  DateTime? _holdLossStartedAt;
  int _holdCandidateGlitches = 0;
  DateTime? _currentHoldStartedAt;
  int _currentHoldElapsedMs = 0;
  int _failureCount = 0;

  @override
  void initState() {
    super.initState();
    _sensitivitySettings = RecorderSensitivitySettings.fromCalibration(
      widget.calibrationResult,
    );
    _resetCsv();
    unawaited(_initializeMissionSpeech());
    unawaited(
      _haptics.initialize().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    unawaited(_stopSensors());
    unawaited(_haptics.stop());
    unawaited(_holdTone.dispose());
    unawaited(_missionTts.stop());
    _liveStreamNotifier.dispose();
    super.dispose();
  }

  double get _signedAngleDeg =>
      _tracker.signedAngleDeg(widget.calibrationResult.invertFusionSign);

  double get _holdEnterMinDeg => _sensitivitySettings.holdEnterMinDeg;

  double get _holdEnterMaxDeg => _sensitivitySettings.holdEnterMaxDeg;

  double get _holdExitMinDeg => _sensitivitySettings.holdExitMinDeg;

  double get _holdExitMaxDeg => _sensitivitySettings.holdExitMaxDeg;

  int get _targetHoldMs =>
      (widget.setupResult.targetHoldSeconds * 1000).round();

  int get _maximumThresholdMs =>
      (widget.setupResult.averageMaximumHoldSeconds * 1000).round();

  void _resetCsv() {
    _csvLines
      ..clear()
      ..add(
        'user_name,participant_id,time_ms,acc_x,acc_y,acc_z,gyro_x,gyro_y,gyro_z,gyro_mag,'
        'acc_angle_deg,fused_angle_deg,angle_velocity_deg_s,'
        'hold_min_deg,hold_max_deg,hold_entry_padding_deg,hold_exit_padding_deg,'
        'hold_variance_threshold_deg,hold_exit_variance_multiplier,'
        'hold_entry_velocity_deg_s,hold_reentry_velocity_deg_s,'
        'hold_stable_ms,hold_reentry_stable_ms,hold_dropout_grace_ms,'
        'current_hold_elapsed_ms,target_hold_ms,'
        'maximum_threshold_ms,target_ratio,phase,session_event,failure_count',
      );
  }

  void _resetSessionState() {
    _tracker.reset();
    _phase = BreathPhase.idle;
    _statusMessage = 'Ready to record.';
    _recordingStartedAt = null;
    _holdCandidateStartedAt = null;
    _holdLossStartedAt = null;
    _holdCandidateGlitches = 0;
    _currentHoldStartedAt = null;
    _currentHoldElapsedMs = 0;
    _failureCount = 0;
    _missionCompleted = false;
    _missionCompletionLogged = false;
    unawaited(_missionTts.stop());
    _awaitingHoldReentry = false;
    _resetCsv();
    _liveStreamNotifier.value = const LiveStreamSnapshot.empty();
  }

  Future<void> _initializeMissionSpeech() async {
    try {
      await _missionTts.setLanguage('en-US');
      await _missionTts.setSpeechRate(0.44);
      await _missionTts.setVolume(1.0);
      await _missionTts.setPitch(1.0);
      _missionSpeechReady = true;
    } catch (error) {
      debugPrint('Recorder mission TTS init failed: $error');
    }
  }

  Future<void> _announceMissionComplete() async {
    try {
      if (!_missionSpeechReady) {
        await _initializeMissionSpeech();
      }
      await _missionTts.stop();
      await _missionTts.speak('Mission complete.');
    } catch (error) {
      debugPrint('Recorder mission TTS speak failed: $error');
    }
  }

  Future<void> _startSensors() async {
    await _stopSensors();
    _recordingStartedAt = DateTime.now();

    _accelerometerSub = accelerometerEventStream(samplingPeriod: _samplePeriod)
        .listen(
          _tracker.updateAccelerometer,
          onError: (Object error) =>
              debugPrint('Recorder accelerometer error: $error'),
          cancelOnError: true,
        );
    _gyroscopeSub = gyroscopeEventStream(samplingPeriod: _samplePeriod).listen(
      (GyroscopeEvent event) async {
        if (!_isRecording) return;

        _tracker.updateGyroscope(
          event: event,
          fusionAxis: widget.calibrationResult.fusionAxis,
          invertSign: widget.calibrationResult.invertFusionSign,
        );
        await _updateRecorderPhase();
        if (!_isRecording || _recordingStartedAt == null) return;

        final int timeMs = DateTime.now()
            .difference(_recordingStartedAt!)
            .inMilliseconds;
        _pushLiveStreamSnapshot();
        _csvLines.add(_buildCsvRow(timeMs: timeMs));

        if (mounted) {
          setState(() {});
        }
      },
      onError: (Object error) => debugPrint('Recorder gyroscope error: $error'),
      cancelOnError: true,
    );
  }

  Future<void> _stopSensors() async {
    await _accelerometerSub?.cancel();
    await _gyroscopeSub?.cancel();
    _accelerometerSub = null;
    _gyroscopeSub = null;
  }

  String _buildCsvRow({required int timeMs, String event = ''}) {
    return '${csvEscape(widget.userInfo.name)},'
        '${csvEscape(widget.userInfo.participantId)},'
        '$timeMs,'
        '${_tracker.accX.toStringAsFixed(4)},${_tracker.accY.toStringAsFixed(4)},${_tracker.accZ.toStringAsFixed(4)},'
        '${_tracker.gyroX.toStringAsFixed(4)},${_tracker.gyroY.toStringAsFixed(4)},${_tracker.gyroZ.toStringAsFixed(4)},'
        '${_tracker.gyroMagnitude.toStringAsFixed(4)},'
        '${radToDeg(_tracker.accBreathAngleRad).toStringAsFixed(4)},'
        '${_signedAngleDeg.toStringAsFixed(4)},'
        '${_tracker.smoothedAngleVelocityDegS.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdMinAngleDeg.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdMaxAngleDeg.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdEntryPaddingDeg.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdExitPaddingDeg.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdVarianceThresholdDeg.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdExitVarianceMultiplier.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdEntryVelocityThresholdDegS.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdReentryVelocityThresholdDegS.toStringAsFixed(4)},'
        '${_sensitivitySettings.holdStableRequiredMs},'
        '${_sensitivitySettings.holdReentryStableRequiredMs},'
        '${_sensitivitySettings.dropoutGraceMs},'
        '$_currentHoldElapsedMs,'
        '$_targetHoldMs,'
        '$_maximumThresholdMs,'
        '${widget.setupResult.targetHoldRatio.toStringAsFixed(4)},'
        '${_phase.name},'
        '$event,'
        '$_failureCount';
  }

  void _appendCsvEvent(String event) {
    if (_recordingStartedAt == null) return;
    final int timeMs = DateTime.now()
        .difference(_recordingStartedAt!)
        .inMilliseconds;
    _csvLines.add(_buildCsvRow(timeMs: timeMs, event: event));
  }

  String _buildCsvFileName() {
    final String participantToken = safeFileToken(
      widget.userInfo.participantId,
    );
    final String nameToken = safeFileToken(widget.userInfo.name);

    return 'dibh_${participantToken.isEmpty ? 'session' : participantToken}'
        '_${nameToken.isEmpty ? 'user' : nameToken}'
        '_${DateTime.now().millisecondsSinceEpoch}.csv';
  }

  String _buildCsvContent() => _csvLines.join('\n');

  Future<String> _saveCsv() async {
    final String fileName = _buildCsvFileName();
    final String csvContent = _buildCsvContent();

    if (!kIsWeb && Platform.isAndroid) {
      final String? savedPath = await _downloadsChannel.invokeMethod<String>(
        'saveCsvToDownloads',
        <String, Object>{'fileName': fileName, 'content': csvContent},
      );
      if (savedPath == null || savedPath.isEmpty) {
        throw const FileSystemException(
          'Android did not return a public Downloads path.',
        );
      }
      debugPrint('CSV saved at: $savedPath');
      return savedPath;
    }

    final Directory directory = await getApplicationDocumentsDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final File file = File('${directory.path}/$fileName');
    await file.writeAsString(csvContent);
    debugPrint('CSV saved at: ${file.path}');
    return file.path;
  }

  void _pushLiveStreamSnapshot() {
    _liveStreamNotifier.value = LiveStreamSnapshot(
      accX: _tracker.accX,
      accY: _tracker.accY,
      accZ: _tracker.accZ,
      gyroX: _tracker.gyroX,
      gyroY: _tracker.gyroY,
      gyroZ: _tracker.gyroZ,
      gyroMagnitude: _tracker.gyroMagnitude,
      accelerometerAngleDeg: radToDeg(_tracker.accBreathAngleRad),
      fusedAngleDeg: _signedAngleDeg,
      angleVelocityDegS: _tracker.smoothedAngleVelocityDegS,
      varianceDeg: _tracker.recentVarianceDeg,
      phase: _phase,
    );
  }

  void _openLiveStreamView() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext context) => FractionallySizedBox(
        heightFactor: 0.88,
        child: LiveStreamPanel(
          liveDataListenable: _liveStreamNotifier,
          sensitivitySettings: _sensitivitySettings,
        ),
      ),
    );
  }

  Future<void> _openSensitivitySettings() async {
    final RecorderSensitivitySettings? updatedSettings =
        await showModalBottomSheet<RecorderSensitivitySettings>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (BuildContext _) => RecorderSensitivitySheet(
            initialSettings: _sensitivitySettings,
            calibrationResult: widget.calibrationResult,
          ),
        );

    if (updatedSettings != null && mounted) {
      setState(() {
        _sensitivitySettings = updatedSettings;
        _holdCandidateStartedAt = null;
        _holdLossStartedAt = null;
        _holdCandidateGlitches = 0;
        _statusMessage = _isRecording
            ? 'Recorder sensitivity updated.'
            : 'Recorder sensitivity saved.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recorder hold sensitivity updated.')),
      );
    }
  }

  Future<void> _setPhase(BreathPhase nextPhase) async {
    if (_phase == nextPhase) return;

    _phase = nextPhase;
    if (_phase == BreathPhase.holding) {
      await _haptics.start(
        amplitude: widget.setupResult.hapticAmplitude,
        pitchHz: widget.setupResult.hapticPitchHz,
      );
      await _holdTone.start(pitchHz: widget.setupResult.hapticPitchHz);
    } else {
      await _haptics.stop();
      await _holdTone.stop();
    }
  }

  Future<void> _handleHoldLoss() async {
    _currentHoldStartedAt = null;
    _currentHoldElapsedMs = 0;
    _holdCandidateStartedAt = null;
    _holdLossStartedAt = null;
    _holdCandidateGlitches = 0;
    _awaitingHoldReentry = true;
    await _holdTone.playDropoutAlert(pitchHz: widget.setupResult.hapticPitchHz);

    if (_missionCompleted) {
      _statusMessage = missionCompletePromptMessage;
      return;
    }

    _failureCount += 1;
    _appendCsvEvent('failure');
    _statusMessage = 'Hold lost. Re-enter the hold phase to keep training.';
  }

  Future<void> _markMissionComplete() async {
    if (_missionCompletionLogged) return;
    _missionCompleted = true;
    _missionCompletionLogged = true;
    _appendCsvEvent('mission_complete');
    _statusMessage = missionCompletePromptMessage;
    await _announceMissionComplete();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Mission complete.')));
      setState(() {});
    }
  }

  Future<void> _updateRecorderPhase() async {
    if (!_tracker.hasRecentWindow) return;

    final DateTime now = DateTime.now();
    final double angleDeg = _signedAngleDeg;
    final double varianceDeg = _tracker.recentVarianceDeg;
    final bool flatEnough =
        _tracker.smoothedAngleVelocityDegS.abs() <=
        _sensitivitySettings.holdEntryVelocityThresholdDegS;
    final bool insideEnterBand =
        angleDeg >= _holdEnterMinDeg && angleDeg <= _holdEnterMaxDeg;
    final bool insideExitBand =
        angleDeg >= _holdExitMinDeg && angleDeg <= _holdExitMaxDeg;
    final bool varianceOkEnter =
        varianceDeg <= _sensitivitySettings.holdVarianceThresholdDeg;
    final bool varianceOkExit =
        varianceDeg <= _sensitivitySettings.holdExitVarianceThresholdDeg;
    final bool reentryFlatEnough =
        _tracker.smoothedAngleVelocityDegS.abs() <=
        _sensitivitySettings.holdReentryVelocityThresholdDegS;
    final bool validHoldReentryBand = insideExitBand && varianceOkExit;

    if (_phase == BreathPhase.holding) {
      final bool stillHolding = insideExitBand && varianceOkExit;
      if (stillHolding) {
        _holdLossStartedAt = null;
        _currentHoldStartedAt ??= now;
        _currentHoldElapsedMs = now
            .difference(_currentHoldStartedAt!)
            .inMilliseconds;
        if (!_missionCompleted && _currentHoldElapsedMs >= _targetHoldMs) {
          await _markMissionComplete();
        }
        return;
      }

      _holdLossStartedAt ??= now;
      if (now.difference(_holdLossStartedAt!).inMilliseconds <
          _sensitivitySettings.dropoutGraceMs) {
        return;
      }

      _holdLossStartedAt = null;
      await _setPhase(BreathPhase.idle);
      await _handleHoldLoss();
      if (mounted) setState(() {});
      return;
    }

    if (_awaitingHoldReentry) {
      if (validHoldReentryBand) {
        _holdCandidateStartedAt ??= now;
        _holdCandidateGlitches = 0;
        if (reentryFlatEnough &&
            now.difference(_holdCandidateStartedAt!).inMilliseconds >=
                _sensitivitySettings.holdReentryStableRequiredMs) {
          _awaitingHoldReentry = false;
          _holdCandidateStartedAt = null;
          _holdLossStartedAt = null;
          _holdCandidateGlitches = 0;
          _currentHoldStartedAt = now;
          _currentHoldElapsedMs = 0;
          _statusMessage = _missionCompleted
              ? missionCompletePromptMessage
              : 'Hold re-entered. Timer restarted.';
          await _setPhase(BreathPhase.holding);
          if (mounted) setState(() {});
          return;
        }
      } else {
        _holdCandidateStartedAt = null;
        _holdCandidateGlitches = 0;
      }
    }

    if (insideEnterBand && varianceOkEnter) {
      if (flatEnough) {
        _holdCandidateStartedAt ??= now;
        _holdCandidateGlitches = 0;
      } else if (_holdCandidateStartedAt != null) {
        _holdCandidateGlitches += 1;
        if (_holdCandidateGlitches > _holdCandidateGlitchTolerance) {
          _holdCandidateStartedAt = null;
          _holdCandidateGlitches = 0;
        }
      }

      if (_holdCandidateStartedAt != null &&
          now.difference(_holdCandidateStartedAt!).inMilliseconds >=
              _sensitivitySettings.holdStableRequiredMs) {
        _awaitingHoldReentry = false;
        _holdLossStartedAt = null;
        _currentHoldStartedAt = now;
        _currentHoldElapsedMs = 0;
        _statusMessage = _missionCompleted
            ? missionCompletePromptMessage
            : 'Hold detected. Keep holding.';
        await _setPhase(BreathPhase.holding);
        if (mounted) setState(() {});
        return;
      }
    } else {
      _holdCandidateStartedAt = null;
      _holdCandidateGlitches = 0;
    }

    if (angleDeg < _sensitivitySettings.holdMinAngleDeg) {
      if (_tracker.smoothedAngleVelocityDegS > _motionVelocityThresholdDegS) {
        await _setPhase(BreathPhase.inhaling);
      } else {
        await _setPhase(BreathPhase.idle);
      }
      return;
    }

    if (angleDeg > _sensitivitySettings.holdMaxAngleDeg) {
      if (_tracker.smoothedAngleVelocityDegS < -_motionVelocityThresholdDegS) {
        await _setPhase(BreathPhase.exhaling);
      } else {
        await _setPhase(BreathPhase.idle);
      }
      return;
    }

    await _setPhase(BreathPhase.idle);
  }

  Future<void> _startRecording() async {
    _resetSessionState();
    setState(() {
      _isRecording = true;
      _lastCsvPath = null;
      _statusMessage =
          'Monitoring hold phase. Enter hold to activate haptics and the tone cue.';
    });
    await _startSensors();
  }

  Future<void> _finishRecording({required String finalStatusMessage}) async {
    await _stopSensors();
    await _haptics.stop(cancelActivePulse: true);
    await _holdTone.stop();
    await _missionTts.stop();

    final String savedPath = await _saveCsv();
    _lastCsvPath = savedPath;

    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _phase = BreathPhase.idle;
      _currentHoldStartedAt = null;
      _currentHoldElapsedMs = 0;
      _statusMessage = finalStatusMessage;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('CSV saved to $savedPath')));
  }

  Future<void> _resetRecorder() async {
    await _stopSensors();
    await _haptics.stop(cancelActivePulse: true);
    await _holdTone.stop();
    await _missionTts.stop();
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _lastCsvPath = null;
      _resetSessionState();
      _statusMessage = 'Ready to record.';
    });
  }

  (String, Color) _phaseDisplay() {
    switch (_phase) {
      case BreathPhase.inhaling:
        return ('INHALING', const Color(0xFF1B8E5A));
      case BreathPhase.holding:
        return ('HOLDING', const Color(0xFF0D6EFD));
      case BreathPhase.exhaling:
        return ('EXHALING', const Color(0xFFCC7A00));
      case BreathPhase.idle:
        return ('WAITING', const Color(0xFF6B7280));
    }
  }

  String _recorderActionHintText() {
    if (!_isRecording) {
      return 'Press Start when you are ready to begin recording.';
    }
    if (_missionCompleted) {
      return 'The session will keep recording until you press Stop.';
    }
    return 'Use the Stop button whenever you want to finish the session.';
  }

  Future<void> _stopRecordingFromButton() async {
    if (!_isRecording) return;
    _appendCsvEvent('manual_stop');
    await _finishRecording(finalStatusMessage: 'Recording stopped. CSV saved.');
  }

  @override
  Widget build(BuildContext context) {
    final (String phaseLabel, Color phaseColor) = _phaseDisplay();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Page 4: Recorder'),
        actions: [
          IconButton(
            onPressed: _openSensitivitySettings,
            tooltip: 'Sensitivity',
            icon: const Icon(Icons.tune),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: _openLiveStreamView,
              icon: const Icon(Icons.insights_outlined),
              label: const Text('Live Stream'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                phaseColor.withValues(alpha: 0.12),
                const Color(0xFFF7FAFC),
                Colors.white,
              ],
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: phaseColor.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Text(
                        '${widget.userInfo.name} • ${widget.userInfo.participantId}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      phaseLabel,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: phaseColor,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      (_currentHoldElapsedMs / 1000.0).toStringAsFixed(2),
                      style: const TextStyle(
                        fontSize: 88,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Current hold time (s)',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.black.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Target ${widget.setupResult.targetHoldSeconds.toStringAsFixed(2)} s',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Failures $_failureCount • Max ${widget.setupResult.averageMaximumHoldSeconds.toStringAsFixed(2)} s',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.black.withValues(alpha: 0.65),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: phaseColor.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _statusMessage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _recorderActionHintText(),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black.withValues(alpha: 0.58),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_lastCsvPath != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Last CSV: $_lastCsvPath',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.black.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_isRecording)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _stopRecordingFromButton,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFB42318),
                      foregroundColor: Colors.white,
                      minimumSize: Size.fromHeight(_missionCompleted ? 74 : 66),
                      textStyle: TextStyle(
                        fontSize: _missionCompleted ? 18 : 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: Icon(
                      Icons.stop_circle_outlined,
                      size: _missionCompleted ? 28 : 24,
                    ),
                    label: Text(
                      _missionCompleted
                          ? 'Stop Today\'s Session'
                          : 'Stop Recording',
                    ),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: _startRecording,
                        child: const Text('Start'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _resetRecorder,
                        child: const Text('Reset'),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
