import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:fl_chart/fl_chart.dart';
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

enum SessionAlignmentStage { idle, rest, anchorHold, evaluating, complete }

enum BaselineAttemptPhase {
  idle,
  restCapture,
  inhaleAndHold,
  inhaleDeeper,
  waitingForStability,
  holdDetected,
  withinRange,
  outOfRange,
  microBreathingWarning,
  redoRequired,
  unstableMovement,
  holdEnded,
}

const int defaultHoldStableRequiredMs = 350;
const int defaultHoldReentryStableRequiredMs = 120;
const double defaultHoldEntryVelocityThresholdDegS = 8.0;
const double defaultHoldReentryVelocityThresholdDegS = 14.0;
const double defaultHoldExitVarianceMultiplier = 1.5;
const int defaultHoldDropoutGraceMs = 220;
const int defaultMaximumHoldStableRequiredMs = 700;
const int defaultMaximumHoldExitRequiredMs = 260;
const double defaultMaximumHoldEntryVelocityThresholdDegS = 3.0;
const double defaultMaximumHoldCandidateVarianceThresholdDeg = 1.7;
const double defaultMaximumHoldDirectionalExitDeltaDeg = 1.2;
const double defaultMaximumHoldDirectionalExitVelocityThresholdDegS = 0.8;
const double defaultMaximumHoldBandToleranceFloorDeg = 4.5;
const double defaultMaximumHoldBandToleranceVarianceMultiplier = 4.5;
const double defaultMaximumHoldBandToleranceOffsetDeg = 2.0;
const double defaultMaximumHoldVarianceLimitFloorDeg = 2.4;
const double defaultMaximumHoldVarianceLimitVarianceMultiplier = 3.8;
const double defaultMaximumHoldVarianceLimitOffsetDeg = 1.0;
const double microBreathingPeakWindowSec = 6.0;
const double microBreathingWindowSec = microBreathingPeakWindowSec;
const int microBreathingWarningLimit = 3;
const int microBreathingWarningCooldownMs = 4000;
const int microBreathingAnalysisIntervalMs = 250;
const int microBreathingMinWindowMs = 5000;
const int microBreathingSmoothingWindowSamples = 5;
const double microBreathingInsideBandRatioMin = 0.70;
const int microBreathingMinPeakDistanceMs = 400;
const int microBreathingMaxPeakDistanceMs = 3000;
const int microBreathingValidTurningPointThreshold = 5;
const String microBreathingDetectionMethod = 'peak_trough_oscillation';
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

double varianceOf(List<double> values) {
  if (values.length < 2) return 0.0;
  final double mean = meanOf(values);
  return values.map((value) => pow(value - mean, 2)).reduce((a, b) => a + b) /
      values.length;
}

double medianOf(List<double> values) {
  if (values.isEmpty) return 0.0;
  final List<double> sorted = List<double>.from(values)..sort();
  final int middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) {
    return sorted[middle];
  }
  return (sorted[middle - 1] + sorted[middle]) / 2.0;
}

class HoldPhaseSignalSample {
  final int timeMs;
  final double angleDeltaDeg;
  final bool insideBand;

  const HoldPhaseSignalSample({
    required this.timeMs,
    required this.angleDeltaDeg,
    required this.insideBand,
  });
}

class MicroBreathingDetectionResult {
  final double windowSec;
  final double robustPeakToPeak;
  final int validPeakCount;
  final int validTroughCount;
  final int validTurningPointCount;
  final double insideBandRatio;
  final bool detected;

  const MicroBreathingDetectionResult({
    required this.windowSec,
    required this.robustPeakToPeak,
    required this.validPeakCount,
    required this.validTroughCount,
    required this.validTurningPointCount,
    required this.insideBandRatio,
    required this.detected,
  });
}

class MicroBreathingGuardState {
  final List<HoldPhaseSignalSample> windowSamples = <HoldPhaseSignalSample>[];
  final List<int> eventTimesMs = <int>[];
  final List<double> robustPeakToPeakValues = <double>[];
  final List<double> insideBandRatios = <double>[];
  final List<int> validTurningPointCounts = <int>[];
  final List<int> validPeakCounts = <int>[];
  final List<int> validTroughCounts = <int>[];
  final List<double> warningMarkerSeconds = <double>[];
  DateTime? lastWarningAt;
  DateTime? lastAnalysisAt;
  bool conditionActive = false;
  int warningCountCurrentSet = 0;
  int warningCountTotal = 0;
  bool redoRequired = false;
  String? redoReason;
  MicroBreathingDetectionResult? lastDetection;

  void resetAll() {
    windowSamples.clear();
    eventTimesMs.clear();
    robustPeakToPeakValues.clear();
    insideBandRatios.clear();
    validTurningPointCounts.clear();
    validPeakCounts.clear();
    validTroughCounts.clear();
    warningMarkerSeconds.clear();
    lastWarningAt = null;
    lastAnalysisAt = null;
    conditionActive = false;
    warningCountCurrentSet = 0;
    warningCountTotal = 0;
    redoRequired = false;
    redoReason = null;
    lastDetection = null;
  }

  void resetForNewSet({bool keepHistory = false}) {
    windowSamples.clear();
    lastWarningAt = null;
    lastAnalysisAt = null;
    conditionActive = false;
    warningCountCurrentSet = 0;
    redoRequired = false;
    redoReason = null;
    lastDetection = null;
    if (!keepHistory) {
      eventTimesMs.clear();
      robustPeakToPeakValues.clear();
      insideBandRatios.clear();
      validTurningPointCounts.clear();
      validPeakCounts.clear();
      validTroughCounts.clear();
      warningMarkerSeconds.clear();
      warningCountTotal = 0;
    }
  }

  void clearTransientWindow() {
    windowSamples.clear();
    lastAnalysisAt = null;
    conditionActive = false;
    lastDetection = null;
  }
}

class MicroBreathingGuardUpdate {
  final MicroBreathingDetectionResult? detection;
  final bool triggeredWarning;

  const MicroBreathingGuardUpdate({
    required this.detection,
    required this.triggeredWarning,
  });
}

class _ResidualPoint {
  final int timeMs;
  final double value;

  const _ResidualPoint({required this.timeMs, required this.value});
}

class _TurningPoint {
  final int timeMs;
  final double value;
  final bool isPeak;
  final double prominence;

  const _TurningPoint({
    required this.timeMs,
    required this.value,
    required this.isPeak,
    required this.prominence,
  });
}

double percentileOf(List<double> values, double percentile) {
  if (values.isEmpty) return 0.0;
  final List<double> sorted = List<double>.from(values)..sort();
  final double clamped = percentile.clamp(0.0, 1.0);
  final double rawIndex = (sorted.length - 1) * clamped;
  final int lowerIndex = rawIndex.floor();
  final int upperIndex = rawIndex.ceil();
  if (lowerIndex == upperIndex) {
    return sorted[lowerIndex];
  }
  final double weight = rawIndex - lowerIndex;
  return sorted[lowerIndex] * (1.0 - weight) + sorted[upperIndex] * weight;
}

List<_ResidualPoint> _smoothResidualWindow(
  List<HoldPhaseSignalSample> samples, {
  int windowSize = microBreathingSmoothingWindowSamples,
}) {
  if (samples.isEmpty) return const <_ResidualPoint>[];
  final int halfWindow = max(1, windowSize ~/ 2);
  final List<_ResidualPoint> smoothed = <_ResidualPoint>[];
  for (int index = 0; index < samples.length; index += 1) {
    final int start = max(0, index - halfWindow);
    final int end = min(samples.length - 1, index + halfWindow);
    final List<double> values = <double>[];
    for (int cursor = start; cursor <= end; cursor += 1) {
      values.add(samples[cursor].angleDeltaDeg);
    }
    smoothed.add(
      _ResidualPoint(timeMs: samples[index].timeMs, value: meanOf(values)),
    );
  }
  final double localMedian = medianOf(
    smoothed.map((point) => point.value).toList(),
  );
  return smoothed
      .map(
        (_ResidualPoint point) => _ResidualPoint(
          timeMs: point.timeMs,
          value: point.value - localMedian,
        ),
      )
      .toList();
}

double _turningPointProminence(
  List<_ResidualPoint> points,
  int index, {
  required bool isPeak,
}) {
  final int leftStart = max(0, index - 2);
  final int rightEnd = min(points.length - 1, index + 2);
  final List<double> leftValues = <double>[];
  final List<double> rightValues = <double>[];
  for (int cursor = leftStart; cursor < index; cursor += 1) {
    leftValues.add(points[cursor].value);
  }
  for (int cursor = index + 1; cursor <= rightEnd; cursor += 1) {
    rightValues.add(points[cursor].value);
  }
  if (leftValues.isEmpty || rightValues.isEmpty) return 0.0;
  if (isPeak) {
    final double leftMin = leftValues.reduce(min);
    final double rightMin = rightValues.reduce(min);
    return points[index].value - max(leftMin, rightMin);
  }
  final double leftMax = leftValues.reduce(max);
  final double rightMax = rightValues.reduce(max);
  return min(leftMax, rightMax) - points[index].value;
}

List<_TurningPoint> _detectValidTurningPoints({
  required List<_ResidualPoint> points,
  required double minPeakProminenceDeg,
}) {
  if (points.length < 3) return const <_TurningPoint>[];
  final List<_TurningPoint> accepted = <_TurningPoint>[];

  for (int index = 1; index < points.length - 1; index += 1) {
    final double previous = points[index - 1].value;
    final double current = points[index].value;
    final double next = points[index + 1].value;
    final bool isPeak = current > previous && current >= next;
    final bool isTrough = current < previous && current <= next;
    if (!isPeak && !isTrough) continue;

    final double prominence = _turningPointProminence(
      points,
      index,
      isPeak: isPeak,
    );
    if (prominence < minPeakProminenceDeg) continue;

    final _TurningPoint candidate = _TurningPoint(
      timeMs: points[index].timeMs,
      value: current,
      isPeak: isPeak,
      prominence: prominence,
    );

    if (accepted.isEmpty) {
      accepted.add(candidate);
      continue;
    }

    final _TurningPoint previousPoint = accepted.last;
    final int distanceMs = candidate.timeMs - previousPoint.timeMs;

    if (distanceMs < microBreathingMinPeakDistanceMs) {
      if (candidate.isPeak == previousPoint.isPeak) {
        final bool moreExtreme = candidate.isPeak
            ? candidate.value > previousPoint.value
            : candidate.value < previousPoint.value;
        if (moreExtreme) {
          accepted[accepted.length - 1] = candidate;
        }
      }
      continue;
    }

    if (candidate.isPeak == previousPoint.isPeak) {
      final bool moreExtreme = candidate.isPeak
          ? candidate.value > previousPoint.value
          : candidate.value < previousPoint.value;
      if (moreExtreme) {
        accepted[accepted.length - 1] = candidate;
      }
      continue;
    }

    if (distanceMs > microBreathingMaxPeakDistanceMs) {
      accepted
        ..clear()
        ..add(candidate);
      continue;
    }

    accepted.add(candidate);
  }

  return accepted;
}

MicroBreathingDetectionResult? analyzeMicroBreathingWindow({
  required List<HoldPhaseSignalSample> samples,
  required double holdTargetCenterDeg,
  required double minPeakProminenceDeg,
  required double peakToPeakThreshold,
}) {
  if (samples.length < 2) return null;
  final int durationMs = samples.last.timeMs - samples.first.timeMs;
  if (durationMs < microBreathingMinWindowMs) return null;

  final List<HoldPhaseSignalSample> centeredSamples = samples
      .map(
        (HoldPhaseSignalSample sample) => HoldPhaseSignalSample(
          timeMs: sample.timeMs,
          angleDeltaDeg: sample.angleDeltaDeg - holdTargetCenterDeg,
          insideBand: sample.insideBand,
        ),
      )
      .toList();
  final List<_ResidualPoint> smoothedResiduals = _smoothResidualWindow(
    centeredSamples,
  );
  final List<double> residualValues = smoothedResiduals
      .map((_ResidualPoint point) => point.value)
      .toList();
  final double robustPeakToPeak = residualValues.isEmpty
      ? 0.0
      : percentileOf(residualValues, 0.95) - percentileOf(residualValues, 0.05);
  final List<_TurningPoint> turningPoints = _detectValidTurningPoints(
    points: smoothedResiduals,
    minPeakProminenceDeg: minPeakProminenceDeg,
  );
  final int validPeakCount = turningPoints
      .where((_TurningPoint point) => point.isPeak)
      .length;
  final int validTroughCount = turningPoints.length - validPeakCount;
  final int validTurningPointCount = turningPoints.length;
  final int insideCount = samples
      .where((HoldPhaseSignalSample sample) => sample.insideBand)
      .length;
  final double insideBandRatio = samples.isEmpty
      ? 0.0
      : insideCount / samples.length;
  return MicroBreathingDetectionResult(
    windowSec: durationMs / 1000.0,
    robustPeakToPeak: robustPeakToPeak,
    validPeakCount: validPeakCount,
    validTroughCount: validTroughCount,
    validTurningPointCount: validTurningPointCount,
    insideBandRatio: insideBandRatio,
    detected:
        insideBandRatio >= microBreathingInsideBandRatioMin &&
        validTurningPointCount >= microBreathingValidTurningPointThreshold &&
        robustPeakToPeak >= peakToPeakThreshold,
  );
}

MicroBreathingGuardUpdate updateMicroBreathingGuard({
  required MicroBreathingGuardState state,
  required DateTime now,
  required int sampleTimeMs,
  required double sampleAngleDeltaDeg,
  required bool insideBand,
  required double holdTargetCenterDeg,
  required double minPeakProminenceDeg,
  required double peakToPeakThreshold,
  required double warningMarkerSeconds,
}) {
  state.windowSamples.add(
    HoldPhaseSignalSample(
      timeMs: sampleTimeMs,
      angleDeltaDeg: sampleAngleDeltaDeg,
      insideBand: insideBand,
    ),
  );
  while (state.windowSamples.length > 1 &&
      sampleTimeMs - state.windowSamples.first.timeMs >
          (microBreathingWindowSec * 1000).round()) {
    state.windowSamples.removeAt(0);
  }

  if (state.lastAnalysisAt != null &&
      now.difference(state.lastAnalysisAt!).inMilliseconds <
          microBreathingAnalysisIntervalMs) {
    return MicroBreathingGuardUpdate(
      detection: state.lastDetection,
      triggeredWarning: false,
    );
  }
  state.lastAnalysisAt = now;

  final MicroBreathingDetectionResult? detection = analyzeMicroBreathingWindow(
    samples: state.windowSamples,
    holdTargetCenterDeg: holdTargetCenterDeg,
    minPeakProminenceDeg: minPeakProminenceDeg,
    peakToPeakThreshold: peakToPeakThreshold,
  );
  state.lastDetection = detection;

  if (detection == null) {
    state.conditionActive = false;
    return const MicroBreathingGuardUpdate(
      detection: null,
      triggeredWarning: false,
    );
  }

  bool triggeredWarning = false;
  if (detection.detected) {
    final bool cooldownPassed =
        state.lastWarningAt == null ||
        now.difference(state.lastWarningAt!).inMilliseconds >=
            microBreathingWarningCooldownMs;
    if (!state.conditionActive && cooldownPassed) {
      state.warningCountCurrentSet += 1;
      state.warningCountTotal += 1;
      state.lastWarningAt = now;
      state.eventTimesMs.add(sampleTimeMs);
      state.robustPeakToPeakValues.add(detection.robustPeakToPeak);
      state.insideBandRatios.add(detection.insideBandRatio);
      state.validTurningPointCounts.add(detection.validTurningPointCount);
      state.validPeakCounts.add(detection.validPeakCount);
      state.validTroughCounts.add(detection.validTroughCount);
      state.warningMarkerSeconds.add(warningMarkerSeconds);
      triggeredWarning = true;
    }
    state.conditionActive = true;
  } else {
    state.conditionActive = false;
  }

  return MicroBreathingGuardUpdate(
    detection: detection,
    triggeredWarning: triggeredWarning,
  );
}

Future<void> playMicroBreathingWarningFeedback() async {
  try {
    await SystemSound.play(SystemSoundType.alert);
  } catch (_) {}
  try {
    await HapticFeedback.mediumImpact();
  } catch (_) {}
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

String csvList<T>(Iterable<T> values) =>
    csvEscape(values.map((T value) => value.toString()).join('|'));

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

class PersistedUserSession {
  final UserRegistration userInfo;
  final DateTime registeredAt;

  const PersistedUserSession({
    required this.userInfo,
    required this.registeredAt,
  });

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'name': userInfo.name,
      'participantId': userInfo.participantId,
      'registeredAt': registeredAt.toIso8601String(),
    };
  }

  factory PersistedUserSession.fromJson(Map<String, dynamic> json) {
    return PersistedUserSession(
      userInfo: UserRegistration(
        name: json['name'] as String,
        participantId: json['participantId'] as String,
      ),
      registeredAt: DateTime.parse(json['registeredAt'] as String),
    );
  }
}

class ParticipantProfile {
  final String participantId;
  final String displayName;
  final DateTime createdAt;
  final DateTime studyStartDate;
  final String baselineStatus;
  final List<double> maxHoldAttemptsSec;
  final int maxHoldAttemptsCompleted;
  final double baselineMaxHoldMeanSec;
  final double targetHoldSec;
  final DateTime? baselineCompletedAt;
  final int preferredHapticAmplitude;
  final double preferredHapticPitchHz;
  final String preferredFusionAxis;
  final bool preferredInvertFusionSign;

  const ParticipantProfile({
    required this.participantId,
    required this.displayName,
    required this.createdAt,
    required this.studyStartDate,
    required this.baselineStatus,
    required this.maxHoldAttemptsSec,
    required this.maxHoldAttemptsCompleted,
    required this.baselineMaxHoldMeanSec,
    required this.targetHoldSec,
    required this.baselineCompletedAt,
    required this.preferredHapticAmplitude,
    required this.preferredHapticPitchHz,
    required this.preferredFusionAxis,
    required this.preferredInvertFusionSign,
  });

  bool get hasBaselineSetup =>
      baselineStatus == 'completed' &&
      maxHoldAttemptsCompleted >= 3 &&
      baselineMaxHoldMeanSec > 0 &&
      targetHoldSec > 0;

  bool get hasBaselineProgress =>
      maxHoldAttemptsCompleted > 0 || baselineStatus == 'in_progress';

  ParticipantProfile copyWith({
    String? displayName,
    DateTime? createdAt,
    DateTime? studyStartDate,
    String? baselineStatus,
    List<double>? maxHoldAttemptsSec,
    int? maxHoldAttemptsCompleted,
    double? baselineMaxHoldMeanSec,
    double? targetHoldSec,
    Object? baselineCompletedAt = _participantFieldUnchanged,
    int? preferredHapticAmplitude,
    double? preferredHapticPitchHz,
    String? preferredFusionAxis,
    bool? preferredInvertFusionSign,
  }) {
    return ParticipantProfile(
      participantId: participantId,
      displayName: displayName ?? this.displayName,
      createdAt: createdAt ?? this.createdAt,
      studyStartDate: studyStartDate ?? this.studyStartDate,
      baselineStatus: baselineStatus ?? this.baselineStatus,
      maxHoldAttemptsSec:
          maxHoldAttemptsSec ?? List<double>.from(this.maxHoldAttemptsSec),
      maxHoldAttemptsCompleted:
          maxHoldAttemptsCompleted ?? this.maxHoldAttemptsCompleted,
      baselineMaxHoldMeanSec:
          baselineMaxHoldMeanSec ?? this.baselineMaxHoldMeanSec,
      targetHoldSec: targetHoldSec ?? this.targetHoldSec,
      baselineCompletedAt:
          identical(baselineCompletedAt, _participantFieldUnchanged)
          ? this.baselineCompletedAt
          : baselineCompletedAt as DateTime?,
      preferredHapticAmplitude:
          preferredHapticAmplitude ?? this.preferredHapticAmplitude,
      preferredHapticPitchHz:
          preferredHapticPitchHz ?? this.preferredHapticPitchHz,
      preferredFusionAxis: preferredFusionAxis ?? this.preferredFusionAxis,
      preferredInvertFusionSign:
          preferredInvertFusionSign ?? this.preferredInvertFusionSign,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'participantId': participantId,
      'displayName': displayName,
      'createdAt': createdAt.toIso8601String(),
      'studyStartDate': studyStartDate.toIso8601String(),
      'baselineStatus': baselineStatus,
      'maxHoldAttemptsSec': maxHoldAttemptsSec,
      'maxHoldAttemptsCompleted': maxHoldAttemptsCompleted,
      'baselineMaxHoldMeanSec': baselineMaxHoldMeanSec,
      'targetHoldSec': targetHoldSec,
      'baselineCompletedAt': baselineCompletedAt?.toIso8601String(),
      'preferredHapticAmplitude': preferredHapticAmplitude,
      'preferredHapticPitchHz': preferredHapticPitchHz,
      'preferredFusionAxis': preferredFusionAxis,
      'preferredInvertFusionSign': preferredInvertFusionSign,
    };
  }

  factory ParticipantProfile.fromJson(Map<String, dynamic> json) {
    return ParticipantProfile(
      participantId: json['participantId'] as String,
      displayName: json['displayName'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      studyStartDate: DateTime.parse(json['studyStartDate'] as String),
      baselineStatus:
          json['baselineStatus'] as String? ??
          (((json['baselineMaxHoldMeanSec'] as num?)?.toDouble() ?? 0.0) > 0 &&
                  ((json['targetHoldSec'] as num?)?.toDouble() ?? 0.0) > 0
              ? 'completed'
              : 'not_started'),
      maxHoldAttemptsSec: ((json['maxHoldAttemptsSec'] as List<dynamic>?) ?? [])
          .map((dynamic value) => (value as num).toDouble())
          .toList(),
      maxHoldAttemptsCompleted:
          json['maxHoldAttemptsCompleted'] as int? ??
          ((json['maxHoldAttemptsSec'] as List<dynamic>?)?.length ?? 0),
      baselineMaxHoldMeanSec:
          (json['baselineMaxHoldMeanSec'] as num?)?.toDouble() ?? 0.0,
      targetHoldSec: (json['targetHoldSec'] as num?)?.toDouble() ?? 0.0,
      baselineCompletedAt: (json['baselineCompletedAt'] as String?) == null
          ? null
          : DateTime.parse(json['baselineCompletedAt'] as String),
      preferredHapticAmplitude: json['preferredHapticAmplitude'] as int? ?? 180,
      preferredHapticPitchHz:
          (json['preferredHapticPitchHz'] as num?)?.toDouble() ?? 6.0,
      preferredFusionAxis: json['preferredFusionAxis'] as String? ?? 'X',
      preferredInvertFusionSign:
          json['preferredInvertFusionSign'] as bool? ?? false,
    );
  }
}

const Object _participantFieldUnchanged = Object();

class MaximumHoldTrialResult {
  final double durationSeconds;

  const MaximumHoldTrialResult({required this.durationSeconds});
}

class BaselineThresholdSelection {
  final String participantId;
  final String displayName;
  final String baselineAttemptId;
  final int? studyDayIndex;
  final DateTime timestamp;
  final String holdPositionBandSetting;
  final double rangeMultiplier;
  final String motionSensitivitySetting;
  final double stabilityMultiplier;
  final String alertDelaySetting;
  final double entryDeltaThresholdDeg;
  final int dropoutGraceMs;
  final double? restCenter;
  final double? holdTargetCenter;
  final double? holdUpperBound;
  final double? holdLowerBound;
  final double holdBandHalfWidthDeg;
  final double motionSensitivityValue;
  final int alertDelayValueMs;
  final double? effectiveHoldBandHalfWidth;
  final double? rmsThreshold;
  final double? varianceThreshold;

  const BaselineThresholdSelection({
    required this.participantId,
    required this.displayName,
    required this.baselineAttemptId,
    required this.studyDayIndex,
    required this.timestamp,
    required this.holdPositionBandSetting,
    required this.rangeMultiplier,
    required this.motionSensitivitySetting,
    required this.stabilityMultiplier,
    required this.alertDelaySetting,
    required this.entryDeltaThresholdDeg,
    required this.dropoutGraceMs,
    required this.restCenter,
    required this.holdTargetCenter,
    required this.holdUpperBound,
    required this.holdLowerBound,
    required this.holdBandHalfWidthDeg,
    required this.motionSensitivityValue,
    required this.alertDelayValueMs,
    required this.effectiveHoldBandHalfWidth,
    required this.rmsThreshold,
    required this.varianceThreshold,
  });

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'participantId': participantId,
      'displayName': displayName,
      'baselineAttemptId': baselineAttemptId,
      'studyDayIndex': studyDayIndex,
      'timestamp': timestamp.toIso8601String(),
      'holdPositionBandSetting': holdPositionBandSetting,
      'rangeMultiplier': rangeMultiplier,
      'motionSensitivitySetting': motionSensitivitySetting,
      'stabilityMultiplier': stabilityMultiplier,
      'alertDelaySetting': alertDelaySetting,
      'entryDeltaThresholdDeg': entryDeltaThresholdDeg,
      'dropoutGraceMs': dropoutGraceMs,
      'restCenter': restCenter,
      'holdTargetCenter': holdTargetCenter,
      'holdUpperBound': holdUpperBound,
      'holdLowerBound': holdLowerBound,
      'holdBandHalfWidthDeg': holdBandHalfWidthDeg,
      'motionSensitivityValue': motionSensitivityValue,
      'alertDelayValueMs': alertDelayValueMs,
      'effectiveHoldBandHalfWidth': effectiveHoldBandHalfWidth,
      'rmsThreshold': rmsThreshold,
      'varianceThreshold': varianceThreshold,
    };
  }

  factory BaselineThresholdSelection.fromJson(Map<String, dynamic> json) {
    return BaselineThresholdSelection(
      participantId: json['participantId'] as String,
      displayName: json['displayName'] as String,
      baselineAttemptId: json['baselineAttemptId'] as String,
      studyDayIndex: json['studyDayIndex'] as int?,
      timestamp: DateTime.parse(json['timestamp'] as String),
      holdPositionBandSetting: json['holdPositionBandSetting'] as String,
      rangeMultiplier: (json['rangeMultiplier'] as num).toDouble(),
      motionSensitivitySetting: json['motionSensitivitySetting'] as String,
      stabilityMultiplier: (json['stabilityMultiplier'] as num).toDouble(),
      alertDelaySetting: json['alertDelaySetting'] as String,
      entryDeltaThresholdDeg:
          (json['entryDeltaThresholdDeg'] as num?)?.toDouble() ?? 2.0,
      dropoutGraceMs: json['dropoutGraceMs'] as int,
      restCenter: (json['restCenter'] as num?)?.toDouble(),
      holdTargetCenter: (json['holdTargetCenter'] as num?)?.toDouble(),
      holdUpperBound: (json['holdUpperBound'] as num?)?.toDouble(),
      holdLowerBound: (json['holdLowerBound'] as num?)?.toDouble(),
      holdBandHalfWidthDeg:
          (json['holdBandHalfWidthDeg'] as num?)?.toDouble() ??
          (json['effectiveHoldBandHalfWidth'] as num?)?.toDouble() ??
          2.0,
      motionSensitivityValue:
          (json['motionSensitivityValue'] as num?)?.toDouble() ??
          (json['stabilityMultiplier'] as num?)?.toDouble() ??
          1.0,
      alertDelayValueMs:
          json['alertDelayValueMs'] as int? ??
          json['dropoutGraceMs'] as int? ??
          500,
      effectiveHoldBandHalfWidth: (json['effectiveHoldBandHalfWidth'] as num?)
          ?.toDouble(),
      rmsThreshold: (json['rmsThreshold'] as num?)?.toDouble(),
      varianceThreshold: (json['varianceThreshold'] as num?)?.toDouble(),
    );
  }
}

class BaselineAttemptRecord {
  final String participantId;
  final String displayName;
  final String baselineAttemptId;
  final int attemptIndex;
  final int? studyDayIndex;
  final DateTime startTime;
  final DateTime endTime;
  final double entryDeltaThresholdDeg;
  final double entryMagnitudeAtHoldDetected;
  final String holdEntryMethod;
  final double maxHoldDurationSec;
  final double restCenter;
  final double holdTargetCenter;
  final double holdUpperBound;
  final double holdLowerBound;
  final double effectiveHoldBandHalfWidth;
  final double rmsDuringHold;
  final double varianceDuringHold;
  final BaselineThresholdSelection thresholdSettingsUsed;
  final int microBreathingWarningCount;
  final bool microBreathingRedoRequired;
  final List<int> microBreathingEventTimesMs;
  final double microBreathingWindowSec;
  final List<double> microBreathingRobustPeakToPeakValues;
  final List<double> microBreathingInsideBandRatios;
  final List<int> microBreathingValidTurningPointCounts;
  final List<int> microBreathingValidPeakCounts;
  final List<int> microBreathingValidTroughCounts;
  final bool microBreathingDetectionEnabled;
  final String microBreathingDetectionMethod;
  final String redoReason;

  const BaselineAttemptRecord({
    required this.participantId,
    required this.displayName,
    required this.baselineAttemptId,
    required this.attemptIndex,
    required this.studyDayIndex,
    required this.startTime,
    required this.endTime,
    required this.entryDeltaThresholdDeg,
    required this.entryMagnitudeAtHoldDetected,
    required this.holdEntryMethod,
    required this.maxHoldDurationSec,
    required this.restCenter,
    required this.holdTargetCenter,
    required this.holdUpperBound,
    required this.holdLowerBound,
    required this.effectiveHoldBandHalfWidth,
    required this.rmsDuringHold,
    required this.varianceDuringHold,
    required this.thresholdSettingsUsed,
    this.microBreathingWarningCount = 0,
    this.microBreathingRedoRequired = false,
    this.microBreathingEventTimesMs = const <int>[],
    this.microBreathingWindowSec = 5.0,
    this.microBreathingRobustPeakToPeakValues = const <double>[],
    this.microBreathingInsideBandRatios = const <double>[],
    this.microBreathingValidTurningPointCounts = const <int>[],
    this.microBreathingValidPeakCounts = const <int>[],
    this.microBreathingValidTroughCounts = const <int>[],
    this.microBreathingDetectionEnabled = true,
    this.microBreathingDetectionMethod = 'peak_trough_oscillation',
    this.redoReason = '',
  });

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'participant_id': participantId,
      'display_name': displayName,
      'baselineAttemptId': baselineAttemptId,
      'attempt_index': attemptIndex,
      'studyDayIndex': studyDayIndex,
      'start_time': startTime.toIso8601String(),
      'end_time': endTime.toIso8601String(),
      'entry_delta_threshold_deg': entryDeltaThresholdDeg,
      'entry_magnitude_at_hold_detected': entryMagnitudeAtHoldDetected,
      'hold_entry_method': holdEntryMethod,
      'max_hold_duration_sec': maxHoldDurationSec,
      'rest_center': restCenter,
      'hold_target_center': holdTargetCenter,
      'hold_upper_bound': holdUpperBound,
      'hold_lower_bound': holdLowerBound,
      'effectiveHoldBandHalfWidth': effectiveHoldBandHalfWidth,
      'holdBandHalfWidthDeg': thresholdSettingsUsed.holdBandHalfWidthDeg,
      'stabilityMultiplier': thresholdSettingsUsed.motionSensitivityValue,
      'effectiveRmsThreshold': thresholdSettingsUsed.rmsThreshold,
      'effectiveVarianceThreshold': thresholdSettingsUsed.varianceThreshold,
      'dropoutGraceMs': thresholdSettingsUsed.alertDelayValueMs,
      'rms_during_hold': rmsDuringHold,
      'variance_during_hold': varianceDuringHold,
      'micro_breathing_warning_count': microBreathingWarningCount,
      'micro_breathing_redo_required': microBreathingRedoRequired,
      'micro_breathing_event_times_ms': microBreathingEventTimesMs,
      'micro_breathing_window_sec': microBreathingWindowSec,
      'micro_breathing_robust_peak_to_peak_values':
          microBreathingRobustPeakToPeakValues,
      'micro_breathing_inside_band_ratios': microBreathingInsideBandRatios,
      'micro_breathing_valid_turning_point_counts':
          microBreathingValidTurningPointCounts,
      'micro_breathing_valid_peak_counts': microBreathingValidPeakCounts,
      'micro_breathing_valid_trough_counts': microBreathingValidTroughCounts,
      'micro_breathing_detection_enabled': microBreathingDetectionEnabled,
      'micro_breathing_detection_method': microBreathingDetectionMethod,
      'redo_reason': redoReason,
      'threshold_settings_used': thresholdSettingsUsed.toJson(),
    };
  }

  factory BaselineAttemptRecord.fromJson(Map<String, dynamic> json) {
    return BaselineAttemptRecord(
      participantId:
          json['participant_id'] as String? ?? json['participantId'] as String,
      displayName:
          json['display_name'] as String? ?? json['displayName'] as String,
      baselineAttemptId: json['baselineAttemptId'] as String,
      attemptIndex:
          json['attempt_index'] as int? ?? json['attemptIndex'] as int,
      studyDayIndex: json['studyDayIndex'] as int?,
      startTime: DateTime.parse(
        json['start_time'] as String? ?? json['startTime'] as String,
      ),
      endTime: DateTime.parse(
        json['end_time'] as String? ?? json['endTime'] as String,
      ),
      entryDeltaThresholdDeg:
          (json['entry_delta_threshold_deg'] as num? ??
                  json['entryDeltaThresholdDeg'] as num? ??
                  (json['threshold_settings_used']
                          as Map<String, dynamic>?)?['entryDeltaThresholdDeg']
                      as num? ??
                  (json['thresholdSettingsUsed']
                          as Map<String, dynamic>?)?['entryDeltaThresholdDeg']
                      as num? ??
                  2.0)
              .toDouble(),
      entryMagnitudeAtHoldDetected:
          (json['entry_magnitude_at_hold_detected'] as num? ??
                  json['entryMagnitudeAtHoldDetected'] as num? ??
                  0.0)
              .toDouble(),
      holdEntryMethod:
          json['hold_entry_method'] as String? ??
          json['holdEntryMethod'] as String? ??
          'auto',
      maxHoldDurationSec:
          (json['max_hold_duration_sec'] as num? ??
                  json['maxHoldDurationSec'] as num)
              .toDouble(),
      restCenter: (json['rest_center'] as num? ?? json['restCenter'] as num)
          .toDouble(),
      holdTargetCenter:
          (json['hold_target_center'] as num? ??
                  json['holdTargetCenter'] as num)
              .toDouble(),
      holdUpperBound:
          (json['hold_upper_bound'] as num? ?? json['holdUpperBound'] as num)
              .toDouble(),
      holdLowerBound:
          (json['hold_lower_bound'] as num? ?? json['holdLowerBound'] as num)
              .toDouble(),
      effectiveHoldBandHalfWidth: (json['effectiveHoldBandHalfWidth'] as num)
          .toDouble(),
      rmsDuringHold:
          (json['rms_during_hold'] as num? ?? json['rmsDuringHold'] as num)
              .toDouble(),
      varianceDuringHold:
          (json['variance_during_hold'] as num? ??
                  json['varianceDuringHold'] as num)
              .toDouble(),
      microBreathingWarningCount:
          json['micro_breathing_warning_count'] as int? ??
          json['microBreathingWarningCount'] as int? ??
          0,
      microBreathingRedoRequired:
          json['micro_breathing_redo_required'] as bool? ??
          json['microBreathingRedoRequired'] as bool? ??
          false,
      microBreathingEventTimesMs:
          ((json['micro_breathing_event_times_ms'] as List<dynamic>?) ??
                  (json['microBreathingEventTimesMs'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingWindowSec:
          (json['micro_breathing_window_sec'] as num?)?.toDouble() ??
          (json['microBreathingWindowSec'] as num?)?.toDouble() ??
          5.0,
      microBreathingRobustPeakToPeakValues:
          ((json['micro_breathing_robust_peak_to_peak_values']
                      as List<dynamic>?) ??
                  (json['microBreathingRobustPeakToPeakValues']
                      as List<dynamic>?) ??
                  (json['micro_breathing_peak_to_peak_values']
                      as List<dynamic>?) ??
                  (json['microBreathingPeakToPeakValues'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(),
      microBreathingInsideBandRatios:
          ((json['micro_breathing_inside_band_ratios'] as List<dynamic>?) ??
                  (json['microBreathingInsideBandRatios'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(),
      microBreathingValidTurningPointCounts:
          ((json['micro_breathing_valid_turning_point_counts']
                      as List<dynamic>?) ??
                  (json['microBreathingValidTurningPointCounts']
                      as List<dynamic>?) ??
                  (json['micro_breathing_zero_crossing_counts']
                      as List<dynamic>?) ??
                  (json['microBreathingZeroCrossingCounts']
                      as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingValidPeakCounts:
          ((json['micro_breathing_valid_peak_counts'] as List<dynamic>?) ??
                  (json['microBreathingValidPeakCounts'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingValidTroughCounts:
          ((json['micro_breathing_valid_trough_counts'] as List<dynamic>?) ??
                  (json['microBreathingValidTroughCounts'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingDetectionEnabled:
          json['micro_breathing_detection_enabled'] as bool? ??
          json['microBreathingDetectionEnabled'] as bool? ??
          true,
      microBreathingDetectionMethod:
          json['micro_breathing_detection_method'] as String? ??
          json['microBreathingDetectionMethod'] as String? ??
          'peak_trough_oscillation',
      redoReason:
          json['redo_reason'] as String? ?? json['redoReason'] as String? ?? '',
      thresholdSettingsUsed: BaselineThresholdSelection.fromJson(
        json['threshold_settings_used'] as Map<String, dynamic>? ??
            json['thresholdSettingsUsed'] as Map<String, dynamic>,
      ),
    );
  }
}

class TrainingSessionSummary {
  final String userId;
  final String displayName;
  final String sessionId;
  final String day;
  final int studyDayIndex;
  final int trainingIndex;
  final DateTime completedAt;
  final double bestHoldDurationSec;
  final double holdRmsDeg;
  final double holdVarianceDeg;
  final int failureCount;
  final bool missionCompleted;
  final bool alignmentPassed;
  final String alignmentFailureReason;
  final String calibrationProfileIdUsed;
  final String thresholdSource;
  final bool fullRecalibrationTriggered;
  final double? currentRestCenter;
  final double? currentAnchorHoldCenter;
  final double? currentRestToHoldDelta;
  final double? sessionTargetHoldCenter;
  final double? sessionHoldMin;
  final double? sessionHoldMax;
  final String csvPath;
  final String summaryJsonPath;
  final double targetHoldSec;
  final double baselineMaximumHoldSec;
  final int microBreathingWarningCount;
  final bool microBreathingRedoRequired;
  final List<int> microBreathingEventTimesMs;
  final double microBreathingWindowSec;
  final List<double> microBreathingRobustPeakToPeakValues;
  final List<double> microBreathingInsideBandRatios;
  final List<int> microBreathingValidTurningPointCounts;
  final List<int> microBreathingValidPeakCounts;
  final List<int> microBreathingValidTroughCounts;
  final bool microBreathingDetectionEnabled;
  final String microBreathingDetectionMethod;
  final String redoReason;

  const TrainingSessionSummary({
    required this.userId,
    required this.displayName,
    required this.sessionId,
    required this.day,
    required this.studyDayIndex,
    required this.trainingIndex,
    required this.completedAt,
    required this.bestHoldDurationSec,
    required this.holdRmsDeg,
    required this.holdVarianceDeg,
    required this.failureCount,
    required this.missionCompleted,
    required this.alignmentPassed,
    required this.alignmentFailureReason,
    required this.calibrationProfileIdUsed,
    required this.thresholdSource,
    required this.fullRecalibrationTriggered,
    required this.currentRestCenter,
    required this.currentAnchorHoldCenter,
    required this.currentRestToHoldDelta,
    required this.sessionTargetHoldCenter,
    required this.sessionHoldMin,
    required this.sessionHoldMax,
    required this.csvPath,
    required this.summaryJsonPath,
    required this.targetHoldSec,
    required this.baselineMaximumHoldSec,
    this.microBreathingWarningCount = 0,
    this.microBreathingRedoRequired = false,
    this.microBreathingEventTimesMs = const <int>[],
    this.microBreathingWindowSec = 5.0,
    this.microBreathingRobustPeakToPeakValues = const <double>[],
    this.microBreathingInsideBandRatios = const <double>[],
    this.microBreathingValidTurningPointCounts = const <int>[],
    this.microBreathingValidPeakCounts = const <int>[],
    this.microBreathingValidTroughCounts = const <int>[],
    this.microBreathingDetectionEnabled = true,
    this.microBreathingDetectionMethod = 'peak_trough_oscillation',
    this.redoReason = '',
  });

  String get sessionStatus => missionCompleted ? 'completed' : 'incomplete';

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'userId': userId,
      'displayName': displayName,
      'sessionId': sessionId,
      'day': day,
      'studyDayIndex': studyDayIndex,
      'trainingIndex': trainingIndex,
      'completedAt': completedAt.toIso8601String(),
      'bestHoldDurationSec': bestHoldDurationSec,
      'holdRmsDeg': holdRmsDeg,
      'holdVarianceDeg': holdVarianceDeg,
      'failureCount': failureCount,
      'missionCompleted': missionCompleted,
      'alignmentPassed': alignmentPassed,
      'alignmentFailureReason': alignmentFailureReason,
      'calibrationProfileIdUsed': calibrationProfileIdUsed,
      'thresholdSource': thresholdSource,
      'fullRecalibrationTriggered': fullRecalibrationTriggered,
      'currentRestCenter': currentRestCenter,
      'currentAnchorHoldCenter': currentAnchorHoldCenter,
      'currentRestToHoldDelta': currentRestToHoldDelta,
      'sessionTargetHoldCenter': sessionTargetHoldCenter,
      'sessionHoldMin': sessionHoldMin,
      'sessionHoldMax': sessionHoldMax,
      'csvPath': csvPath,
      'summaryJsonPath': summaryJsonPath,
      'targetHoldSec': targetHoldSec,
      'baselineMaximumHoldSec': baselineMaximumHoldSec,
      'microBreathingWarningCount': microBreathingWarningCount,
      'microBreathingRedoRequired': microBreathingRedoRequired,
      'microBreathingEventTimesMs': microBreathingEventTimesMs,
      'microBreathingWindowSec': microBreathingWindowSec,
      'microBreathingRobustPeakToPeakValues':
          microBreathingRobustPeakToPeakValues,
      'microBreathingInsideBandRatios': microBreathingInsideBandRatios,
      'microBreathingValidTurningPointCounts':
          microBreathingValidTurningPointCounts,
      'microBreathingValidPeakCounts': microBreathingValidPeakCounts,
      'microBreathingValidTroughCounts': microBreathingValidTroughCounts,
      'microBreathingDetectionEnabled': microBreathingDetectionEnabled,
      'microBreathingDetectionMethod': microBreathingDetectionMethod,
      'redoReason': redoReason,
    };
  }

  factory TrainingSessionSummary.fromJson(Map<String, dynamic> json) {
    return TrainingSessionSummary(
      userId: json['userId'] as String,
      displayName:
          json['displayName'] as String? ??
          json['userName'] as String? ??
          json['userId'] as String,
      sessionId: json['sessionId'] as String,
      day: json['day'] as String,
      studyDayIndex: json['studyDayIndex'] as int? ?? 1,
      trainingIndex: json['trainingIndex'] as int,
      completedAt: DateTime.parse(json['completedAt'] as String),
      bestHoldDurationSec: (json['bestHoldDurationSec'] as num).toDouble(),
      holdRmsDeg: (json['holdRmsDeg'] as num).toDouble(),
      holdVarianceDeg: (json['holdVarianceDeg'] as num).toDouble(),
      failureCount: json['failureCount'] as int,
      missionCompleted: json['missionCompleted'] as bool,
      alignmentPassed: json['alignmentPassed'] as bool,
      alignmentFailureReason: json['alignmentFailureReason'] as String,
      calibrationProfileIdUsed: json['calibrationProfileIdUsed'] as String,
      thresholdSource: json['thresholdSource'] as String,
      fullRecalibrationTriggered:
          json['fullRecalibrationTriggered'] as bool? ?? false,
      currentRestCenter: (json['currentRestCenter'] as num?)?.toDouble(),
      currentAnchorHoldCenter: (json['currentAnchorHoldCenter'] as num?)
          ?.toDouble(),
      currentRestToHoldDelta: (json['currentRestToHoldDelta'] as num?)
          ?.toDouble(),
      sessionTargetHoldCenter: (json['sessionTargetHoldCenter'] as num?)
          ?.toDouble(),
      sessionHoldMin: (json['sessionHoldMin'] as num?)?.toDouble(),
      sessionHoldMax: (json['sessionHoldMax'] as num?)?.toDouble(),
      csvPath: json['csvPath'] as String? ?? '',
      summaryJsonPath: json['summaryJsonPath'] as String? ?? '',
      targetHoldSec: (json['targetHoldSec'] as num).toDouble(),
      baselineMaximumHoldSec: (json['baselineMaximumHoldSec'] as num)
          .toDouble(),
      microBreathingWarningCount:
          json['microBreathingWarningCount'] as int? ?? 0,
      microBreathingRedoRequired:
          json['microBreathingRedoRequired'] as bool? ?? false,
      microBreathingEventTimesMs:
          ((json['microBreathingEventTimesMs'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingWindowSec:
          (json['microBreathingWindowSec'] as num?)?.toDouble() ?? 5.0,
      microBreathingRobustPeakToPeakValues:
          ((json['microBreathingRobustPeakToPeakValues'] as List<dynamic>?) ??
                  (json['microBreathingPeakToPeakValues'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(),
      microBreathingInsideBandRatios:
          ((json['microBreathingInsideBandRatios'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toDouble())
              .toList(),
      microBreathingValidTurningPointCounts:
          ((json['microBreathingValidTurningPointCounts'] as List<dynamic>?) ??
                  (json['microBreathingZeroCrossingCounts']
                      as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingValidPeakCounts:
          ((json['microBreathingValidPeakCounts'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingValidTroughCounts:
          ((json['microBreathingValidTroughCounts'] as List<dynamic>?) ??
                  const <dynamic>[])
              .map((dynamic value) => (value as num).toInt())
              .toList(),
      microBreathingDetectionEnabled:
          json['microBreathingDetectionEnabled'] as bool? ?? true,
      microBreathingDetectionMethod:
          json['microBreathingDetectionMethod'] as String? ??
          'peak_trough_oscillation',
      redoReason: json['redoReason'] as String? ?? '',
    );
  }
}

class DayTrainingRecord {
  final String participantId;
  final String displayName;
  final String calendarDate;
  final int studyDayIndex;
  final String? activeDailyCalibrationProfileId;
  final int trainCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const DayTrainingRecord({
    required this.participantId,
    required this.displayName,
    required this.calendarDate,
    required this.studyDayIndex,
    required this.activeDailyCalibrationProfileId,
    required this.trainCount,
    required this.createdAt,
    required this.updatedAt,
  });

  DayTrainingRecord copyWith({
    String? displayName,
    String? calendarDate,
    int? studyDayIndex,
    String? activeDailyCalibrationProfileId,
    int? trainCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DayTrainingRecord(
      participantId: participantId,
      displayName: displayName ?? this.displayName,
      calendarDate: calendarDate ?? this.calendarDate,
      studyDayIndex: studyDayIndex ?? this.studyDayIndex,
      activeDailyCalibrationProfileId:
          activeDailyCalibrationProfileId ??
          this.activeDailyCalibrationProfileId,
      trainCount: trainCount ?? this.trainCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'participantId': participantId,
      'displayName': displayName,
      'calendarDate': calendarDate,
      'studyDayIndex': studyDayIndex,
      'activeDailyCalibrationProfileId': activeDailyCalibrationProfileId,
      'trainCount': trainCount,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory DayTrainingRecord.fromJson(Map<String, dynamic> json) {
    return DayTrainingRecord(
      participantId: json['participantId'] as String,
      displayName: json['displayName'] as String,
      calendarDate: json['calendarDate'] as String,
      studyDayIndex: json['studyDayIndex'] as int,
      activeDailyCalibrationProfileId:
          json['activeDailyCalibrationProfileId'] as String?,
      trainCount: json['trainCount'] as int? ?? 0,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }
}

class TrainingSessionRecord {
  final String sessionId;
  final String participantId;
  final String displayName;
  final DateTime calendarDate;
  final int studyDayIndex;
  final int trainingIndex;
  final DateTime? startTime;
  final DateTime? endTime;
  final double? durationSec;
  final double? rms;
  final double? variance;
  final int? failureCount;
  final bool alignmentPassed;
  final String alignmentFailureReason;
  final String calibrationProfileIdUsed;
  final String rawCsvPath;
  final String summaryJsonPath;
  final int microBreathingWarningCount;
  final bool microBreathingRedoRequired;
  final String redoReason;

  const TrainingSessionRecord({
    required this.sessionId,
    required this.participantId,
    required this.displayName,
    required this.calendarDate,
    required this.studyDayIndex,
    required this.trainingIndex,
    required this.startTime,
    required this.endTime,
    required this.durationSec,
    required this.rms,
    required this.variance,
    required this.failureCount,
    required this.alignmentPassed,
    required this.alignmentFailureReason,
    required this.calibrationProfileIdUsed,
    required this.rawCsvPath,
    required this.summaryJsonPath,
    this.microBreathingWarningCount = 0,
    this.microBreathingRedoRequired = false,
    this.redoReason = '',
  });

  String get label => 'D$studyDayIndex-S$trainingIndex';

  bool get isCompletedValid =>
      durationSec != null &&
      trainingIndex > 0 &&
      studyDayIndex > 0 &&
      durationSec!.isFinite;

  factory TrainingSessionRecord.fromSummary({
    required TrainingSessionSummary summary,
    required DateTime registeredAt,
    required String summaryJsonPath,
  }) {
    final DateTime fallbackDate = DateTime(
      summary.completedAt.year,
      summary.completedAt.month,
      summary.completedAt.day,
    );
    final DateTime parsedCalendarDate = DateTime.tryParse(summary.day) != null
        ? DateTime.parse(summary.day)
        : fallbackDate;
    final DateTime normalizedCalendarDate = DateTime(
      parsedCalendarDate.year,
      parsedCalendarDate.month,
      parsedCalendarDate.day,
    );
    final DateTime normalizedRegisteredDate = DateTime(
      registeredAt.year,
      registeredAt.month,
      registeredAt.day,
    );
    final int studyDayIndex = max(
      1,
      normalizedCalendarDate.difference(normalizedRegisteredDate).inDays + 1,
    );
    return TrainingSessionRecord(
      sessionId: summary.sessionId,
      participantId: summary.userId,
      displayName: summary.displayName,
      calendarDate: normalizedCalendarDate,
      studyDayIndex: summary.studyDayIndex > 0
          ? summary.studyDayIndex
          : studyDayIndex,
      trainingIndex: summary.trainingIndex,
      startTime: summary.completedAt,
      endTime: summary.completedAt,
      durationSec: summary.bestHoldDurationSec.isFinite
          ? summary.bestHoldDurationSec
          : null,
      rms: summary.holdRmsDeg.isFinite ? summary.holdRmsDeg : null,
      variance: summary.holdVarianceDeg.isFinite
          ? summary.holdVarianceDeg
          : null,
      failureCount: summary.failureCount,
      alignmentPassed: summary.alignmentPassed,
      alignmentFailureReason: summary.alignmentFailureReason,
      calibrationProfileIdUsed: summary.calibrationProfileIdUsed,
      rawCsvPath: summary.csvPath,
      summaryJsonPath: summary.summaryJsonPath.isEmpty
          ? summaryJsonPath
          : summary.summaryJsonPath,
      microBreathingWarningCount: summary.microBreathingWarningCount,
      microBreathingRedoRequired: summary.microBreathingRedoRequired,
      redoReason: summary.redoReason,
    );
  }
}

class SessionDeltaPoint {
  final String label;
  final int studyDayIndex;
  final int trainingIndex;
  final double? durationPctChange;
  final double? variancePctChange;
  final double? rmsPctChange;

  const SessionDeltaPoint({
    required this.label,
    required this.studyDayIndex,
    required this.trainingIndex,
    required this.durationPctChange,
    required this.variancePctChange,
    required this.rmsPctChange,
  });
}

class SessionAggregatePoint {
  final int trainingIndex;
  final double? meanDuration;
  final double? sdDuration;
  final double? meanVariance;
  final double? sdVariance;
  final double? meanRms;
  final double? sdRms;
  final int count;

  const SessionAggregatePoint({
    required this.trainingIndex,
    required this.meanDuration,
    required this.sdDuration,
    required this.meanVariance,
    required this.sdVariance,
    required this.meanRms,
    required this.sdRms,
    required this.count,
  });
}

double? mean(List<double> values) {
  if (values.isEmpty) return null;
  return values.reduce((double a, double b) => a + b) / values.length;
}

double? sampleSd(List<double> values) {
  if (values.length < 2) return null;
  final double? center = mean(values);
  if (center == null) return null;
  final double sumSquares = values.fold<double>(
    0.0,
    (double sum, double value) => sum + pow(value - center, 2).toDouble(),
  );
  return sqrt(sumSquares / (values.length - 1));
}

double? safePctChange(double? previous, double? current) {
  if (previous == null || current == null || previous == 0) return null;
  return ((current - previous) / previous) * 100.0;
}

List<TrainingSessionRecord> getSortedCompletedSessions(
  List<TrainingSessionRecord> records,
) {
  final List<TrainingSessionRecord> completed = records
      .where((TrainingSessionRecord record) => record.isCompletedValid)
      .toList();
  completed.sort((TrainingSessionRecord a, TrainingSessionRecord b) {
    final int dayCompare = a.studyDayIndex.compareTo(b.studyDayIndex);
    if (dayCompare != 0) return dayCompare;
    final int trainingCompare = a.trainingIndex.compareTo(b.trainingIndex);
    if (trainingCompare != 0) return trainingCompare;
    final DateTime aTime = a.startTime ?? a.endTime ?? a.calendarDate;
    final DateTime bTime = b.startTime ?? b.endTime ?? b.calendarDate;
    return aTime.compareTo(bTime);
  });
  return completed;
}

List<SessionDeltaPoint> buildConsecutiveSessionTrend(
  List<TrainingSessionRecord> records,
) {
  final List<TrainingSessionRecord> sorted = getSortedCompletedSessions(
    records,
  );
  if (sorted.length < 2) return <SessionDeltaPoint>[];

  final List<SessionDeltaPoint> deltas = <SessionDeltaPoint>[];
  for (int index = 1; index < sorted.length; index += 1) {
    final TrainingSessionRecord previous = sorted[index - 1];
    final TrainingSessionRecord current = sorted[index];
    deltas.add(
      SessionDeltaPoint(
        label: current.label,
        studyDayIndex: current.studyDayIndex,
        trainingIndex: current.trainingIndex,
        durationPctChange: safePctChange(
          previous.durationSec,
          current.durationSec,
        ),
        variancePctChange: safePctChange(previous.variance, current.variance),
        rmsPctChange: safePctChange(previous.rms, current.rms),
      ),
    );
  }
  return deltas;
}

List<SessionAggregatePoint> buildPerSessionIndexTrend(
  List<TrainingSessionRecord> records,
) {
  final List<TrainingSessionRecord> sorted = getSortedCompletedSessions(
    records,
  );
  if (sorted.isEmpty) return <SessionAggregatePoint>[];

  final Map<int, List<TrainingSessionRecord>> grouped =
      <int, List<TrainingSessionRecord>>{};
  for (final TrainingSessionRecord record in sorted) {
    grouped
        .putIfAbsent(record.trainingIndex, () => <TrainingSessionRecord>[])
        .add(record);
  }

  final List<int> sessionIndices = grouped.keys.toList()..sort();
  return sessionIndices.map((int trainingIndex) {
    final List<TrainingSessionRecord> bucket = grouped[trainingIndex]!;
    final List<double> durations = bucket
        .map((TrainingSessionRecord record) => record.durationSec)
        .whereType<double>()
        .toList();
    final List<double> variances = bucket
        .map((TrainingSessionRecord record) => record.variance)
        .whereType<double>()
        .toList();
    final List<double> rmsValues = bucket
        .map((TrainingSessionRecord record) => record.rms)
        .whereType<double>()
        .toList();

    return SessionAggregatePoint(
      trainingIndex: trainingIndex,
      meanDuration: mean(durations),
      sdDuration: sampleSd(durations),
      meanVariance: mean(variances),
      sdVariance: sampleSd(variances),
      meanRms: mean(rmsValues),
      sdRms: sampleSd(rmsValues),
      count: bucket.length,
    );
  }).toList();
}

class MaximumHoldThresholdSettings {
  final int holdStableRequiredMs;
  final int holdExitRequiredMs;
  final double holdEntryVelocityThresholdDegS;
  final double candidateVarianceThresholdDeg;
  final double directionalExitDeltaDeg;
  final double directionalExitVelocityThresholdDegS;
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
    required this.directionalExitDeltaDeg,
    required this.directionalExitVelocityThresholdDegS,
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
      directionalExitDeltaDeg: defaultMaximumHoldDirectionalExitDeltaDeg,
      directionalExitVelocityThresholdDegS:
          defaultMaximumHoldDirectionalExitVelocityThresholdDegS,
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

class FullCalibrationProfile {
  final String userId;
  final String calibrationProfileId;
  final DateTime createdAt;
  final double baselineMaxHoldMeanSec;
  final double targetHoldSec;
  final double fullCalibrationRestCenter;
  final double fullCalibrationHoldCenter;
  final double restToHoldDelta;
  final double holdBandHalfWidth;
  final double holdMinRelative;
  final double holdMaxRelative;
  final double stabilityRmsThreshold;
  final double stabilityVarianceThreshold;
  final double entryVelocityThreshold;
  final double exitVelocityThreshold;
  final int dropoutGraceMs;
  final double samplingRateHz;
  final String signalQualitySummary;
  final String fusionAxis;
  final bool invertFusionSign;
  final double holdEntryPaddingDeg;
  final double holdExitPaddingDeg;
  final double holdExitVarianceMultiplier;
  final int holdStableRequiredMs;
  final int holdReentryStableRequiredMs;
  final int preferredHapticAmplitude;
  final double preferredHapticPitchHz;

  const FullCalibrationProfile({
    required this.userId,
    required this.calibrationProfileId,
    required this.createdAt,
    required this.baselineMaxHoldMeanSec,
    required this.targetHoldSec,
    required this.fullCalibrationRestCenter,
    required this.fullCalibrationHoldCenter,
    required this.restToHoldDelta,
    required this.holdBandHalfWidth,
    required this.holdMinRelative,
    required this.holdMaxRelative,
    required this.stabilityRmsThreshold,
    required this.stabilityVarianceThreshold,
    required this.entryVelocityThreshold,
    required this.exitVelocityThreshold,
    required this.dropoutGraceMs,
    required this.samplingRateHz,
    required this.signalQualitySummary,
    required this.fusionAxis,
    required this.invertFusionSign,
    required this.holdEntryPaddingDeg,
    required this.holdExitPaddingDeg,
    required this.holdExitVarianceMultiplier,
    required this.holdStableRequiredMs,
    required this.holdReentryStableRequiredMs,
    required this.preferredHapticAmplitude,
    required this.preferredHapticPitchHz,
  });

  Map<String, Object> toJson() {
    return <String, Object>{
      'userId': userId,
      'calibrationProfileId': calibrationProfileId,
      'createdAt': createdAt.toIso8601String(),
      'baselineMaxHoldMeanSec': baselineMaxHoldMeanSec,
      'targetHoldSec': targetHoldSec,
      'fullCalibrationRestCenter': fullCalibrationRestCenter,
      'fullCalibrationHoldCenter': fullCalibrationHoldCenter,
      'restToHoldDelta': restToHoldDelta,
      'holdBandHalfWidth': holdBandHalfWidth,
      'holdMinRelative': holdMinRelative,
      'holdMaxRelative': holdMaxRelative,
      'stabilityRmsThreshold': stabilityRmsThreshold,
      'stabilityVarianceThreshold': stabilityVarianceThreshold,
      'entryVelocityThreshold': entryVelocityThreshold,
      'exitVelocityThreshold': exitVelocityThreshold,
      'dropoutGraceMs': dropoutGraceMs,
      'samplingRateHz': samplingRateHz,
      'signalQualitySummary': signalQualitySummary,
      'fusionAxis': fusionAxis,
      'invertFusionSign': invertFusionSign,
      'holdEntryPaddingDeg': holdEntryPaddingDeg,
      'holdExitPaddingDeg': holdExitPaddingDeg,
      'holdExitVarianceMultiplier': holdExitVarianceMultiplier,
      'holdStableRequiredMs': holdStableRequiredMs,
      'holdReentryStableRequiredMs': holdReentryStableRequiredMs,
      'preferredHapticAmplitude': preferredHapticAmplitude,
      'preferredHapticPitchHz': preferredHapticPitchHz,
    };
  }

  factory FullCalibrationProfile.fromJson(Map<String, dynamic> json) {
    return FullCalibrationProfile(
      userId: json['userId'] as String,
      calibrationProfileId: json['calibrationProfileId'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      baselineMaxHoldMeanSec: (json['baselineMaxHoldMeanSec'] as num)
          .toDouble(),
      targetHoldSec: (json['targetHoldSec'] as num).toDouble(),
      fullCalibrationRestCenter: (json['fullCalibrationRestCenter'] as num)
          .toDouble(),
      fullCalibrationHoldCenter: (json['fullCalibrationHoldCenter'] as num)
          .toDouble(),
      restToHoldDelta: (json['restToHoldDelta'] as num).toDouble(),
      holdBandHalfWidth: (json['holdBandHalfWidth'] as num).toDouble(),
      holdMinRelative: (json['holdMinRelative'] as num).toDouble(),
      holdMaxRelative: (json['holdMaxRelative'] as num).toDouble(),
      stabilityRmsThreshold: (json['stabilityRmsThreshold'] as num).toDouble(),
      stabilityVarianceThreshold: (json['stabilityVarianceThreshold'] as num)
          .toDouble(),
      entryVelocityThreshold: (json['entryVelocityThreshold'] as num)
          .toDouble(),
      exitVelocityThreshold: (json['exitVelocityThreshold'] as num).toDouble(),
      dropoutGraceMs: json['dropoutGraceMs'] as int,
      samplingRateHz: (json['samplingRateHz'] as num).toDouble(),
      signalQualitySummary: json['signalQualitySummary'] as String,
      fusionAxis: json['fusionAxis'] as String? ?? 'X',
      invertFusionSign: json['invertFusionSign'] as bool? ?? false,
      holdEntryPaddingDeg:
          (json['holdEntryPaddingDeg'] as num?)?.toDouble() ?? 2.0,
      holdExitPaddingDeg:
          (json['holdExitPaddingDeg'] as num?)?.toDouble() ?? 3.0,
      holdExitVarianceMultiplier:
          (json['holdExitVarianceMultiplier'] as num?)?.toDouble() ??
          defaultHoldExitVarianceMultiplier,
      holdStableRequiredMs:
          json['holdStableRequiredMs'] as int? ?? defaultHoldStableRequiredMs,
      holdReentryStableRequiredMs:
          json['holdReentryStableRequiredMs'] as int? ??
          defaultHoldReentryStableRequiredMs,
      preferredHapticAmplitude: json['preferredHapticAmplitude'] as int? ?? 180,
      preferredHapticPitchHz:
          (json['preferredHapticPitchHz'] as num?)?.toDouble() ?? 6.0,
    );
  }
}

class DailyCalibrationProfile extends FullCalibrationProfile {
  final String participantId;
  final String displayName;
  final String calendarDate;
  final int studyDayIndex;
  final int version;

  DailyCalibrationProfile({
    required this.participantId,
    required this.displayName,
    required this.calendarDate,
    required this.studyDayIndex,
    required this.version,
    required super.userId,
    required super.calibrationProfileId,
    required super.createdAt,
    required super.baselineMaxHoldMeanSec,
    required super.targetHoldSec,
    required super.fullCalibrationRestCenter,
    required super.fullCalibrationHoldCenter,
    required super.restToHoldDelta,
    required super.holdBandHalfWidth,
    required super.holdMinRelative,
    required super.holdMaxRelative,
    required super.stabilityRmsThreshold,
    required super.stabilityVarianceThreshold,
    required super.entryVelocityThreshold,
    required super.exitVelocityThreshold,
    required super.dropoutGraceMs,
    required super.samplingRateHz,
    required super.signalQualitySummary,
    required super.fusionAxis,
    required super.invertFusionSign,
    required super.holdEntryPaddingDeg,
    required super.holdExitPaddingDeg,
    required super.holdExitVarianceMultiplier,
    required super.holdStableRequiredMs,
    required super.holdReentryStableRequiredMs,
    required super.preferredHapticAmplitude,
    required super.preferredHapticPitchHz,
  }) : super();

  factory DailyCalibrationProfile.fromBase({
    required FullCalibrationProfile base,
    required String participantId,
    required String displayName,
    required String calendarDate,
    required int studyDayIndex,
    required int version,
  }) {
    return DailyCalibrationProfile(
      participantId: participantId,
      displayName: displayName,
      calendarDate: calendarDate,
      studyDayIndex: studyDayIndex,
      version: version,
      userId: base.userId,
      calibrationProfileId: base.calibrationProfileId,
      createdAt: base.createdAt,
      baselineMaxHoldMeanSec: base.baselineMaxHoldMeanSec,
      targetHoldSec: base.targetHoldSec,
      fullCalibrationRestCenter: base.fullCalibrationRestCenter,
      fullCalibrationHoldCenter: base.fullCalibrationHoldCenter,
      restToHoldDelta: base.restToHoldDelta,
      holdBandHalfWidth: base.holdBandHalfWidth,
      holdMinRelative: base.holdMinRelative,
      holdMaxRelative: base.holdMaxRelative,
      stabilityRmsThreshold: base.stabilityRmsThreshold,
      stabilityVarianceThreshold: base.stabilityVarianceThreshold,
      entryVelocityThreshold: base.entryVelocityThreshold,
      exitVelocityThreshold: base.exitVelocityThreshold,
      dropoutGraceMs: base.dropoutGraceMs,
      samplingRateHz: base.samplingRateHz,
      signalQualitySummary: base.signalQualitySummary,
      fusionAxis: base.fusionAxis,
      invertFusionSign: base.invertFusionSign,
      holdEntryPaddingDeg: base.holdEntryPaddingDeg,
      holdExitPaddingDeg: base.holdExitPaddingDeg,
      holdExitVarianceMultiplier: base.holdExitVarianceMultiplier,
      holdStableRequiredMs: base.holdStableRequiredMs,
      holdReentryStableRequiredMs: base.holdReentryStableRequiredMs,
      preferredHapticAmplitude: base.preferredHapticAmplitude,
      preferredHapticPitchHz: base.preferredHapticPitchHz,
    );
  }

  @override
  Map<String, Object> toJson() {
    return <String, Object>{
      ...super.toJson(),
      'participantId': participantId,
      'displayName': displayName,
      'calendarDate': calendarDate,
      'studyDayIndex': studyDayIndex,
      'version': version,
    };
  }

  factory DailyCalibrationProfile.fromJson(Map<String, dynamic> json) {
    final FullCalibrationProfile base = FullCalibrationProfile.fromJson(json);
    return DailyCalibrationProfile.fromBase(
      base: base,
      participantId:
          json['participantId'] as String? ?? json['userId'] as String,
      displayName:
          json['displayName'] as String? ??
          json['participantName'] as String? ??
          json['userId'] as String,
      calendarDate:
          json['calendarDate'] as String? ??
          dayStamp(DateTime.parse(json['createdAt'] as String)),
      studyDayIndex: json['studyDayIndex'] as int? ?? 1,
      version: json['version'] as int? ?? 1,
    );
  }
}

class SessionAlignmentProfile {
  final String userId;
  final String sessionId;
  final String day;
  final int studyDayIndex;
  final int trainingIndex;
  final DateTime alignmentTimestamp;
  final double currentRestCenter;
  final double? currentAnchorHoldCenter;
  final double? currentRestToHoldDelta;
  final double? deltaErrorAbs;
  final double? deltaErrorRatio;
  final bool alignmentPassed;
  final String alignmentFailureReason;
  final double? sessionTargetHoldCenter;
  final double? sessionHoldMin;
  final double? sessionHoldMax;
  final String calibrationProfileIdUsed;
  final bool fullRecalibrationTriggered;
  final String thresholdSource;

  const SessionAlignmentProfile({
    required this.userId,
    required this.sessionId,
    required this.day,
    required this.studyDayIndex,
    required this.trainingIndex,
    required this.alignmentTimestamp,
    required this.currentRestCenter,
    required this.currentAnchorHoldCenter,
    required this.currentRestToHoldDelta,
    required this.deltaErrorAbs,
    required this.deltaErrorRatio,
    required this.alignmentPassed,
    required this.alignmentFailureReason,
    required this.sessionTargetHoldCenter,
    required this.sessionHoldMin,
    required this.sessionHoldMax,
    required this.calibrationProfileIdUsed,
    required this.fullRecalibrationTriggered,
    required this.thresholdSource,
  });

  SessionAlignmentProfile copyWith({
    int? studyDayIndex,
    double? currentRestCenter,
    double? currentAnchorHoldCenter,
    double? currentRestToHoldDelta,
    double? deltaErrorAbs,
    double? deltaErrorRatio,
    bool? alignmentPassed,
    String? alignmentFailureReason,
    double? sessionTargetHoldCenter,
    double? sessionHoldMin,
    double? sessionHoldMax,
    bool? fullRecalibrationTriggered,
    String? thresholdSource,
  }) {
    return SessionAlignmentProfile(
      userId: userId,
      sessionId: sessionId,
      day: day,
      studyDayIndex: studyDayIndex ?? this.studyDayIndex,
      trainingIndex: trainingIndex,
      alignmentTimestamp: alignmentTimestamp,
      currentRestCenter: currentRestCenter ?? this.currentRestCenter,
      currentAnchorHoldCenter:
          currentAnchorHoldCenter ?? this.currentAnchorHoldCenter,
      currentRestToHoldDelta:
          currentRestToHoldDelta ?? this.currentRestToHoldDelta,
      deltaErrorAbs: deltaErrorAbs ?? this.deltaErrorAbs,
      deltaErrorRatio: deltaErrorRatio ?? this.deltaErrorRatio,
      alignmentPassed: alignmentPassed ?? this.alignmentPassed,
      alignmentFailureReason:
          alignmentFailureReason ?? this.alignmentFailureReason,
      sessionTargetHoldCenter:
          sessionTargetHoldCenter ?? this.sessionTargetHoldCenter,
      sessionHoldMin: sessionHoldMin ?? this.sessionHoldMin,
      sessionHoldMax: sessionHoldMax ?? this.sessionHoldMax,
      calibrationProfileIdUsed: calibrationProfileIdUsed,
      fullRecalibrationTriggered:
          fullRecalibrationTriggered ?? this.fullRecalibrationTriggered,
      thresholdSource: thresholdSource ?? this.thresholdSource,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'userId': userId,
      'sessionId': sessionId,
      'day': day,
      'studyDayIndex': studyDayIndex,
      'trainingIndex': trainingIndex,
      'alignmentTimestamp': alignmentTimestamp.toIso8601String(),
      'currentRestCenter': currentRestCenter,
      'currentAnchorHoldCenter': currentAnchorHoldCenter,
      'currentRestToHoldDelta': currentRestToHoldDelta,
      'deltaErrorAbs': deltaErrorAbs,
      'deltaErrorRatio': deltaErrorRatio,
      'alignmentPassed': alignmentPassed,
      'alignmentFailureReason': alignmentFailureReason,
      'sessionTargetHoldCenter': sessionTargetHoldCenter,
      'sessionHoldMin': sessionHoldMin,
      'sessionHoldMax': sessionHoldMax,
      'calibrationProfileIdUsed': calibrationProfileIdUsed,
      'fullRecalibrationTriggered': fullRecalibrationTriggered,
      'thresholdSource': thresholdSource,
    };
  }

  factory SessionAlignmentProfile.fromJson(Map<String, dynamic> json) {
    return SessionAlignmentProfile(
      userId: json['userId'] as String,
      sessionId: json['sessionId'] as String,
      day: json['day'] as String,
      studyDayIndex: json['studyDayIndex'] as int? ?? 1,
      trainingIndex: json['trainingIndex'] as int,
      alignmentTimestamp: DateTime.parse(json['alignmentTimestamp'] as String),
      currentRestCenter: (json['currentRestCenter'] as num).toDouble(),
      currentAnchorHoldCenter: (json['currentAnchorHoldCenter'] as num?)
          ?.toDouble(),
      currentRestToHoldDelta: (json['currentRestToHoldDelta'] as num?)
          ?.toDouble(),
      deltaErrorAbs: (json['deltaErrorAbs'] as num?)?.toDouble(),
      deltaErrorRatio: (json['deltaErrorRatio'] as num?)?.toDouble(),
      alignmentPassed: json['alignmentPassed'] as bool,
      alignmentFailureReason: json['alignmentFailureReason'] as String,
      sessionTargetHoldCenter: (json['sessionTargetHoldCenter'] as num?)
          ?.toDouble(),
      sessionHoldMin: (json['sessionHoldMin'] as num?)?.toDouble(),
      sessionHoldMax: (json['sessionHoldMax'] as num?)?.toDouble(),
      calibrationProfileIdUsed: json['calibrationProfileIdUsed'] as String,
      fullRecalibrationTriggered:
          json['fullRecalibrationTriggered'] as bool? ?? false,
      thresholdSource:
          json['thresholdSource'] as String? ?? 'reused_shifted_profile',
    );
  }
}

class AlignmentValidationSettings {
  final double restStabilityRmsMax;
  final double deltaAbsTolerance;
  final double deltaRatioMin;
  final double deltaRatioMax;
  final double anchorRmsMax;
  final double anchorVarianceMax;

  const AlignmentValidationSettings({
    required this.restStabilityRmsMax,
    required this.deltaAbsTolerance,
    required this.deltaRatioMin,
    required this.deltaRatioMax,
    required this.anchorRmsMax,
    required this.anchorVarianceMax,
  });

  factory AlignmentValidationSettings.defaultsFor(
    FullCalibrationProfile profile,
  ) {
    return AlignmentValidationSettings(
      restStabilityRmsMax: max(1.4, profile.stabilityRmsThreshold * 1.8),
      deltaAbsTolerance: max(4.0, profile.holdBandHalfWidth * 1.5),
      deltaRatioMin: 0.5,
      deltaRatioMax: 1.5,
      anchorRmsMax: profile.stabilityRmsThreshold * 1.5,
      anchorVarianceMax: profile.stabilityVarianceThreshold * 1.5,
    );
  }
}

class SignalWindowStats {
  final double center;
  final double rms;
  final double variance;
  final double min;
  final double max;

  const SignalWindowStats({
    required this.center,
    required this.rms,
    required this.variance,
    required this.min,
    required this.max,
  });

  factory SignalWindowStats.fromSamples(List<double> samples) {
    if (samples.isEmpty) {
      return const SignalWindowStats(
        center: double.nan,
        rms: double.nan,
        variance: double.nan,
        min: double.nan,
        max: double.nan,
      );
    }

    return SignalWindowStats(
      center: meanOf(samples),
      rms: stdDevOf(samples),
      variance: varianceOf(samples),
      min: samples.reduce((double a, double b) => a < b ? a : b),
      max: samples.reduce((double a, double b) => a > b ? a : b),
    );
  }

  bool get isFinite =>
      center.isFinite &&
      rms.isFinite &&
      variance.isFinite &&
      min.isFinite &&
      max.isFinite;
}

class SessionAlignmentOutcome {
  final SessionAlignmentProfile profile;
  final bool requiresFullRecalibration;

  const SessionAlignmentOutcome({
    required this.profile,
    required this.requiresFullRecalibration,
  });
}

class SessionAlignmentEngine {
  const SessionAlignmentEngine._();

  static SessionAlignmentOutcome evaluate({
    required FullCalibrationProfile calibrationProfile,
    required String userId,
    required String sessionId,
    required String day,
    required int studyDayIndex,
    required int trainingIndex,
    required DateTime alignmentTimestamp,
    required List<double> restSamplesDeg,
    required List<double> anchorSamplesDeg,
    required bool collectAnchorHold,
    required AlignmentValidationSettings validationSettings,
    required int repeatedFailureCount,
  }) {
    final SignalWindowStats restStats = SignalWindowStats.fromSamples(
      restSamplesDeg,
    );
    if (!restStats.isFinite) {
      return _failure(
        calibrationProfile: calibrationProfile,
        userId: userId,
        sessionId: sessionId,
        day: day,
        studyDayIndex: studyDayIndex,
        trainingIndex: trainingIndex,
        alignmentTimestamp: alignmentTimestamp,
        reason: repeatedFailureCount >= 2
            ? 'requires_full_recalibration'
            : 'missing_signal',
        currentRestCenter: double.nan,
        repeatedFailureCount: repeatedFailureCount,
      );
    }
    if (restStats.rms > validationSettings.restStabilityRmsMax) {
      return _failure(
        calibrationProfile: calibrationProfile,
        userId: userId,
        sessionId: sessionId,
        day: day,
        studyDayIndex: studyDayIndex,
        trainingIndex: trainingIndex,
        alignmentTimestamp: alignmentTimestamp,
        reason: repeatedFailureCount >= 2
            ? 'requires_full_recalibration'
            : 'rest_signal_unstable',
        currentRestCenter: restStats.center,
        repeatedFailureCount: repeatedFailureCount,
      );
    }

    final double sessionTargetFromRest =
        restStats.center + calibrationProfile.restToHoldDelta;
    double? anchorCenter;
    double? delta;
    double? deltaErrorAbs;
    double? deltaErrorRatio;
    double sessionTargetHoldCenter = sessionTargetFromRest;

    if (collectAnchorHold) {
      final SignalWindowStats anchorStats = SignalWindowStats.fromSamples(
        anchorSamplesDeg,
      );
      if (!anchorStats.isFinite) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'missing_signal',
          currentRestCenter: restStats.center,
          repeatedFailureCount: repeatedFailureCount,
        );
      }
      if (anchorStats.rms > validationSettings.anchorRmsMax ||
          anchorStats.variance > validationSettings.anchorVarianceMax) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'anchor_hold_unstable',
          currentRestCenter: restStats.center,
          repeatedFailureCount: repeatedFailureCount,
        );
      }

      anchorCenter = anchorStats.center;
      delta = anchorCenter - restStats.center;
      if (!delta.isFinite) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'missing_signal',
          currentRestCenter: restStats.center,
          repeatedFailureCount: repeatedFailureCount,
        );
      }
      if (delta.abs() < 1e-6) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'rest_to_hold_delta_too_small',
          currentRestCenter: restStats.center,
          currentAnchorHoldCenter: anchorCenter,
          currentRestToHoldDelta: delta,
          repeatedFailureCount: repeatedFailureCount,
        );
      }

      deltaErrorAbs = (delta - calibrationProfile.restToHoldDelta).abs();
      deltaErrorRatio = delta / calibrationProfile.restToHoldDelta;

      if (deltaErrorRatio < validationSettings.deltaRatioMin) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'rest_to_hold_delta_too_small',
          currentRestCenter: restStats.center,
          currentAnchorHoldCenter: anchorCenter,
          currentRestToHoldDelta: delta,
          deltaErrorAbs: deltaErrorAbs,
          deltaErrorRatio: deltaErrorRatio,
          repeatedFailureCount: repeatedFailureCount,
        );
      }
      if (deltaErrorRatio > validationSettings.deltaRatioMax) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'rest_to_hold_delta_too_large',
          currentRestCenter: restStats.center,
          currentAnchorHoldCenter: anchorCenter,
          currentRestToHoldDelta: delta,
          deltaErrorAbs: deltaErrorAbs,
          deltaErrorRatio: deltaErrorRatio,
          repeatedFailureCount: repeatedFailureCount,
        );
      }
      if (deltaErrorAbs > validationSettings.deltaAbsTolerance) {
        return _failure(
          calibrationProfile: calibrationProfile,
          userId: userId,
          sessionId: sessionId,
          day: day,
          studyDayIndex: studyDayIndex,
          trainingIndex: trainingIndex,
          alignmentTimestamp: alignmentTimestamp,
          reason: repeatedFailureCount >= 2
              ? 'requires_full_recalibration'
              : 'phone_position_mismatch',
          currentRestCenter: restStats.center,
          currentAnchorHoldCenter: anchorCenter,
          currentRestToHoldDelta: delta,
          deltaErrorAbs: deltaErrorAbs,
          deltaErrorRatio: deltaErrorRatio,
          repeatedFailureCount: repeatedFailureCount,
        );
      }

      sessionTargetHoldCenter =
          0.7 * sessionTargetFromRest + 0.3 * anchorCenter;
    }

    final double sessionHoldMin =
        sessionTargetHoldCenter - calibrationProfile.holdBandHalfWidth;
    final double sessionHoldMax =
        sessionTargetHoldCenter + calibrationProfile.holdBandHalfWidth;

    return SessionAlignmentOutcome(
      profile: SessionAlignmentProfile(
        userId: userId,
        sessionId: sessionId,
        day: day,
        studyDayIndex: studyDayIndex,
        trainingIndex: trainingIndex,
        alignmentTimestamp: alignmentTimestamp,
        currentRestCenter: restStats.center,
        currentAnchorHoldCenter: anchorCenter,
        currentRestToHoldDelta: delta,
        deltaErrorAbs: deltaErrorAbs,
        deltaErrorRatio: deltaErrorRatio,
        alignmentPassed: true,
        alignmentFailureReason: '',
        sessionTargetHoldCenter: sessionTargetHoldCenter,
        sessionHoldMin: sessionHoldMin,
        sessionHoldMax: sessionHoldMax,
        calibrationProfileIdUsed: calibrationProfile.calibrationProfileId,
        fullRecalibrationTriggered: false,
        thresholdSource: 'reused_shifted_profile',
      ),
      requiresFullRecalibration: false,
    );
  }

  static SessionAlignmentOutcome _failure({
    required FullCalibrationProfile calibrationProfile,
    required String userId,
    required String sessionId,
    required String day,
    required int studyDayIndex,
    required int trainingIndex,
    required DateTime alignmentTimestamp,
    required String reason,
    required double currentRestCenter,
    required int repeatedFailureCount,
    double? currentAnchorHoldCenter,
    double? currentRestToHoldDelta,
    double? deltaErrorAbs,
    double? deltaErrorRatio,
  }) {
    final bool requiresFullRecalibration =
        reason == 'requires_full_recalibration' || repeatedFailureCount >= 2;
    return SessionAlignmentOutcome(
      profile: SessionAlignmentProfile(
        userId: userId,
        sessionId: sessionId,
        day: day,
        studyDayIndex: studyDayIndex,
        trainingIndex: trainingIndex,
        alignmentTimestamp: alignmentTimestamp,
        currentRestCenter: currentRestCenter,
        currentAnchorHoldCenter: currentAnchorHoldCenter,
        currentRestToHoldDelta: currentRestToHoldDelta,
        deltaErrorAbs: deltaErrorAbs,
        deltaErrorRatio: deltaErrorRatio,
        alignmentPassed: false,
        alignmentFailureReason: requiresFullRecalibration
            ? 'requires_full_recalibration'
            : reason,
        sessionTargetHoldCenter: null,
        sessionHoldMin: null,
        sessionHoldMax: null,
        calibrationProfileIdUsed: calibrationProfile.calibrationProfileId,
        fullRecalibrationTriggered: requiresFullRecalibration,
        thresholdSource: requiresFullRecalibration
            ? 'full_recalibration'
            : 'reused_shifted_profile',
      ),
      requiresFullRecalibration: requiresFullRecalibration,
    );
  }
}

class DibhDataPaths {
  const DibhDataPaths._();

  static Future<Directory> _ensureDirectory(Directory directory) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static Future<Directory> appDirectory() async {
    final Directory documents = await getApplicationDocumentsDirectory();
    return _ensureDirectory(Directory('${documents.path}/DIBH_Data'));
  }

  static Future<Directory> participantsDirectory() async {
    final Directory root = await appDirectory();
    return _ensureDirectory(Directory('${root.path}/participants'));
  }

  static Future<List<Directory>> listParticipantDirectories() async {
    final Directory directory = await participantsDirectory();
    return directory.listSync().whereType<Directory>().toList()
      ..sort((Directory a, Directory b) => a.path.compareTo(b.path));
  }

  static Future<Directory> participantDirectory(String participantId) async {
    final Directory root = await participantsDirectory();
    return _ensureDirectory(
      Directory('${root.path}/${safeFileToken(participantId)}'),
    );
  }

  static Future<File> participantProfileFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/profile.json');
  }

  static Future<File> currentUserFile() async {
    final Directory root = await appDirectory();
    return File('${root.path}/current_user_session.json');
  }

  static Future<File> dayRecordsFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/day_records.json');
  }

  static Future<Directory> calibrationsDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/calibrations'));
  }

  static Future<File> calibrationFile({
    required String participantId,
    required int studyDayIndex,
    required int version,
  }) async {
    final Directory directory = await calibrationsDirectory(participantId);
    return File(
      '${directory.path}/day_${studyDayIndex}_calibration_v$version.json',
    );
  }

  static Future<File> alignmentHistoryFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/alignment_history.json');
  }

  static Future<Directory> baselineDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/baseline'));
  }

  static Future<File> baselineThresholdSettingsFile(
    String participantId,
  ) async {
    final Directory directory = await baselineDirectory(participantId);
    return File('${directory.path}/threshold_settings.json');
  }

  static Future<File> baselineAttemptFile({
    required String participantId,
    required int attemptIndex,
  }) async {
    final Directory directory = await baselineDirectory(participantId);
    return File('${directory.path}/attempt_$attemptIndex.json');
  }

  static Future<List<File>> listBaselineAttemptFiles(
    String participantId,
  ) async {
    final Directory directory = await baselineDirectory(participantId);
    return directory
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.contains('attempt_'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
  }

  static Future<Directory> sessionsDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/sessions'));
  }

  static Future<Directory> sessionDayDirectory(
    String participantId,
    int studyDayIndex,
  ) async {
    final Directory sessions = await sessionsDirectory(participantId);
    return _ensureDirectory(Directory('${sessions.path}/day_$studyDayIndex'));
  }

  static Future<File> sessionSummaryFile({
    required String participantId,
    required int studyDayIndex,
    required int trainingIndex,
  }) async {
    final Directory directory = await sessionDayDirectory(
      participantId,
      studyDayIndex,
    );
    return File('${directory.path}/train_${trainingIndex}_summary.json');
  }
}

class ParticipantService {
  const ParticipantService._();

  static ParticipantProfile? _currentParticipantCache;

  static Future<ParticipantProfile?> getCurrentParticipant() async {
    if (_currentParticipantCache != null) {
      return _currentParticipantCache;
    }
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser == null) return null;
    final ParticipantProfile? profile = await loadParticipantProfile(
      currentUser.userInfo.participantId,
    );
    _currentParticipantCache = profile;
    return profile;
  }

  static Future<void> setCurrentParticipant(String participantId) async {
    final ParticipantProfile? profile = await loadParticipantProfile(
      participantId,
    );
    if (profile == null) return;
    _currentParticipantCache = profile;
    CalibrationService.clearCache();
    await CurrentUserStore.saveCurrentUser(
      PersistedUserSession(
        userInfo: UserRegistration(
          name: profile.displayName,
          participantId: profile.participantId,
        ),
        registeredAt: profile.studyStartDate,
      ),
    );
  }

  static Future<ParticipantProfile?> loadParticipantProfile(
    String participantId,
  ) async {
    if (_currentParticipantCache?.participantId == participantId) {
      return _currentParticipantCache;
    }
    final File file = await DibhDataPaths.participantProfileFile(participantId);
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    final ParticipantProfile profile = ParticipantProfile.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
    _currentParticipantCache = profile;
    return profile;
  }

  static Future<ParticipantProfile> createParticipantProfile(
    String participantId,
    String displayName,
  ) async {
    final ParticipantProfile? existing = await loadParticipantProfile(
      participantId,
    );
    final ParticipantProfile profile =
        existing?.copyWith(displayName: displayName) ??
        ParticipantProfile(
          participantId: participantId,
          displayName: displayName,
          createdAt: DateTime.now(),
          studyStartDate: DateTime.now(),
          baselineStatus: 'not_started',
          maxHoldAttemptsSec: const <double>[],
          maxHoldAttemptsCompleted: 0,
          baselineMaxHoldMeanSec: 0.0,
          targetHoldSec: 0.0,
          baselineCompletedAt: null,
          preferredHapticAmplitude: 180,
          preferredHapticPitchHz: 6.0,
          preferredFusionAxis: 'X',
          preferredInvertFusionSign: false,
        );
    await saveParticipantProfile(profile);
    return profile;
  }

  static Future<void> saveParticipantProfile(ParticipantProfile profile) async {
    final File file = await DibhDataPaths.participantProfileFile(
      profile.participantId,
    );
    await file.writeAsString(jsonEncode(profile.toJson()));
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser != null &&
        currentUser.userInfo.participantId == profile.participantId) {
      _currentParticipantCache = profile;
      await CurrentUserStore.saveCurrentUser(
        PersistedUserSession(
          userInfo: UserRegistration(
            name: profile.displayName,
            participantId: profile.participantId,
          ),
          registeredAt: profile.studyStartDate,
        ),
      );
    }
  }

  static void clearCache() {
    _currentParticipantCache = null;
  }
}

class DayTrainingService {
  const DayTrainingService._();

  static Future<List<DayTrainingRecord>> loadRecordsForParticipant(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.dayRecordsFile(participantId);
    if (!await file.exists()) return <DayTrainingRecord>[];
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return <DayTrainingRecord>[];
    final List<dynamic> decoded = jsonDecode(content) as List<dynamic>;
    final List<DayTrainingRecord> records = decoded
        .cast<Map<String, dynamic>>()
        .map(DayTrainingRecord.fromJson)
        .toList();
    records.sort((DayTrainingRecord a, DayTrainingRecord b) {
      final int dayCompare = a.studyDayIndex.compareTo(b.studyDayIndex);
      if (dayCompare != 0) return dayCompare;
      return a.calendarDate.compareTo(b.calendarDate);
    });
    return records;
  }

  static Future<void> _saveRecords(
    String participantId,
    List<DayTrainingRecord> records,
  ) async {
    final File file = await DibhDataPaths.dayRecordsFile(participantId);
    await file.writeAsString(
      jsonEncode(
        records.map((DayTrainingRecord item) => item.toJson()).toList(),
      ),
    );
  }

  static Future<DayTrainingRecord?> getTodayRecord(String participantId) async {
    final String today = dayStamp(DateTime.now());
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    return records.cast<DayTrainingRecord?>().firstWhere(
      (DayTrainingRecord? record) => record?.calendarDate == today,
      orElse: () => null,
    );
  }

  static Future<DayTrainingRecord?> getRecordForStudyDay(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    return records.cast<DayTrainingRecord?>().firstWhere(
      (DayTrainingRecord? record) => record?.studyDayIndex == studyDayIndex,
      orElse: () => null,
    );
  }

  static Future<DayTrainingRecord> getOrCreateTodayRecord(
    String participantId,
  ) async {
    final String today = dayStamp(DateTime.now());
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    final DayTrainingRecord? existing = records
        .cast<DayTrainingRecord?>()
        .firstWhere(
          (DayTrainingRecord? record) => record?.calendarDate == today,
          orElse: () => null,
        );
    if (existing != null) return existing;

    final ParticipantProfile? profile =
        await ParticipantService.loadParticipantProfile(participantId);
    final int nextStudyDayIndex = records.isEmpty
        ? 1
        : records
                  .map((DayTrainingRecord item) => item.studyDayIndex)
                  .reduce(max) +
              1;
    final DayTrainingRecord record = DayTrainingRecord(
      participantId: participantId,
      displayName: profile?.displayName ?? participantId,
      calendarDate: today,
      studyDayIndex: nextStudyDayIndex,
      activeDailyCalibrationProfileId: null,
      trainCount: 0,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    records.add(record);
    await _saveRecords(participantId, records);
    return record;
  }

  static Future<int> getStudyDayIndex(
    String participantId,
    String calendarDate,
  ) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    final DayTrainingRecord? existing = records
        .cast<DayTrainingRecord?>()
        .firstWhere(
          (DayTrainingRecord? record) => record?.calendarDate == calendarDate,
          orElse: () => null,
        );
    if (existing != null) return existing.studyDayIndex;
    if (records.isEmpty) return 1;
    return records
            .map((DayTrainingRecord item) => item.studyDayIndex)
            .reduce(max) +
        1;
  }

  static Future<int> getNextTrainingIndex(
    String participantId,
    int studyDayIndex,
  ) async {
    final DayTrainingRecord? record = await getRecordForStudyDay(
      participantId,
      studyDayIndex,
    );
    return (record?.trainCount ?? 0) + 1;
  }

  static Future<void> saveDayRecord(DayTrainingRecord record) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      record.participantId,
    );
    final int index = records.indexWhere(
      (DayTrainingRecord item) =>
          item.studyDayIndex == record.studyDayIndex &&
          item.calendarDate == record.calendarDate,
    );
    if (index >= 0) {
      records[index] = record;
    } else {
      records.add(record);
    }
    await _saveRecords(record.participantId, records);
  }

  static Future<void> setActiveCalibrationProfileId({
    required String participantId,
    required int studyDayIndex,
    required String calibrationProfileId,
  }) async {
    final DayTrainingRecord record = await getOrCreateTodayRecord(
      participantId,
    );
    final DayTrainingRecord updated = record.copyWith(
      activeDailyCalibrationProfileId: calibrationProfileId,
      updatedAt: DateTime.now(),
    );
    await saveDayRecord(
      updated.studyDayIndex == studyDayIndex
          ? updated
          : updated.copyWith(studyDayIndex: studyDayIndex),
    );
  }

  static Future<void> registerCompletedTraining({
    required String participantId,
    required int studyDayIndex,
    required int trainingIndex,
  }) async {
    final DayTrainingRecord? existing = await getRecordForStudyDay(
      participantId,
      studyDayIndex,
    );
    if (existing == null) return;
    await saveDayRecord(
      existing.copyWith(
        trainCount: max(existing.trainCount, trainingIndex),
        updatedAt: DateTime.now(),
      ),
    );
  }
}

class CalibrationService {
  const CalibrationService._();

  static DailyCalibrationProfile? _cachedCalibration;
  static String? _currentCalibrationKey;

  static void clearCache() {
    _cachedCalibration = null;
    _currentCalibrationKey = null;
  }

  static Future<List<DailyCalibrationProfile>> listCalibrationsForParticipant(
    String participantId,
  ) async {
    final Directory directory = await DibhDataPaths.calibrationsDirectory(
      participantId,
    );
    final List<File> files =
        directory
            .listSync()
            .whereType<File>()
            .where((File file) => file.path.endsWith('.json'))
            .toList()
          ..sort((File a, File b) => a.path.compareTo(b.path));
    final List<DailyCalibrationProfile> profiles = <DailyCalibrationProfile>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      profiles.add(
        DailyCalibrationProfile.fromJson(
          jsonDecode(content) as Map<String, dynamic>,
        ),
      );
    }
    profiles.sort((DailyCalibrationProfile a, DailyCalibrationProfile b) {
      final int dayCompare = a.studyDayIndex.compareTo(b.studyDayIndex);
      if (dayCompare != 0) return dayCompare;
      final int versionCompare = a.version.compareTo(b.version);
      if (versionCompare != 0) return versionCompare;
      return a.createdAt.compareTo(b.createdAt);
    });
    return profiles;
  }

  static Future<int> nextCalibrationVersion(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<DailyCalibrationProfile> profiles =
        await listCalibrationsForParticipant(participantId);
    final List<DailyCalibrationProfile> matching = profiles
        .where(
          (DailyCalibrationProfile profile) =>
              profile.studyDayIndex == studyDayIndex,
        )
        .toList();
    if (matching.isEmpty) return 1;
    return matching
            .map((DailyCalibrationProfile item) => item.version)
            .reduce(max) +
        1;
  }

  static Future<DailyCalibrationProfile?> getDailyCalibration(
    String participantId,
    int studyDayIndex,
  ) async {
    final String cachePrefix = '$participantId:$studyDayIndex:';
    if (_cachedCalibration != null &&
        _currentCalibrationKey != null &&
        _currentCalibrationKey!.startsWith(cachePrefix)) {
      return _cachedCalibration;
    }
    final DayTrainingRecord? dayRecord =
        await DayTrainingService.getRecordForStudyDay(
          participantId,
          studyDayIndex,
        );
    final List<DailyCalibrationProfile> profiles =
        await listCalibrationsForParticipant(participantId);
    final List<DailyCalibrationProfile> matching = profiles
        .where(
          (DailyCalibrationProfile profile) =>
              profile.studyDayIndex == studyDayIndex,
        )
        .toList();
    if (matching.isEmpty) return null;

    DailyCalibrationProfile? selected;
    final String? activeId = dayRecord?.activeDailyCalibrationProfileId;
    if (activeId != null) {
      selected = matching.cast<DailyCalibrationProfile?>().firstWhere(
        (DailyCalibrationProfile? profile) =>
            profile?.calibrationProfileId == activeId,
        orElse: () => null,
      );
    }
    selected ??= matching.last;
    final String cacheKey =
        '$participantId:$studyDayIndex:${selected.calibrationProfileId}';
    _cachedCalibration = selected;
    _currentCalibrationKey = cacheKey;
    return selected;
  }

  static Future<DailyCalibrationProfile?> getActiveDailyCalibration(
    String participantId,
    int studyDayIndex,
  ) async {
    return getDailyCalibration(participantId, studyDayIndex);
  }

  static Future<DailyCalibrationProfile> saveDailyCalibration(
    DailyCalibrationProfile profile,
  ) async {
    final int version = profile.version > 0
        ? profile.version
        : await nextCalibrationVersion(
            profile.participantId,
            profile.studyDayIndex,
          );
    final DailyCalibrationProfile stored = profile.version == version
        ? profile
        : DailyCalibrationProfile.fromBase(
            base: profile,
            participantId: profile.participantId,
            displayName: profile.displayName,
            calendarDate: profile.calendarDate,
            studyDayIndex: profile.studyDayIndex,
            version: version,
          );
    final File file = await DibhDataPaths.calibrationFile(
      participantId: stored.participantId,
      studyDayIndex: stored.studyDayIndex,
      version: stored.version,
    );
    await file.writeAsString(jsonEncode(stored.toJson()));
    await DayTrainingService.setActiveCalibrationProfileId(
      participantId: stored.participantId,
      studyDayIndex: stored.studyDayIndex,
      calibrationProfileId: stored.calibrationProfileId,
    );
    _cachedCalibration = stored;
    _currentCalibrationKey =
        '${stored.participantId}:${stored.studyDayIndex}:${stored.calibrationProfileId}';
    return stored;
  }

  static Future<List<SessionAlignmentProfile>> loadAlignmentHistory(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.alignmentHistoryFile(participantId);
    if (!await file.exists()) return <SessionAlignmentProfile>[];
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return <SessionAlignmentProfile>[];
    final List<dynamic> decoded = jsonDecode(content) as List<dynamic>;
    return decoded
        .cast<Map<String, dynamic>>()
        .map(SessionAlignmentProfile.fromJson)
        .toList()
      ..sort((a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp));
  }

  static Future<void> appendAlignmentProfile(
    SessionAlignmentProfile profile,
  ) async {
    final File file = await DibhDataPaths.alignmentHistoryFile(profile.userId);
    final List<SessionAlignmentProfile> history = await loadAlignmentHistory(
      profile.userId,
    );
    history.add(profile);
    await file.writeAsString(
      jsonEncode(
        history.map((SessionAlignmentProfile item) => item.toJson()).toList(),
      ),
    );
  }
}

class CalibrationProfileStore {
  const CalibrationProfileStore._();

  static Future<FullCalibrationProfile?> loadProfile(String userId) async {
    final DayTrainingRecord? todayRecord =
        await DayTrainingService.getTodayRecord(userId);
    if (todayRecord == null) return null;
    return CalibrationService.getActiveDailyCalibration(
      userId,
      todayRecord.studyDayIndex,
    );
  }

  static Future<void> saveProfile(FullCalibrationProfile profile) async {
    if (profile is DailyCalibrationProfile) {
      await CalibrationService.saveDailyCalibration(profile);
      return;
    }

    final ParticipantProfile? participant =
        await ParticipantService.loadParticipantProfile(profile.userId);
    final DayTrainingRecord dayRecord =
        await DayTrainingService.getOrCreateTodayRecord(profile.userId);
    final DailyCalibrationProfile wrapped = DailyCalibrationProfile.fromBase(
      base: profile,
      participantId: profile.userId,
      displayName: participant?.displayName ?? profile.userId,
      calendarDate: dayRecord.calendarDate,
      studyDayIndex: dayRecord.studyDayIndex,
      version: await CalibrationService.nextCalibrationVersion(
        profile.userId,
        dayRecord.studyDayIndex,
      ),
    );
    await CalibrationService.saveDailyCalibration(wrapped);
  }

  static Future<List<SessionAlignmentProfile>> loadAlignmentHistory() async {
    final List<Directory> participants =
        await DibhDataPaths.listParticipantDirectories();
    final List<SessionAlignmentProfile> history = <SessionAlignmentProfile>[];
    for (final Directory directory in participants) {
      final String participantId = directory.path
          .split(Platform.pathSeparator)
          .last;
      history.addAll(
        await CalibrationService.loadAlignmentHistory(participantId),
      );
    }
    history.sort(
      (a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp),
    );
    return history;
  }

  static Future<void> appendAlignmentProfile(
    SessionAlignmentProfile profile,
  ) async {
    await CalibrationService.appendAlignmentProfile(profile);
  }

  static Future<int> nextTrainingIndex({
    required String userId,
    required String day,
  }) async {
    final int studyDayIndex = await DayTrainingService.getStudyDayIndex(
      userId,
      day,
    );
    return DayTrainingService.getNextTrainingIndex(userId, studyDayIndex);
  }
}

class BaselineDataService {
  const BaselineDataService._();

  static Future<BaselineThresholdSelection?> loadThresholdSelection(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.baselineThresholdSettingsFile(
      participantId,
    );
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    return BaselineThresholdSelection.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
  }

  static Future<void> saveThresholdSelection(
    BaselineThresholdSelection selection,
  ) async {
    final File file = await DibhDataPaths.baselineThresholdSettingsFile(
      selection.participantId,
    );
    await file.writeAsString(jsonEncode(selection.toJson()));
  }

  static Future<List<BaselineAttemptRecord>> loadAttemptRecords(
    String participantId,
  ) async {
    final List<File> files = await DibhDataPaths.listBaselineAttemptFiles(
      participantId,
    );
    final List<BaselineAttemptRecord> records = <BaselineAttemptRecord>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      records.add(
        BaselineAttemptRecord.fromJson(
          jsonDecode(content) as Map<String, dynamic>,
        ),
      );
    }
    records.sort((a, b) => a.attemptIndex.compareTo(b.attemptIndex));
    return records;
  }

  static Future<void> saveAttemptRecord(BaselineAttemptRecord record) async {
    final File file = await DibhDataPaths.baselineAttemptFile(
      participantId: record.participantId,
      attemptIndex: record.attemptIndex,
    );
    await file.writeAsString(jsonEncode(record.toJson()));
    await saveThresholdSelection(record.thresholdSettingsUsed);
  }

  static Future<void> clearAttempts(String participantId) async {
    final List<File> files = await DibhDataPaths.listBaselineAttemptFiles(
      participantId,
    );
    for (final File file in files) {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }
}

class CurrentUserStore {
  const CurrentUserStore._();

  static Future<PersistedUserSession?> loadCurrentUser() async {
    final File file = await DibhDataPaths.currentUserFile();
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    return PersistedUserSession.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
  }

  static Future<void> saveCurrentUser(PersistedUserSession session) async {
    final File file = await DibhDataPaths.currentUserFile();
    await file.writeAsString(jsonEncode(session.toJson()));
  }

  static Future<void> clear() async {
    final File file = await DibhDataPaths.currentUserFile();
    if (await file.exists()) {
      await file.delete();
    }
    ParticipantService.clearCache();
    CalibrationService.clearCache();
  }
}

Future<void> persistCurrentUserSession({
  required UserRegistration userInfo,
  required DateTime fallbackRegisteredAt,
}) async {
  final ParticipantProfile? participant =
      await ParticipantService.loadParticipantProfile(userInfo.participantId);
  final PersistedUserSession? existing =
      await CurrentUserStore.loadCurrentUser();
  final DateTime registeredAt =
      participant?.studyStartDate ??
      ((existing != null &&
              existing.userInfo.participantId == userInfo.participantId)
          ? existing.registeredAt
          : fallbackRegisteredAt);
  await CurrentUserStore.saveCurrentUser(
    PersistedUserSession(
      userInfo: UserRegistration(
        name: participant?.displayName ?? userInfo.name,
        participantId: userInfo.participantId,
      ),
      registeredAt: registeredAt,
    ),
  );
}

class TrainingSessionStore {
  const TrainingSessionStore._();

  static Future<List<TrainingSessionSummary>> loadAll() async {
    final List<TrainingSessionSummary> summaries = <TrainingSessionSummary>[];
    final List<Directory> participants =
        await DibhDataPaths.listParticipantDirectories();
    for (final Directory directory in participants) {
      final String participantId = directory.path
          .split(Platform.pathSeparator)
          .last;
      summaries.addAll(await loadForUser(participantId));
    }
    summaries.sort((a, b) => a.completedAt.compareTo(b.completedAt));
    return summaries;
  }

  static Future<List<TrainingSessionSummary>> loadForUser(String userId) async {
    final Directory sessionsDirectory = await DibhDataPaths.sessionsDirectory(
      userId,
    );
    if (!await sessionsDirectory.exists()) {
      return <TrainingSessionSummary>[];
    }
    final List<File> files =
        sessionsDirectory
            .listSync(recursive: true)
            .whereType<File>()
            .where((File file) => file.path.endsWith('_summary.json'))
            .toList()
          ..sort((File a, File b) => a.path.compareTo(b.path));
    final List<TrainingSessionSummary> summaries = <TrainingSessionSummary>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      final TrainingSessionSummary summary = TrainingSessionSummary.fromJson(
        jsonDecode(content) as Map<String, dynamic>,
      );
      summaries.add(
        summary.summaryJsonPath.isEmpty
            ? TrainingSessionSummary(
                userId: summary.userId,
                displayName: summary.displayName,
                sessionId: summary.sessionId,
                day: summary.day,
                studyDayIndex: summary.studyDayIndex,
                trainingIndex: summary.trainingIndex,
                completedAt: summary.completedAt,
                bestHoldDurationSec: summary.bestHoldDurationSec,
                holdRmsDeg: summary.holdRmsDeg,
                holdVarianceDeg: summary.holdVarianceDeg,
                failureCount: summary.failureCount,
                missionCompleted: summary.missionCompleted,
                alignmentPassed: summary.alignmentPassed,
                alignmentFailureReason: summary.alignmentFailureReason,
                calibrationProfileIdUsed: summary.calibrationProfileIdUsed,
                thresholdSource: summary.thresholdSource,
                fullRecalibrationTriggered: summary.fullRecalibrationTriggered,
                currentRestCenter: summary.currentRestCenter,
                currentAnchorHoldCenter: summary.currentAnchorHoldCenter,
                currentRestToHoldDelta: summary.currentRestToHoldDelta,
                sessionTargetHoldCenter: summary.sessionTargetHoldCenter,
                sessionHoldMin: summary.sessionHoldMin,
                sessionHoldMax: summary.sessionHoldMax,
                csvPath: summary.csvPath,
                summaryJsonPath: file.path,
                targetHoldSec: summary.targetHoldSec,
                baselineMaximumHoldSec: summary.baselineMaximumHoldSec,
                microBreathingWarningCount: summary.microBreathingWarningCount,
                microBreathingRedoRequired: summary.microBreathingRedoRequired,
                microBreathingEventTimesMs: summary.microBreathingEventTimesMs,
                microBreathingWindowSec: summary.microBreathingWindowSec,
                microBreathingRobustPeakToPeakValues:
                    summary.microBreathingRobustPeakToPeakValues,
                microBreathingInsideBandRatios:
                    summary.microBreathingInsideBandRatios,
                microBreathingValidTurningPointCounts:
                    summary.microBreathingValidTurningPointCounts,
                microBreathingValidPeakCounts:
                    summary.microBreathingValidPeakCounts,
                microBreathingValidTroughCounts:
                    summary.microBreathingValidTroughCounts,
                microBreathingDetectionEnabled:
                    summary.microBreathingDetectionEnabled,
                microBreathingDetectionMethod:
                    summary.microBreathingDetectionMethod,
                redoReason: summary.redoReason,
              )
            : summary,
      );
    }
    summaries.sort((a, b) => a.completedAt.compareTo(b.completedAt));
    return summaries;
  }

  static Future<TrainingSessionSummary> appendSummary(
    TrainingSessionSummary summary,
  ) async {
    final File file = await DibhDataPaths.sessionSummaryFile(
      participantId: summary.userId,
      studyDayIndex: summary.studyDayIndex,
      trainingIndex: summary.trainingIndex,
    );
    final TrainingSessionSummary stored = TrainingSessionSummary(
      userId: summary.userId,
      displayName: summary.displayName,
      sessionId: summary.sessionId,
      day: summary.day,
      studyDayIndex: summary.studyDayIndex,
      trainingIndex: summary.trainingIndex,
      completedAt: summary.completedAt,
      bestHoldDurationSec: summary.bestHoldDurationSec,
      holdRmsDeg: summary.holdRmsDeg,
      holdVarianceDeg: summary.holdVarianceDeg,
      failureCount: summary.failureCount,
      missionCompleted: summary.missionCompleted,
      alignmentPassed: summary.alignmentPassed,
      alignmentFailureReason: summary.alignmentFailureReason,
      calibrationProfileIdUsed: summary.calibrationProfileIdUsed,
      thresholdSource: summary.thresholdSource,
      fullRecalibrationTriggered: summary.fullRecalibrationTriggered,
      currentRestCenter: summary.currentRestCenter,
      currentAnchorHoldCenter: summary.currentAnchorHoldCenter,
      currentRestToHoldDelta: summary.currentRestToHoldDelta,
      sessionTargetHoldCenter: summary.sessionTargetHoldCenter,
      sessionHoldMin: summary.sessionHoldMin,
      sessionHoldMax: summary.sessionHoldMax,
      csvPath: summary.csvPath,
      summaryJsonPath: file.path,
      targetHoldSec: summary.targetHoldSec,
      baselineMaximumHoldSec: summary.baselineMaximumHoldSec,
      microBreathingWarningCount: summary.microBreathingWarningCount,
      microBreathingRedoRequired: summary.microBreathingRedoRequired,
      microBreathingEventTimesMs: summary.microBreathingEventTimesMs,
      microBreathingWindowSec: summary.microBreathingWindowSec,
      microBreathingRobustPeakToPeakValues:
          summary.microBreathingRobustPeakToPeakValues,
      microBreathingInsideBandRatios: summary.microBreathingInsideBandRatios,
      microBreathingValidTurningPointCounts:
          summary.microBreathingValidTurningPointCounts,
      microBreathingValidPeakCounts: summary.microBreathingValidPeakCounts,
      microBreathingValidTroughCounts: summary.microBreathingValidTroughCounts,
      microBreathingDetectionEnabled: summary.microBreathingDetectionEnabled,
      microBreathingDetectionMethod: summary.microBreathingDetectionMethod,
      redoReason: summary.redoReason,
    );
    await file.writeAsString(jsonEncode(stored.toJson()));
    await DayTrainingService.registerCompletedTraining(
      participantId: stored.userId,
      studyDayIndex: stored.studyDayIndex,
      trainingIndex: stored.trainingIndex,
    );
    return stored;
  }
}

class TrainingLogService {
  const TrainingLogService._();

  static Future<List<TrainingSessionRecord>>
  loadSessionsForCurrentUser() async {
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser == null) return <TrainingSessionRecord>[];
    return loadSessionsForParticipant(currentUser.userInfo.participantId);
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForParticipant(
    String participantId,
  ) async {
    final ParticipantProfile? participant =
        await ParticipantService.loadParticipantProfile(participantId);
    final DateTime registeredAt = participant?.studyStartDate ?? DateTime.now();
    final List<TrainingSessionSummary> summaries =
        await TrainingSessionStore.loadForUser(participantId);
    return summaries
        .map(
          (TrainingSessionSummary summary) => TrainingSessionRecord.fromSummary(
            summary: summary,
            registeredAt: registeredAt,
            summaryJsonPath: summary.summaryJsonPath,
          ),
        )
        .toList();
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForUser(
    String userId, {
    DateTime? registeredAt,
  }) async {
    return loadSessionsForParticipant(userId);
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForDay(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<TrainingSessionRecord> sessions =
        await loadSessionsForParticipant(participantId);
    return sessions
        .where(
          (TrainingSessionRecord item) => item.studyDayIndex == studyDayIndex,
        )
        .toList()
      ..sort((a, b) => a.trainingIndex.compareTo(b.trainingIndex));
  }

  static Future<void> saveTrainingSession(
    TrainingSessionRecord record,
    List<String> rawSamples,
  ) async {
    final TrainingSessionSummary summary = TrainingSessionSummary(
      userId: record.participantId,
      displayName: record.displayName,
      sessionId: record.sessionId,
      day: dayStamp(record.calendarDate),
      studyDayIndex: record.studyDayIndex,
      trainingIndex: record.trainingIndex,
      completedAt: record.endTime ?? record.startTime ?? DateTime.now(),
      bestHoldDurationSec: record.durationSec ?? 0.0,
      holdRmsDeg: record.rms ?? 0.0,
      holdVarianceDeg: record.variance ?? 0.0,
      failureCount: record.failureCount ?? 0,
      missionCompleted: true,
      alignmentPassed: record.alignmentPassed,
      alignmentFailureReason: record.alignmentFailureReason,
      calibrationProfileIdUsed: record.calibrationProfileIdUsed,
      thresholdSource: 'reused_shifted_profile',
      fullRecalibrationTriggered: false,
      currentRestCenter: null,
      currentAnchorHoldCenter: null,
      currentRestToHoldDelta: null,
      sessionTargetHoldCenter: null,
      sessionHoldMin: null,
      sessionHoldMax: null,
      csvPath: record.rawCsvPath,
      summaryJsonPath: record.summaryJsonPath,
      targetHoldSec: 0.0,
      baselineMaximumHoldSec: 0.0,
      microBreathingWarningCount: record.microBreathingWarningCount,
      microBreathingRedoRequired: record.microBreathingRedoRequired,
      redoReason: record.redoReason,
    );
    await TrainingSessionStore.appendSummary(summary);
  }
}

String dayStamp(DateTime timestamp) {
  return '${timestamp.year.toString().padLeft(4, '0')}-'
      '${timestamp.month.toString().padLeft(2, '0')}-'
      '${timestamp.day.toString().padLeft(2, '0')}';
}

FullCalibrationProfile buildFullCalibrationProfile({
  required UserRegistration userInfo,
  required PredeterminedSetupResult setupResult,
  required HoldCalibrationResult calibrationResult,
  required double fullCalibrationRestCenter,
}) {
  final double holdCenter = meanOf(
    calibrationResult.trials.map((trial) => trial.meanAngleDeg).toList(),
  );
  final double holdBandHalfWidth =
      (calibrationResult.holdMaxAngleDeg - calibrationResult.holdMinAngleDeg) /
      2.0;
  final List<double> holdRmsValues = calibrationResult.trials
      .map((trial) => trial.stdDevDeg)
      .toList();
  final double stabilityRmsThreshold = max(0.8, meanOf(holdRmsValues) * 1.2);
  final double stabilityVarianceThreshold = max(
    0.6,
    meanOf(holdRmsValues.map((value) => value * value).toList()) * 1.2,
  );
  final double restToHoldDelta = holdCenter - fullCalibrationRestCenter;
  final DateTime now = DateTime.now();

  return FullCalibrationProfile(
    userId: userInfo.participantId,
    calibrationProfileId:
        'cal_${safeFileToken(userInfo.participantId)}_${now.millisecondsSinceEpoch}',
    createdAt: now,
    baselineMaxHoldMeanSec: setupResult.averageMaximumHoldSeconds,
    targetHoldSec: setupResult.targetHoldSeconds,
    fullCalibrationRestCenter: fullCalibrationRestCenter,
    fullCalibrationHoldCenter: holdCenter,
    restToHoldDelta: restToHoldDelta,
    holdBandHalfWidth: holdBandHalfWidth,
    holdMinRelative:
        calibrationResult.holdMinAngleDeg - fullCalibrationRestCenter,
    holdMaxRelative:
        calibrationResult.holdMaxAngleDeg - fullCalibrationRestCenter,
    stabilityRmsThreshold: stabilityRmsThreshold,
    stabilityVarianceThreshold: stabilityVarianceThreshold,
    entryVelocityThreshold: calibrationResult.holdEntryVelocityThresholdDegS,
    exitVelocityThreshold: calibrationResult.holdReentryVelocityThresholdDegS,
    dropoutGraceMs: calibrationResult.dropoutGraceMs,
    samplingRateHz: 100.0,
    signalQualitySummary:
        'rest=${fullCalibrationRestCenter.toStringAsFixed(2)}°; hold=${holdCenter.toStringAsFixed(2)}°; '
        'delta=${restToHoldDelta.toStringAsFixed(2)}°; hold_rms=${meanOf(holdRmsValues).toStringAsFixed(2)}°',
    fusionAxis: calibrationResult.fusionAxis,
    invertFusionSign: calibrationResult.invertFusionSign,
    holdEntryPaddingDeg: calibrationResult.holdEntryPaddingDeg,
    holdExitPaddingDeg: calibrationResult.holdExitPaddingDeg,
    holdExitVarianceMultiplier: calibrationResult.holdExitVarianceMultiplier,
    holdStableRequiredMs: calibrationResult.holdStableRequiredMs,
    holdReentryStableRequiredMs: calibrationResult.holdReentryStableRequiredMs,
    preferredHapticAmplitude: setupResult.hapticAmplitude,
    preferredHapticPitchHz: setupResult.hapticPitchHz,
  );
}

PredeterminedSetupResult buildSetupResultFromProfile(
  FullCalibrationProfile profile,
) {
  final double ratio = profile.baselineMaxHoldMeanSec <= 0
      ? 0.70
      : (profile.targetHoldSec / profile.baselineMaxHoldMeanSec)
            .clamp(0.05, 1.5)
            .toDouble();
  return PredeterminedSetupResult(
    averageMaximumHoldSeconds: profile.baselineMaxHoldMeanSec,
    targetHoldRatio: ratio,
    targetHoldSeconds: profile.targetHoldSec,
    hapticAmplitude: profile.preferredHapticAmplitude,
    hapticPitchHz: profile.preferredHapticPitchHz,
    hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(
      profile.preferredHapticPitchHz,
    ),
    fusionAxis: profile.fusionAxis,
    invertFusionSign: profile.invertFusionSign,
    trials: const <MaximumHoldTrialResult>[],
  );
}

PredeterminedSetupResult buildSetupResultFromParticipantProfile(
  ParticipantProfile profile,
) {
  final double ratio = profile.baselineMaxHoldMeanSec <= 0
      ? 0.70
      : (profile.targetHoldSec / profile.baselineMaxHoldMeanSec)
            .clamp(0.05, 1.5)
            .toDouble();
  return PredeterminedSetupResult(
    averageMaximumHoldSeconds: profile.baselineMaxHoldMeanSec,
    targetHoldRatio: ratio,
    targetHoldSeconds: profile.targetHoldSec,
    hapticAmplitude: profile.preferredHapticAmplitude,
    hapticPitchHz: profile.preferredHapticPitchHz,
    hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(
      profile.preferredHapticPitchHz,
    ),
    fusionAxis: profile.preferredFusionAxis,
    invertFusionSign: profile.preferredInvertFusionSign,
    trials: const <MaximumHoldTrialResult>[],
  );
}

SessionAlignmentProfile buildFullRecalibrationAlignmentProfile({
  required UserRegistration userInfo,
  required FullCalibrationProfile calibrationProfile,
  required int trainingIndex,
}) {
  final DateTime now = DateTime.now();
  final double sessionTargetHoldCenter =
      calibrationProfile.fullCalibrationHoldCenter;
  return SessionAlignmentProfile(
    userId: userInfo.participantId,
    sessionId: 'sess_${now.millisecondsSinceEpoch}',
    day: dayStamp(now),
    studyDayIndex: calibrationProfile is DailyCalibrationProfile
        ? calibrationProfile.studyDayIndex
        : 1,
    trainingIndex: trainingIndex,
    alignmentTimestamp: now,
    currentRestCenter: calibrationProfile.fullCalibrationRestCenter,
    currentAnchorHoldCenter: calibrationProfile.fullCalibrationHoldCenter,
    currentRestToHoldDelta: calibrationProfile.restToHoldDelta,
    deltaErrorAbs: 0.0,
    deltaErrorRatio: 1.0,
    alignmentPassed: true,
    alignmentFailureReason: '',
    sessionTargetHoldCenter: sessionTargetHoldCenter,
    sessionHoldMin:
        sessionTargetHoldCenter - calibrationProfile.holdBandHalfWidth,
    sessionHoldMax:
        sessionTargetHoldCenter + calibrationProfile.holdBandHalfWidth,
    calibrationProfileIdUsed: calibrationProfile.calibrationProfileId,
    fullRecalibrationTriggered: true,
    thresholdSource: 'full_recalibration',
  );
}

HoldCalibrationResult buildSessionCalibrationResult({
  required FullCalibrationProfile calibrationProfile,
  required SessionAlignmentProfile alignmentProfile,
  HoldCalibrationResult? calibrationTemplate,
}) {
  final HoldCalibrationResult template =
      calibrationTemplate ??
      buildCalibrationTemplateFromProfile(calibrationProfile);
  final double targetCenter =
      alignmentProfile.sessionTargetHoldCenter ??
      calibrationProfile.fullCalibrationHoldCenter;
  final double holdMin =
      alignmentProfile.sessionHoldMin ??
      (targetCenter - calibrationProfile.holdBandHalfWidth);
  final double holdMax =
      alignmentProfile.sessionHoldMax ??
      (targetCenter + calibrationProfile.holdBandHalfWidth);

  return template.copyWith(
    holdMinAngleDeg: holdMin,
    holdMaxAngleDeg: holdMax,
    holdEntryPaddingDeg: calibrationProfile.holdEntryPaddingDeg,
    holdExitPaddingDeg: calibrationProfile.holdExitPaddingDeg,
    holdVarianceThresholdDeg: calibrationProfile.stabilityRmsThreshold,
    holdExitVarianceMultiplier: calibrationProfile.holdExitVarianceMultiplier,
    holdEntryVelocityThresholdDegS: calibrationProfile.entryVelocityThreshold,
    holdReentryVelocityThresholdDegS: calibrationProfile.exitVelocityThreshold,
    holdStableRequiredMs: calibrationProfile.holdStableRequiredMs,
    holdReentryStableRequiredMs: calibrationProfile.holdReentryStableRequiredMs,
    dropoutGraceMs: calibrationProfile.dropoutGraceMs,
    fusionAxis: calibrationProfile.fusionAxis,
    invertFusionSign: calibrationProfile.invertFusionSign,
  );
}

HoldCalibrationResult buildCalibrationTemplateFromProfile(
  FullCalibrationProfile profile,
) {
  final double holdMin =
      profile.fullCalibrationHoldCenter - profile.holdBandHalfWidth;
  final double holdMax =
      profile.fullCalibrationHoldCenter + profile.holdBandHalfWidth;
  return HoldCalibrationResult(
    inhaleSeconds: 4,
    holdSeconds: 4,
    exhaleSeconds: 4,
    holdMinAngleDeg: holdMin,
    holdMaxAngleDeg: holdMax,
    holdEntryPaddingDeg: profile.holdEntryPaddingDeg,
    holdExitPaddingDeg: profile.holdExitPaddingDeg,
    holdVarianceThresholdDeg: profile.stabilityRmsThreshold,
    holdExitVarianceMultiplier: profile.holdExitVarianceMultiplier,
    holdEntryVelocityThresholdDegS: profile.entryVelocityThreshold,
    holdReentryVelocityThresholdDegS: profile.exitVelocityThreshold,
    holdStableRequiredMs: profile.holdStableRequiredMs,
    holdReentryStableRequiredMs: profile.holdReentryStableRequiredMs,
    dropoutGraceMs: profile.dropoutGraceMs,
    fusionAxis: profile.fusionAxis,
    invertFusionSign: profile.invertFusionSign,
    trials: const <TrialHoldStats>[],
  );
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

  double get holdCenterDeg => (holdMinAngleDeg + holdMaxAngleDeg) / 2.0;

  double get holdBandHalfWidthDeg => (holdMaxAngleDeg - holdMinAngleDeg) / 2.0;
}

enum SimpleHoldLevel { strict, balanced, forgiving }

enum AlertDelayLevel { short, normal, long }

enum HoldSensitivityPreset { strict, balanced, forgiving }

extension SimpleHoldLevelX on SimpleHoldLevel {
  String get label => switch (this) {
    SimpleHoldLevel.strict => 'Strict',
    SimpleHoldLevel.balanced => 'Balanced',
    SimpleHoldLevel.forgiving => 'Forgiving',
  };

  double get rangeMultiplier => switch (this) {
    SimpleHoldLevel.strict => 0.75,
    SimpleHoldLevel.balanced => 1.00,
    SimpleHoldLevel.forgiving => 1.25,
  };

  double get stabilityMultiplier => switch (this) {
    SimpleHoldLevel.strict => 0.75,
    SimpleHoldLevel.balanced => 1.00,
    SimpleHoldLevel.forgiving => 1.50,
  };
}

extension AlertDelayLevelX on AlertDelayLevel {
  String get label => switch (this) {
    AlertDelayLevel.short => 'Short',
    AlertDelayLevel.normal => 'Normal',
    AlertDelayLevel.long => 'Long',
  };

  int get dropoutGraceMs => switch (this) {
    AlertDelayLevel.short => 200,
    AlertDelayLevel.normal => 500,
    AlertDelayLevel.long => 900,
  };
}

extension HoldSensitivityPresetX on HoldSensitivityPreset {
  String get label => switch (this) {
    HoldSensitivityPreset.strict => 'Strict',
    HoldSensitivityPreset.balanced => 'Balanced',
    HoldSensitivityPreset.forgiving => 'Forgiving',
  };

  SimpleHoldLevel get holdRange => switch (this) {
    HoldSensitivityPreset.strict => SimpleHoldLevel.strict,
    HoldSensitivityPreset.balanced => SimpleHoldLevel.balanced,
    HoldSensitivityPreset.forgiving => SimpleHoldLevel.forgiving,
  };

  SimpleHoldLevel get motionSensitivity => switch (this) {
    HoldSensitivityPreset.strict => SimpleHoldLevel.strict,
    HoldSensitivityPreset.balanced => SimpleHoldLevel.balanced,
    HoldSensitivityPreset.forgiving => SimpleHoldLevel.forgiving,
  };

  AlertDelayLevel get alertDelay => switch (this) {
    HoldSensitivityPreset.strict => AlertDelayLevel.short,
    HoldSensitivityPreset.balanced => AlertDelayLevel.normal,
    HoldSensitivityPreset.forgiving => AlertDelayLevel.long,
  };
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
      home: const AppBootstrapGate(),
    );
  }
}

class AppBootstrapGate extends StatefulWidget {
  const AppBootstrapGate({super.key});

  @override
  State<AppBootstrapGate> createState() => _AppBootstrapGateState();
}

class _AppBootstrapGateState extends State<AppBootstrapGate> {
  PersistedUserSession? _persistedUser;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAppEntryState());
  }

  Future<void> _loadAppEntryState() async {
    final PersistedUserSession? persistedUser =
        await CurrentUserStore.loadCurrentUser();
    if (persistedUser != null) {
      await ParticipantService.loadParticipantProfile(
        persistedUser.userInfo.participantId,
      );
    }
    if (!mounted) return;
    setState(() {
      _persistedUser = persistedUser;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_persistedUser == null) {
      return const UserRegistrationPage();
    }
    return MainAppShell(
      userInfo: _persistedUser!.userInfo,
      registeredAt: _persistedUser!.registeredAt,
    );
  }
}

const int defaultDailyPracticeGoal = 3;
const int defaultPracticePlanDays = 7;
const String baselineRequiredMessage =
    'Baseline maximum-hold assessment is required before training. Please complete your maximum-hold tests first.';

class AppDashboardSnapshot {
  final UserRegistration userInfo;
  final DateTime registeredAt;
  final ParticipantProfile? participantProfile;
  final DailyCalibrationProfile? calibrationProfile;
  final List<TrainingSessionSummary> sessionSummaries;
  final List<SessionAlignmentProfile> alignmentHistory;
  final List<DayTrainingRecord> dayTrainingRecords;

  const AppDashboardSnapshot({
    required this.userInfo,
    required this.registeredAt,
    required this.participantProfile,
    required this.calibrationProfile,
    required this.sessionSummaries,
    required this.alignmentHistory,
    required this.dayTrainingRecords,
  });

  String get todayKey => dayStamp(DateTime.now());

  DayTrainingRecord? get todayDayRecord =>
      dayTrainingRecords.cast<DayTrainingRecord?>().firstWhere(
        (DayTrainingRecord? record) => record?.calendarDate == todayKey,
        orElse: () => null,
      );

  int get studyDay {
    if (todayDayRecord != null) return todayDayRecord!.studyDayIndex;
    if (dayTrainingRecords.isEmpty) return 1;
    return dayTrainingRecords
            .map((DayTrainingRecord item) => item.studyDayIndex)
            .reduce(max) +
        1;
  }

  List<TrainingSessionSummary> sessionsForDay(String day) {
    final List<TrainingSessionSummary> sessions = sessionSummaries
        .where((item) => item.day == day)
        .toList();
    sessions.sort((a, b) => a.trainingIndex.compareTo(b.trainingIndex));
    return sessions;
  }

  List<TrainingSessionSummary> get todaySessions => sessionsForDay(todayKey);

  int get completedSessionsToday =>
      todayDayRecord?.trainCount ??
      todaySessions.where((item) => item.missionCompleted).length;

  int get nextSessionIndex =>
      min(completedSessionsToday + 1, defaultDailyPracticeGoal);

  SessionAlignmentProfile? get lastAlignment {
    if (alignmentHistory.isEmpty) return null;
    final List<SessionAlignmentProfile> sorted =
        List<SessionAlignmentProfile>.from(
          alignmentHistory,
        )..sort((a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp));
    return sorted.isEmpty ? null : sorted.last;
  }

  SessionAlignmentProfile? get todayLastAlignment {
    final List<SessionAlignmentProfile> matches = alignmentHistory
        .where(
          (item) =>
              item.day == todayKey && item.userId == userInfo.participantId,
        )
        .toList();
    if (matches.isEmpty) return null;
    matches.sort(
      (a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp),
    );
    return matches.last;
  }

  bool get dailyCalibrationReady =>
      calibrationProfile != null &&
      todayDayRecord?.activeDailyCalibrationProfileId ==
          calibrationProfile!.calibrationProfileId;
}

class MainAppShell extends StatefulWidget {
  const MainAppShell({
    super.key,
    required this.userInfo,
    required this.registeredAt,
    this.initialIndex = 0,
  });

  final UserRegistration userInfo;
  final DateTime registeredAt;
  final int initialIndex;

  @override
  State<MainAppShell> createState() => _MainAppShellState();
}

class _MainAppShellState extends State<MainAppShell> {
  int _selectedIndex = 0;
  bool _loading = true;
  ParticipantProfile? _participantProfile;
  DailyCalibrationProfile? _profile;
  List<TrainingSessionSummary> _summaries = <TrainingSessionSummary>[];
  List<SessionAlignmentProfile> _alignmentHistory = <SessionAlignmentProfile>[];
  List<DayTrainingRecord> _dayTrainingRecords = <DayTrainingRecord>[];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    unawaited(_reloadDashboardData());
  }

  Future<void> _reloadDashboardData() async {
    final ParticipantProfile? participantProfile =
        await ParticipantService.loadParticipantProfile(
          widget.userInfo.participantId,
        );
    final List<DayTrainingRecord> dayTrainingRecords =
        await DayTrainingService.loadRecordsForParticipant(
          widget.userInfo.participantId,
        );
    final DayTrainingRecord? todayRecord =
        await DayTrainingService.getTodayRecord(widget.userInfo.participantId);
    final DailyCalibrationProfile? profile = todayRecord == null
        ? null
        : await CalibrationService.getActiveDailyCalibration(
            widget.userInfo.participantId,
            todayRecord.studyDayIndex,
          );
    final List<TrainingSessionSummary> summaries =
        await TrainingSessionStore.loadForUser(widget.userInfo.participantId);
    final List<SessionAlignmentProfile> alignment =
        await CalibrationService.loadAlignmentHistory(
          widget.userInfo.participantId,
        );
    if (!mounted) return;
    setState(() {
      _participantProfile = participantProfile;
      _profile = profile;
      _summaries = summaries;
      _alignmentHistory = alignment;
      _dayTrainingRecords = dayTrainingRecords;
      _loading = false;
    });
  }

  AppDashboardSnapshot get _snapshot => AppDashboardSnapshot(
    userInfo: widget.userInfo,
    registeredAt: widget.registeredAt,
    participantProfile: _participantProfile,
    calibrationProfile: _profile,
    sessionSummaries: _summaries,
    alignmentHistory: _alignmentHistory,
    dayTrainingRecords: _dayTrainingRecords,
  );

  PredeterminedSetupResult? _buildParticipantSetupResult() {
    if (_participantProfile == null || !_participantProfile!.hasBaselineSetup) {
      return null;
    }
    return buildSetupResultFromParticipantProfile(_participantProfile!);
  }

  bool get _baselineCompleted => _participantProfile?.hasBaselineSetup == true;

  Future<void> _openBaselineAssessment() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PredeterminedSetupPage(userInfo: widget.userInfo),
      ),
    );
    await _reloadDashboardData();
  }

  Future<bool> _showBaselineRequiredDialog() async {
    final bool? continueBaseline = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Baseline Required'),
          content: const Text(baselineRequiredMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue Baseline'),
            ),
          ],
        );
      },
    );
    return continueBaseline ?? false;
  }

  Future<bool> _ensureBaselineCompleted() async {
    if (_baselineCompleted) return true;
    final bool continueBaseline = await _showBaselineRequiredDialog();
    if (continueBaseline && mounted) {
      await _openBaselineAssessment();
    }
    return false;
  }

  Future<void> _startNextSession() async {
    if (!await _ensureBaselineCompleted()) {
      return;
    }
    final PredeterminedSetupResult? setupResult =
        _buildParticipantSetupResult();
    if (setupResult == null) {
      return;
    }
    final DayTrainingRecord todayRecord =
        await DayTrainingService.getOrCreateTodayRecord(
          widget.userInfo.participantId,
        );
    final DailyCalibrationProfile? dailyCalibration =
        await CalibrationService.getActiveDailyCalibration(
          widget.userInfo.participantId,
          todayRecord.studyDayIndex,
        );
    if (!mounted) return;
    if (dailyCalibration == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => CalibrationTimingPage(
            userInfo: widget.userInfo,
            setupResult: setupResult,
          ),
        ),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => SessionAlignmentPage(
            userInfo: widget.userInfo,
            calibrationProfile: dailyCalibration,
          ),
        ),
      );
    }
    await _reloadDashboardData();
  }

  Future<void> _recalibrate() async {
    if (!await _ensureBaselineCompleted()) {
      return;
    }
    if (!mounted) return;
    final PredeterminedSetupResult? setupResult =
        _buildParticipantSetupResult();
    if (setupResult == null) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CalibrationTimingPage(
          userInfo: widget.userInfo,
          setupResult: setupResult,
        ),
      ),
    );
    await _reloadDashboardData();
  }

  Future<void> _reassessBaseline() async {
    await _openBaselineAssessment();
  }

  Future<void> _switchUser() async {
    await CurrentUserStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AppBootstrapGate(),
      ),
      (Route<dynamic> route) => false,
    );
  }

  Future<void> _exportData() async {
    final int summaryCount = _summaries.length;
    final String latestPath = _summaries.isEmpty
        ? 'No sessions saved yet.'
        : _summaries.last.csvPath;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Export Data'),
          content: Text(
            'Session summaries saved: $summaryCount\n\n'
            'Raw session CSV files are stored in the Android public Downloads folder.\n\n'
            'Latest CSV:\n$latestPath',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _openTodayLog() {
    setState(() => _selectedIndex = 2);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final AppDashboardSnapshot snapshot = _snapshot;
    final List<Widget> screens = <Widget>[
      TodayScreen(
        snapshot: snapshot,
        onStartNextSession: _startNextSession,
        onViewTodayLog: _openTodayLog,
      ),
      TrainScreen(snapshot: snapshot, onStartNextSession: _startNextSession),
      ProgressScreen(snapshot: snapshot),
      SettingsScreen(
        snapshot: snapshot,
        onRecalibrate: _recalibrate,
        onReassessBaseline: _reassessBaseline,
        onExportData: _exportData,
        onSwitchUser: _switchUser,
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) {
          if (index == 1 && !_baselineCompleted) {
            unawaited(_ensureBaselineCompleted());
            return;
          }
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center),
            label: 'Train',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

enum TodaySessionVisualStatus { completed, pending, needsAlignment, incomplete }

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.snapshot,
    required this.onStartNextSession,
    required this.onViewTodayLog,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onStartNextSession;
  final VoidCallback onViewTodayLog;

  (TodaySessionVisualStatus, String) _statusForSlot(int index) {
    final TrainingSessionSummary? summary = snapshot.todaySessions
        .where((item) => item.trainingIndex == index)
        .cast<TrainingSessionSummary?>()
        .firstWhere((item) => item != null, orElse: () => null);
    if (summary != null) {
      return summary.missionCompleted
          ? (TodaySessionVisualStatus.completed, 'Completed')
          : (TodaySessionVisualStatus.incomplete, 'Incomplete');
    }
    if (index == snapshot.nextSessionIndex && !snapshot.dailyCalibrationReady) {
      return (TodaySessionVisualStatus.needsAlignment, 'Needs alignment');
    }
    return (TodaySessionVisualStatus.pending, 'Not started');
  }

  Color _statusColor(TodaySessionVisualStatus status) {
    switch (status) {
      case TodaySessionVisualStatus.completed:
        return const Color(0xFF15803D);
      case TodaySessionVisualStatus.pending:
        return const Color(0xFF6B7280);
      case TodaySessionVisualStatus.needsAlignment:
        return const Color(0xFFB45309);
      case TodaySessionVisualStatus.incomplete:
        return const Color(0xFFB42318);
    }
  }

  IconData _statusIcon(TodaySessionVisualStatus status) {
    switch (status) {
      case TodaySessionVisualStatus.completed:
        return Icons.check_circle;
      case TodaySessionVisualStatus.pending:
        return Icons.radio_button_unchecked;
      case TodaySessionVisualStatus.needsAlignment:
        return Icons.warning_amber_rounded;
      case TodaySessionVisualStatus.incomplete:
        return Icons.cancel;
    }
  }

  @override
  Widget build(BuildContext context) {
    final SessionAlignmentProfile? lastAlignment = snapshot.lastAlignment;
    final bool baselineCompleted =
        snapshot.participantProfile?.hasBaselineSetup == true;

    return Scaffold(
      appBar: AppBar(title: const Text('Today')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F766E), Color(0xFF1D4ED8)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.userInfo.name,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'User ID: ${snapshot.userInfo.participantId}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _InfoBadge(
                          icon: Icons.calendar_today_outlined,
                          text:
                              'Day ${snapshot.studyDay} of $defaultPracticePlanDays',
                        ),
                        _InfoBadge(
                          icon: Icons.flag_outlined,
                          text: '$defaultDailyPracticeGoal practice sessions',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: '7-Day DIBH Practice Plan',
                subtitle:
                    'Keep today’s practice focused. You can reuse the saved profile and only run quick alignment before each session.',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Completed today',
                            value:
                                '${snapshot.completedSessionsToday} / $defaultDailyPracticeGoal',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricTile(
                            label: 'Next session',
                            value: 'Session ${snapshot.nextSessionIndex}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Daily calibration',
                            value: !baselineCompleted
                                ? 'Baseline first'
                                : snapshot.dailyCalibrationReady
                                ? 'Ready'
                                : 'Needs check',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricTile(
                            label: 'Last alignment',
                            value: lastAlignment == null
                                ? 'No record'
                                : (lastAlignment.alignmentPassed
                                      ? 'Passed'
                                      : 'Retry needed'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: onStartNextSession,
                      icon: const Icon(Icons.play_circle_outline),
                      label: Text(
                        baselineCompleted
                            ? 'Start Next Session'
                            : 'Complete Baseline First',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: onViewTodayLog,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View Today’s Log'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'Today’s Session Progress',
                subtitle:
                    'Each training slot keeps the session status, hold duration, RMS, and failure count together.',
                child: Column(
                  children: List<Widget>.generate(defaultDailyPracticeGoal, (
                    int index,
                  ) {
                    final int sessionIndex = index + 1;
                    final TrainingSessionSummary? summary = snapshot
                        .todaySessions
                        .where((item) => item.trainingIndex == sessionIndex)
                        .cast<TrainingSessionSummary?>()
                        .firstWhere((item) => item != null, orElse: () => null);
                    final (
                      TodaySessionVisualStatus visualStatus,
                      String label,
                    ) = _statusForSlot(
                      sessionIndex,
                    );
                    final Color color = _statusColor(visualStatus);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFD9E3F0)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _statusIcon(visualStatus),
                            color: color,
                            size: 26,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Session $sessionIndex',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  summary == null
                                      ? 'Duration -- • RMS -- • Failures --'
                                      : 'Duration ${summary.bestHoldDurationSec.toStringAsFixed(2)} s • RMS ${summary.holdRmsDeg.toStringAsFixed(2)}° • Failures ${summary.failureCount}',
                                  style: const TextStyle(color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TrainScreen extends StatelessWidget {
  const TrainScreen({
    super.key,
    required this.snapshot,
    required this.onStartNextSession,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onStartNextSession;

  @override
  Widget build(BuildContext context) {
    final bool hasProfile =
        snapshot.participantProfile?.hasBaselineSetup == true;
    final SessionAlignmentProfile? todayAlignment = snapshot.todayLastAlignment;

    return Scaffold(
      appBar: AppBar(title: const Text('Train')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionPanel(
                title: 'Training Mode',
                subtitle:
                    'Start the next DIBH session with the reusable profile, then run only the quick placement check needed for this session.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.calibrationProfile != null
                          ? 'Active profile: ${snapshot.calibrationProfile!.calibrationProfileId}'
                          : (hasProfile
                                ? 'No daily calibration profile for today yet.'
                                : 'Baseline maximum-hold assessment is still required.'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hasProfile
                          ? 'Target hold: ${snapshot.participantProfile!.targetHoldSec.toStringAsFixed(2)} s'
                          : 'Complete the 3 maximum-hold attempts first before calibration or training.',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      todayAlignment == null
                          ? 'No alignment check has been run today yet.'
                          : 'Last alignment today: ${todayAlignment.alignmentPassed ? 'passed' : todayAlignment.alignmentFailureReason}',
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: onStartNextSession,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start Next Session'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'What Happens Next',
                subtitle:
                    'The app will reuse the saved profile and only ask for full recalibration when the placement check keeps failing.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('1. Run the quick pre-session alignment check.'),
                    SizedBox(height: 8),
                    Text(
                      '2. If alignment passes, continue into the session-specific confirmation step.',
                    ),
                    SizedBox(height: 8),
                    Text(
                      '3. If alignment fails, reposition the phone and retry.',
                    ),
                    SizedBox(height: 8),
                    Text(
                      '4. If alignment keeps failing, the app will require full recalibration.',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum ProgressViewTab { logs, consecutiveTrend, perSessionTrend }

enum PerSessionTrendMetric { duration, variance, rms }

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, required this.snapshot});

  final AppDashboardSnapshot snapshot;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  late Future<List<TrainingSessionRecord>> _recordsFuture;
  ProgressViewTab _selectedTab = ProgressViewTab.logs;
  PerSessionTrendMetric _selectedMetric = PerSessionTrendMetric.duration;

  @override
  void initState() {
    super.initState();
    _recordsFuture = _loadRecords();
  }

  @override
  void didUpdateWidget(covariant ProgressScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.userInfo.participantId !=
            widget.snapshot.userInfo.participantId ||
        oldWidget.snapshot.sessionSummaries.length !=
            widget.snapshot.sessionSummaries.length) {
      _recordsFuture = _loadRecords();
    }
  }

  Future<List<TrainingSessionRecord>> _loadRecords() {
    return TrainingLogService.loadSessionsForUser(
      widget.snapshot.userInfo.participantId,
      registeredAt: widget.snapshot.registeredAt,
    );
  }

  Future<void> _refreshRecords() async {
    setState(() {
      _recordsFuture = _loadRecords();
    });
    await _recordsFuture;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Progress'),
        actions: [
          IconButton(
            onPressed: _refreshRecords,
            tooltip: 'Refresh progress',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Container(
          color: const Color(0xFFF4F7FB),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Track your DIBH practice across sessions and days',
                      style: TextStyle(fontSize: 15, color: Colors.black54),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<ProgressViewTab>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.logs,
                          label: Text('Logs'),
                          icon: Icon(Icons.grid_view_rounded),
                        ),
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.consecutiveTrend,
                          label: Text('Consecutive Trend'),
                          icon: Icon(Icons.show_chart_rounded),
                        ),
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.perSessionTrend,
                          label: Text('Per-Session Trend'),
                          icon: Icon(Icons.bar_chart_rounded),
                        ),
                      ],
                      selected: <ProgressViewTab>{_selectedTab},
                      onSelectionChanged: (Set<ProgressViewTab> selection) {
                        setState(() => _selectedTab = selection.first);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: FutureBuilder<List<TrainingSessionRecord>>(
                  future: _recordsFuture,
                  builder:
                      (
                        BuildContext context,
                        AsyncSnapshot<List<TrainingSessionRecord>>
                        asyncSnapshot,
                      ) {
                        if (asyncSnapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        if (asyncSnapshot.hasError) {
                          return ListView(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            children: [
                              SectionPanel(
                                title: 'Unable to Load Progress',
                                subtitle:
                                    'Please try refreshing the training log dashboard.',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${asyncSnapshot.error}',
                                      style: const TextStyle(
                                        color: Color(0xFFB42318),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                      onPressed: _refreshRecords,
                                      icon: const Icon(Icons.refresh),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }

                        final List<TrainingSessionRecord> records =
                            asyncSnapshot.data ?? <TrainingSessionRecord>[];
                        final List<TrainingSessionRecord> completedRecords =
                            getSortedCompletedSessions(records);

                        return RefreshIndicator(
                          onRefresh: _refreshRecords,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            children: switch (_selectedTab) {
                              ProgressViewTab.logs => _buildLogsTab(
                                completedRecords,
                              ),
                              ProgressViewTab.consecutiveTrend =>
                                _buildConsecutiveTrendTab(completedRecords),
                              ProgressViewTab.perSessionTrend =>
                                _buildPerSessionTrendTab(completedRecords),
                            },
                          ),
                        );
                      },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLogsTab(List<TrainingSessionRecord> records) {
    return <Widget>[
      _ProgressTodaySummaryCard(snapshot: widget.snapshot),
      const SizedBox(height: 18),
      SectionPanel(
        title: 'Daily Session Logs',
        subtitle:
            'Review each study day as a Day × Session matrix with hold duration, RMS, and failure count.',
        child: records.isEmpty
            ? const Text(
                'No training sessions yet. Complete your first session to see progress.',
              )
            : _DaySessionMatrix(records: records),
      ),
    ];
  }

  List<Widget> _buildConsecutiveTrendTab(List<TrainingSessionRecord> records) {
    if (records.length < 2) {
      return <Widget>[
        SectionPanel(
          title: 'Consecutive Session Trend',
          subtitle:
              'Compare each completed session with the one immediately before it.',
          child: const Text(
            'Not enough completed sessions to calculate consecutive trends.',
          ),
        ),
      ];
    }

    final List<SessionDeltaPoint> deltaPoints = buildConsecutiveSessionTrend(
      records,
    );
    final double? averageDuration = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.durationPctChange)
          .whereType<double>()
          .toList(),
    );
    final double? averageVariance = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.variancePctChange)
          .whereType<double>()
          .toList(),
    );
    final double? averageRms = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.rmsPctChange)
          .whereType<double>()
          .toList(),
    );

    return <Widget>[
      SectionPanel(
        title: 'Consecutive Session Trend',
        subtitle:
            'Positive duration change is favorable, while negative variance and RMS change is favorable.',
        child: Column(
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average Duration % Change',
                    value: _formatPercent(averageDuration),
                    subtitle: 'Higher is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average Variance % Change',
                    value: _formatPercent(averageVariance),
                    subtitle: 'Lower is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average RMS % Change',
                    value: _formatPercent(averageRms),
                    subtitle: 'Lower is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Transitions Included',
                    value: '${deltaPoints.length}',
                    subtitle: 'Completed session-to-session steps',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'Duration % Change',
        subtitle:
            'How hold duration changes from one completed session to the next.',
        points: deltaPoints,
        metricLabel: 'Duration',
        lineColor: const Color(0xFF0F766E),
        isPositiveImprovement: true,
        valueForPoint: (SessionDeltaPoint point) => point.durationPctChange,
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'Variance % Change',
        subtitle:
            'Negative variance change indicates steadier hold performance.',
        points: deltaPoints,
        metricLabel: 'Variance',
        lineColor: const Color(0xFFB45309),
        isPositiveImprovement: false,
        valueForPoint: (SessionDeltaPoint point) => point.variancePctChange,
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'RMS % Change',
        subtitle: 'Negative RMS change indicates smoother hold performance.',
        points: deltaPoints,
        metricLabel: 'RMS',
        lineColor: const Color(0xFF2563EB),
        isPositiveImprovement: false,
        valueForPoint: (SessionDeltaPoint point) => point.rmsPctChange,
      ),
    ];
  }

  List<Widget> _buildPerSessionTrendTab(List<TrainingSessionRecord> records) {
    final List<SessionAggregatePoint> aggregatePoints =
        buildPerSessionIndexTrend(records);
    if (aggregatePoints.isEmpty) {
      return <Widget>[
        SectionPanel(
          title: 'Per-Session Trend',
          subtitle:
              'Aggregate Session 1, Session 2, and Session 3 across study days.',
          child: const Text(
            'Not enough data yet. Complete more sessions to view per-session trends.',
          ),
        ),
      ];
    }

    return <Widget>[
      SectionPanel(
        title: 'Per-Session Trend',
        subtitle:
            'Compare the mean and spread of each session index across study days.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<PerSessionTrendMetric>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.duration,
                  label: Text('Duration'),
                ),
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.variance,
                  label: Text('Variance'),
                ),
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.rms,
                  label: Text('RMS'),
                ),
              ],
              selected: <PerSessionTrendMetric>{_selectedMetric},
              onSelectionChanged: (Set<PerSessionTrendMetric> selection) {
                setState(() => _selectedMetric = selection.first);
              },
            ),
            const SizedBox(height: 16),
            _PerSessionBarChart(
              points: aggregatePoints,
              metric: _selectedMetric,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _AggregateStatsTable(points: aggregatePoints, metric: _selectedMetric),
    ];
  }
}

String _formatPercent(double? value) {
  if (value == null || !value.isFinite) return 'N/A';
  final String sign = value > 0 ? '+' : '';
  return '$sign${value.toStringAsFixed(1)}%';
}

String _formatMetricValue(double? value, String unit) {
  if (value == null || !value.isFinite) return 'N/A';
  return '${value.toStringAsFixed(2)}$unit';
}

class _ProgressTodaySummaryCard extends StatelessWidget {
  const _ProgressTodaySummaryCard({required this.snapshot});

  final AppDashboardSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final SessionAlignmentProfile? todayAlignment = snapshot.todayLastAlignment;
    return SectionPanel(
      title: 'Today Summary',
      subtitle:
          'A quick snapshot of today’s training plan, calibration state, and next step.',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Current study day',
                  value: 'Day ${snapshot.studyDay}',
                  subtitle: 'of $defaultPracticePlanDays',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricTile(
                  label: 'Sessions completed today',
                  value:
                      '${snapshot.completedSessionsToday} / $defaultDailyPracticeGoal',
                  subtitle: 'Next Session ${snapshot.nextSessionIndex}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Target hold duration',
                  value: snapshot.participantProfile == null
                      ? '--'
                      : '${snapshot.participantProfile!.targetHoldSec.toStringAsFixed(2)} s',
                  subtitle: 'Baseline target',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricTile(
                  label: 'Daily calibration',
                  value: snapshot.dailyCalibrationReady ? 'Ready' : 'Pending',
                  subtitle: todayAlignment == null
                      ? 'No alignment record yet'
                      : (todayAlignment.alignmentPassed
                            ? 'Last alignment passed'
                            : todayAlignment.alignmentFailureReason),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DaySessionMatrix extends StatelessWidget {
  const _DaySessionMatrix({required this.records});

  final List<TrainingSessionRecord> records;

  @override
  Widget build(BuildContext context) {
    final Map<int, Map<int, TrainingSessionRecord>> byDay =
        <int, Map<int, TrainingSessionRecord>>{};
    int maxSessionIndex = defaultDailyPracticeGoal;
    for (final TrainingSessionRecord record in records) {
      maxSessionIndex = max(maxSessionIndex, record.trainingIndex);
      byDay.putIfAbsent(
        record.studyDayIndex,
        () => <int, TrainingSessionRecord>{},
      );
      byDay[record.studyDayIndex]![record.trainingIndex] = record;
    }
    final List<int> dayIndices = byDay.keys.toList()..sort();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: <int, TableColumnWidth>{
          0: const FixedColumnWidth(108),
          for (int index = 1; index <= maxSessionIndex; index += 1)
            index: const FixedColumnWidth(132),
        },
        children: [
          TableRow(
            children: [
              _MatrixHeaderCell(label: 'Day'),
              for (int index = 1; index <= maxSessionIndex; index += 1)
                _MatrixHeaderCell(label: 'Session $index'),
            ],
          ),
          for (final int dayIndex in dayIndices)
            TableRow(
              children: [
                _MatrixDayCell(label: 'Day $dayIndex'),
                for (
                  int sessionIndex = 1;
                  sessionIndex <= maxSessionIndex;
                  sessionIndex += 1
                )
                  _MatrixValueCell(record: byDay[dayIndex]?[sessionIndex]),
              ],
            ),
        ],
      ),
    );
  }
}

class _MatrixHeaderCell extends StatelessWidget {
  const _MatrixHeaderCell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE7EEF7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class _MatrixDayCell extends StatelessWidget {
  const _MatrixDayCell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class _MatrixValueCell extends StatelessWidget {
  const _MatrixValueCell({required this.record});

  final TrainingSessionRecord? record;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: record == null ? const Color(0xFFF8FAFC) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: record == null
          ? const Text(
              '--',
              style: TextStyle(
                color: Colors.black45,
                fontWeight: FontWeight.w600,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${record!.durationSec!.toStringAsFixed(0)}s',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'RMS ${record!.rms?.toStringAsFixed(2) ?? '--'}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 2),
                Text(
                  'Fail ${record!.failureCount ?? '--'}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
    );
  }
}

class _TrendLineChartCard extends StatelessWidget {
  const _TrendLineChartCard({
    required this.title,
    required this.subtitle,
    required this.points,
    required this.metricLabel,
    required this.lineColor,
    required this.isPositiveImprovement,
    required this.valueForPoint,
  });

  final String title;
  final String subtitle;
  final List<SessionDeltaPoint> points;
  final String metricLabel;
  final Color lineColor;
  final bool isPositiveImprovement;
  final double? Function(SessionDeltaPoint point) valueForPoint;

  @override
  Widget build(BuildContext context) {
    final List<double> validValues = points
        .map(valueForPoint)
        .whereType<double>()
        .toList();
    if (validValues.isEmpty) {
      return SectionPanel(
        title: title,
        subtitle: subtitle,
        child: Text('No valid $metricLabel % changes are available yet.'),
      );
    }

    final double minValue = validValues.reduce(min);
    final double maxValue = validValues.reduce(max);
    final double maxAbs = max(maxValue.abs(), minValue.abs());
    final double padding = max(8.0, maxAbs * 0.2);
    final double chartMinY = min(minValue - padding, -padding);
    final double chartMaxY = max(maxValue + padding, padding);
    final int labelStep = max(1, (points.length / 6).ceil());
    final List<FlSpot> spots = List<FlSpot>.generate(points.length, (
      int index,
    ) {
      final double? value = valueForPoint(points[index]);
      return value == null ? FlSpot.nullSpot : FlSpot(index.toDouble(), value);
    });

    return SectionPanel(
      title: title,
      subtitle: subtitle,
      child: SizedBox(
        height: 260,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (points.length - 1).toDouble(),
            minY: chartMinY,
            maxY: chartMaxY,
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: max(10, (chartMaxY - chartMinY) / 4),
              getDrawingHorizontalLine: (double value) => FlLine(
                color: value == 0
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFFE2E8F0),
                strokeWidth: value == 0 ? 1.3 : 1,
                dashArray: value == 0 ? [6, 4] : null,
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 48,
                  getTitlesWidget: (double value, TitleMeta meta) {
                    return Text(
                      '${value.toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 42,
                  getTitlesWidget: (double value, TitleMeta meta) {
                    final int index = value.round();
                    if (index < 0 || index >= points.length) {
                      return const SizedBox.shrink();
                    }
                    if (index % labelStep != 0 && index != points.length - 1) {
                      return const SizedBox.shrink();
                    }
                    final Widget label = Text(
                      points[index].label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    );
                    return SideTitleWidget(
                      meta: meta,
                      space: 8,
                      child: points.length > 6
                          ? Transform.rotate(angle: -0.45, child: label)
                          : label,
                    );
                  },
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineTouchData: LineTouchData(
              handleBuiltInTouches: true,
              touchTooltipData: LineTouchTooltipData(
                getTooltipItems: (List<LineBarSpot> touchedSpots) {
                  return touchedSpots.map((LineBarSpot touchedSpot) {
                    final int index = touchedSpot.x.round();
                    final String label = points[index].label;
                    final String value = _formatPercent(touchedSpot.y);
                    return LineTooltipItem(
                      '$label\n$metricLabel $value',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  }).toList();
                },
              ),
            ),
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                HorizontalLine(
                  y: 0,
                  color: const Color(0xFF64748B),
                  strokeWidth: 1.2,
                  dashArray: [6, 4],
                ),
              ],
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: false,
                barWidth: 3,
                color: lineColor,
                dotData: FlDotData(
                  show: true,
                  getDotPainter:
                      (
                        FlSpot spot,
                        double percent,
                        LineChartBarData barData,
                        int index,
                      ) {
                        final bool improved = isPositiveImprovement
                            ? spot.y >= 0
                            : spot.y <= 0;
                        return FlDotCirclePainter(
                          radius: 4.5,
                          color: improved
                              ? const Color(0xFF15803D)
                              : const Color(0xFFB42318),
                          strokeWidth: 1.5,
                          strokeColor: Colors.white,
                        );
                      },
                ),
                belowBarData: BarAreaData(show: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PerSessionBarChart extends StatelessWidget {
  const _PerSessionBarChart({required this.points, required this.metric});

  final List<SessionAggregatePoint> points;
  final PerSessionTrendMetric metric;

  double? _value(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.meanDuration,
      PerSessionTrendMetric.variance => point.meanVariance,
      PerSessionTrendMetric.rms => point.meanRms,
    };
  }

  Color get _barColor => switch (metric) {
    PerSessionTrendMetric.duration => const Color(0xFF0F766E),
    PerSessionTrendMetric.variance => const Color(0xFFB45309),
    PerSessionTrendMetric.rms => const Color(0xFF2563EB),
  };

  String get _metricUnit => switch (metric) {
    PerSessionTrendMetric.duration => ' s',
    PerSessionTrendMetric.variance => '°',
    PerSessionTrendMetric.rms => '°',
  };

  String get _metricName => switch (metric) {
    PerSessionTrendMetric.duration => 'Mean duration',
    PerSessionTrendMetric.variance => 'Mean variance',
    PerSessionTrendMetric.rms => 'Mean RMS',
  };

  @override
  Widget build(BuildContext context) {
    final List<double> validValues = points
        .map(_value)
        .whereType<double>()
        .toList();
    if (validValues.isEmpty) {
      return const Text(
        'Not enough data yet. Complete more sessions to view per-session trends.',
      );
    }
    final double maxY = validValues.reduce(max);
    final double chartMaxY = max(1.0, maxY * 1.25);

    return SizedBox(
      height: 280,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          minY: 0,
          maxY: chartMaxY,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: max(1.0, chartMaxY / 4),
            getDrawingHorizontalLine: (double value) =>
                FlLine(color: const Color(0xFFE2E8F0), strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                getTitlesWidget: (double value, TitleMeta meta) {
                  return Text(
                    value.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (double value, TitleMeta meta) {
                  return SideTitleWidget(
                    meta: meta,
                    space: 10,
                    child: Text(
                      'Session ${value.toInt()}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem:
                  (
                    BarChartGroupData group,
                    int groupIndex,
                    BarChartRodData rod,
                    int rodIndex,
                  ) {
                    final SessionAggregatePoint point = points[groupIndex];
                    return BarTooltipItem(
                      'Session ${point.trainingIndex}\n$_metricName ${rod.toY.toStringAsFixed(2)}$_metricUnit\nn=${point.count}',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
            ),
          ),
          barGroups: points.map((SessionAggregatePoint point) {
            final double barValue = _value(point) ?? 0;
            return BarChartGroupData(
              x: point.trainingIndex,
              barRods: [
                BarChartRodData(
                  toY: barValue,
                  color: _value(point) == null
                      ? const Color(0xFFCBD5E1)
                      : _barColor,
                  width: 28,
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _AggregateStatsTable extends StatelessWidget {
  const _AggregateStatsTable({required this.points, required this.metric});

  final List<SessionAggregatePoint> points;
  final PerSessionTrendMetric metric;

  String get _metricTitle => switch (metric) {
    PerSessionTrendMetric.duration => 'Duration',
    PerSessionTrendMetric.variance => 'Variance',
    PerSessionTrendMetric.rms => 'RMS',
  };

  double? _meanValue(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.meanDuration,
      PerSessionTrendMetric.variance => point.meanVariance,
      PerSessionTrendMetric.rms => point.meanRms,
    };
  }

  double? _sdValue(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.sdDuration,
      PerSessionTrendMetric.variance => point.sdVariance,
      PerSessionTrendMetric.rms => point.sdRms,
    };
  }

  String get _unit => switch (metric) {
    PerSessionTrendMetric.duration => ' s',
    PerSessionTrendMetric.variance => '°',
    PerSessionTrendMetric.rms => '°',
  };

  @override
  Widget build(BuildContext context) {
    return SectionPanel(
      title: 'Aggregate Stats Table',
      subtitle:
          'Mean and sample SD for $_metricTitle, grouped by session index across study days.',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Session')),
            DataColumn(label: Text('Mean')),
            DataColumn(label: Text('SD')),
            DataColumn(label: Text('n')),
          ],
          rows: points.map((SessionAggregatePoint point) {
            return DataRow(
              cells: [
                DataCell(Text('Session ${point.trainingIndex}')),
                DataCell(Text(_formatMetricValue(_meanValue(point), _unit))),
                DataCell(Text(_formatMetricValue(_sdValue(point), _unit))),
                DataCell(Text('${point.count}')),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.snapshot,
    required this.onRecalibrate,
    required this.onReassessBaseline,
    required this.onExportData,
    required this.onSwitchUser,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onRecalibrate;
  final VoidCallback onReassessBaseline;
  final VoidCallback onExportData;
  final VoidCallback onSwitchUser;

  @override
  Widget build(BuildContext context) {
    final ParticipantProfile? participant = snapshot.participantProfile;
    final DailyCalibrationProfile? profile = snapshot.calibrationProfile;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionPanel(
                title: 'User Profile',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('User: ${snapshot.userInfo.name}'),
                    const SizedBox(height: 6),
                    Text('Participant ID: ${snapshot.userInfo.participantId}'),
                    const SizedBox(height: 6),
                    Text(
                      'Current target hold: ${participant?.targetHoldSec.toStringAsFixed(2) ?? '--'} s',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Baseline maximum hold mean: ${participant?.baselineMaxHoldMeanSec.toStringAsFixed(2) ?? '--'} s',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Active calibration profile: ${profile?.calibrationProfileId ?? 'None'}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'Calibration Controls',
                subtitle:
                    'Use these controls only when you need to refresh the reusable model or baseline target.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.tonal(
                      onPressed: onRecalibrate,
                      child: const Text('Recalibrate'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onReassessBaseline,
                      child: const Text('Reassess Baseline'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onExportData,
                      child: const Text('Export Data'),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: onSwitchUser,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFB42318),
                      ),
                      child: const Text('Switch User'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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

  Future<void> _continue() async {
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

    final UserRegistration userInfo = UserRegistration(
      name: name,
      participantId: participantId,
    );
    final ParticipantProfile participantProfile =
        await ParticipantService.createParticipantProfile(participantId, name);
    await persistCurrentUserSession(
      userInfo: UserRegistration(
        name: participantProfile.displayName,
        participantId: participantProfile.participantId,
      ),
      fallbackRegisteredAt: participantProfile.studyStartDate,
    );
    await ParticipantService.setCurrentParticipant(participantId);
    final PersistedUserSession? persistedSession =
        await CurrentUserStore.loadCurrentUser();
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: userInfo,
          registeredAt: persistedSession?.registeredAt ?? DateTime.now(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuidedPageScaffold(
      appBarTitle: 'Page 1: Registration',
      stepLabel: 'Step 1 of 6',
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
  const PredeterminedSetupPage({super.key, required this.userInfo});

  final UserRegistration userInfo;

  @override
  State<PredeterminedSetupPage> createState() => _PredeterminedSetupPageState();
}

class _PredeterminedSetupPageState extends State<PredeterminedSetupPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);
  static const Duration _liveMetricsRefreshInterval = Duration(
    milliseconds: 250,
  );
  static const int _requiredTrials = 3;
  static const int _holdCandidateGlitchTolerance =
      4; //在候选 hold 期间, 允许 几次小 glitch, 不会立刻取消候选状态

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final HapticPulseController _haptics = HapticPulseController();
  final HoldToneController _warningTone = HoldToneController();
  final ValueNotifier<int> _liveChartRevision = ValueNotifier<int>(0);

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
  final List<BaselineAttemptRecord> _baselineAttemptRecords =
      <BaselineAttemptRecord>[];
  final MicroBreathingGuardState _baselineMicroBreathing =
      MicroBreathingGuardState();
  final List<FlSpot> _liveSignalSpots = <FlSpot>[];
  final List<double> _restSamplesDeg = <double>[];
  final List<double> _candidateHoldSamplesDeg = <double>[];
  final List<double> _rollingAngleDeltaWindow = <double>[];
  final List<double> _activeHoldDeltaSamples = <double>[];
  late MaximumHoldThresholdSettings _thresholdSettings;
  ParticipantProfile? _participantProfile;

  bool _loadingBaselineState = true;
  bool _showAdvancedBaselineSettings = false;
  bool _isTesting = false;
  bool _trialActive = false;
  bool _isMaximumThresholdComplete = false;
  bool _isFinalizingMaximumHoldTrial = false;
  bool _isSetupConfirmed = false;
  bool _isSyncingTarget = false;
  bool _isSyncingRatio = false;
  String _fusionAxis = 'X';
  bool _invertFusionSign = false;
  double _entryDeltaThresholdDeg = 2.0;
  double _holdBandHalfWidthDeg = 2.0;
  double _stabilityMultiplier = 1.0;
  int _dropoutGraceMs = 500;
  bool _holdBandAdjustedManually = false;
  BaselineAttemptPhase _baselineAttemptPhase = BaselineAttemptPhase.idle;
  String _statusMessage =
      'Start Trial 1 when you are ready. The averaged result becomes the reusable baseline maximum-hold target for future training sessions.';

  DateTime? _testStartAt;
  DateTime? _restCaptureStartedAt;
  DateTime? _holdCandidateStartedAt;
  int _holdCandidateGlitches = 0;
  DateTime? _holdExitStartedAt;
  DateTime? _trialStartedAt;
  DateTime? _currentAttemptStartedAt;
  double? _restCenterDeg;
  double? _holdTargetCenterDeg;
  double? _baseHoldBandHalfWidthDeg;
  double? _baseRmsThresholdDeg;
  double? _baseVarianceThresholdDeg;
  double _latestEntryMagnitudeDeg = 0.0;
  double _latestSignedEntryDeltaDeg = 0.0;
  bool _latestEntryVelocityOk = false;
  bool _latestEntryStabilityOk = false;
  double? _entryMagnitudeAtHoldDetected;
  String? _holdEntryMethod;
  DateTime? _lastLiveMetricsRefreshAt;
  double _currentTrialElapsedSeconds = 0.0;
  int? _pendingTrialNumber;
  double? _pendingMeasuredDurationSeconds;

  @override
  void initState() {
    super.initState();
    _thresholdSettings = MaximumHoldThresholdSettings.defaults();
    unawaited(_loadBaselineState());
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
    _liveChartRevision.dispose();
    unawaited(_stopSensors());
    unawaited(_haptics.stop());
    unawaited(_warningTone.dispose());
    super.dispose();
  }

  bool get _hasActiveAttemptRecording => _isTesting || _trialActive;

  double get _signedAngleDeg => _tracker.signedAngleDeg(_invertFusionSign);

  double get _averageMaximumThresholdSeconds =>
      meanOf(_trials.map((trial) => trial.durationSeconds).toList());

  bool get _hasPendingTrialReview => _pendingTrialNumber != null;

  int get _nextTrialNumber => (_trials.length + 1).clamp(1, _requiredTrials);

  int get _effectiveDropoutGraceMs => _dropoutGraceMs;

  double get _currentAngleDeltaDeg =>
      _signedAngleDeg - (_restCenterDeg ?? _signedAngleDeg);

  double get _entryProgress =>
      (_latestEntryMagnitudeDeg / _entryDeltaThresholdDeg).clamp(0.0, 1.0);

  int get _entryStableProgressMs {
    if (_holdCandidateStartedAt == null) return 0;
    return DateTime.now().difference(_holdCandidateStartedAt!).inMilliseconds;
  }

  double? get _effectiveHoldBandHalfWidthDeg {
    return _holdBandHalfWidthDeg.clamp(0.5, 6.0).toDouble();
  }

  double get _microBreathingMinPeakProminenceDeg {
    final double halfWidth =
        (_effectiveHoldBandHalfWidthDeg ?? _holdBandHalfWidthDeg).clamp(
          0.5,
          6.0,
        );
    return max(0.10, halfWidth * 0.15);
  }

  double get _microBreathingPeakToPeakThresholdDeg {
    final double halfWidth =
        (_effectiveHoldBandHalfWidthDeg ?? _holdBandHalfWidthDeg).clamp(
          0.5,
          6.0,
        );
    return max(0.20, halfWidth * 0.35);
  }

  double? get _effectiveRmsThresholdDeg {
    final double base = (_baseRmsThresholdDeg ?? 0.8).clamp(0.2, 10.0);
    return base * _stabilityMultiplier;
  }

  double? get _effectiveVarianceThresholdDeg {
    final double base = (_baseVarianceThresholdDeg ?? 0.8).clamp(0.1, 12.0);
    return base * _stabilityMultiplier * _stabilityMultiplier;
  }

  double? get _holdLowerBoundDeg {
    final double? center = _holdTargetCenterDeg;
    final double? halfWidth = _effectiveHoldBandHalfWidthDeg;
    if (center == null || halfWidth == null) return null;
    return center - halfWidth;
  }

  double? get _holdUpperBoundDeg {
    final double? center = _holdTargetCenterDeg;
    final double? halfWidth = _effectiveHoldBandHalfWidthDeg;
    if (center == null || halfWidth == null) return null;
    return center + halfWidth;
  }

  BaselineThresholdSelection _buildThresholdSelection({
    required String baselineAttemptId,
    int? studyDayIndex,
  }) {
    return BaselineThresholdSelection(
      participantId: widget.userInfo.participantId,
      displayName: widget.userInfo.name,
      baselineAttemptId: baselineAttemptId,
      studyDayIndex: studyDayIndex,
      timestamp: DateTime.now(),
      holdPositionBandSetting: _baselineBandTone(),
      rangeMultiplier:
          _baseHoldBandHalfWidthDeg == null || _baseHoldBandHalfWidthDeg! <= 0
          ? 1.0
          : _holdBandHalfWidthDeg / _baseHoldBandHalfWidthDeg!,
      motionSensitivitySetting: _motionSensitivityTone(),
      stabilityMultiplier: _stabilityMultiplier,
      alertDelaySetting: _alertDelayTone(),
      entryDeltaThresholdDeg: _entryDeltaThresholdDeg,
      dropoutGraceMs: _effectiveDropoutGraceMs,
      restCenter: _restCenterDeg,
      holdTargetCenter: _holdTargetCenterDeg,
      holdUpperBound: _holdUpperBoundDeg,
      holdLowerBound: _holdLowerBoundDeg,
      holdBandHalfWidthDeg: _holdBandHalfWidthDeg,
      motionSensitivityValue: _stabilityMultiplier,
      alertDelayValueMs: _dropoutGraceMs,
      effectiveHoldBandHalfWidth: _effectiveHoldBandHalfWidthDeg,
      rmsThreshold: _effectiveRmsThresholdDeg,
      varianceThreshold: _effectiveVarianceThresholdDeg,
    );
  }

  Future<void> _loadBaselineState() async {
    final ParticipantProfile profile =
        await ParticipantService.createParticipantProfile(
          widget.userInfo.participantId,
          widget.userInfo.name,
        );
    final BaselineThresholdSelection? savedSelection =
        await BaselineDataService.loadThresholdSelection(
          widget.userInfo.participantId,
        );
    final List<BaselineAttemptRecord> storedAttemptRecords =
        await BaselineDataService.loadAttemptRecords(
          widget.userInfo.participantId,
        );
    final List<MaximumHoldTrialResult> storedTrials = profile.maxHoldAttemptsSec
        .take(_requiredTrials)
        .map(
          (double seconds) => MaximumHoldTrialResult(durationSeconds: seconds),
        )
        .toList();
    final bool baselineCompleted = profile.hasBaselineSetup;
    final double ratioPercent =
        profile.hasBaselineSetup && profile.baselineMaxHoldMeanSec > 0
        ? ((profile.targetHoldSec / profile.baselineMaxHoldMeanSec) * 100.0)
              .clamp(5.0, 100.0)
              .toDouble()
        : 70.0;

    if (!mounted) return;
    setState(() {
      _participantProfile = profile;
      _trials
        ..clear()
        ..addAll(storedTrials);
      _baselineAttemptRecords
        ..clear()
        ..addAll(storedAttemptRecords);
      _amplitudeController.text = profile.preferredHapticAmplitude.toString();
      _pitchController.text = profile.preferredHapticPitchHz.toStringAsFixed(1);
      _fusionAxis = profile.preferredFusionAxis;
      _invertFusionSign = profile.preferredInvertFusionSign;
      if (savedSelection != null) {
        _entryDeltaThresholdDeg = savedSelection.entryDeltaThresholdDeg
            .clamp(0.5, 8.0)
            .toDouble();
        _holdBandHalfWidthDeg = savedSelection.holdBandHalfWidthDeg
            .clamp(0.5, 6.0)
            .toDouble();
        _stabilityMultiplier = savedSelection.motionSensitivityValue
            .clamp(0.5, 2.0)
            .toDouble();
        _dropoutGraceMs = savedSelection.alertDelayValueMs
            .clamp(100, 1500)
            .toInt();
        _holdBandAdjustedManually = true;
      }
      _ratioController.text = ratioPercent.toStringAsFixed(
        ratioPercent == ratioPercent.roundToDouble() ? 0 : 1,
      );
      _targetDurationController.text = baselineCompleted
          ? profile.targetHoldSec.toStringAsFixed(2)
          : '';
      _isMaximumThresholdComplete = baselineCompleted;
      _isSetupConfirmed = baselineCompleted;
      _loadingBaselineState = false;
      if (baselineCompleted) {
        _statusMessage =
            'Baseline already completed for this participant. You can continue to daily calibration or reset and reassess.';
      } else if (storedTrials.isNotEmpty) {
        _statusMessage =
            'Resume the baseline assessment. ${storedTrials.length} of $_requiredTrials attempts are already saved.';
      }
    });
  }

  int _safeCurrentAmplitude(int fallback) {
    final int? parsed = int.tryParse(_amplitudeController.text.trim());
    if (parsed == null) return fallback;
    return parsed.clamp(1, 255);
  }

  double _currentWarningPitchHz() {
    final double? parsed = double.tryParse(_pitchController.text.trim());
    if (parsed == null || parsed <= 0 || !parsed.isFinite) return 6.0;
    return parsed;
  }

  double _safeCurrentPitchHz(double fallback) {
    final double? parsed = double.tryParse(_pitchController.text.trim());
    if (parsed == null || parsed <= 0 || !parsed.isFinite) return fallback;
    return parsed;
  }

  Future<void> _saveCurrentThresholdSelection() async {
    await BaselineDataService.saveThresholdSelection(
      _buildThresholdSelection(
        baselineAttemptId:
            'baseline_pref_${safeFileToken(widget.userInfo.participantId)}',
      ),
    );
  }

  Future<void> _persistBaselineState({
    required String baselineStatus,
    List<double>? attempts,
    double? baselineMeanSec,
    double? targetHoldSec,
    DateTime? baselineCompletedAt,
  }) async {
    final ParticipantProfile baseProfile =
        _participantProfile ??
        await ParticipantService.createParticipantProfile(
          widget.userInfo.participantId,
          widget.userInfo.name,
        );
    final List<double> storedAttempts =
        attempts ??
        _trials
            .map((MaximumHoldTrialResult trial) => trial.durationSeconds)
            .toList();
    final ParticipantProfile updated = baseProfile.copyWith(
      displayName: widget.userInfo.name,
      baselineStatus: baselineStatus,
      maxHoldAttemptsSec: storedAttempts,
      maxHoldAttemptsCompleted: storedAttempts.length,
      baselineMaxHoldMeanSec: baselineMeanSec ?? 0.0,
      targetHoldSec: targetHoldSec ?? 0.0,
      baselineCompletedAt: baselineCompletedAt,
      preferredHapticAmplitude: _safeCurrentAmplitude(
        baseProfile.preferredHapticAmplitude,
      ),
      preferredHapticPitchHz: _safeCurrentPitchHz(
        baseProfile.preferredHapticPitchHz,
      ),
      preferredFusionAxis: _fusionAxis,
      preferredInvertFusionSign: _invertFusionSign,
    );
    await ParticipantService.saveParticipantProfile(updated);
    _participantProfile = updated;
    await _saveCurrentThresholdSelection();
  }

  Future<void> _discardActiveAttemptForLeave() async {
    await _stopCurrentAttempt(
      keepForReview: false,
      statusMessage: _trials.isEmpty
          ? 'Current attempt stopped. Start Trial 1 when you are ready.'
          : 'Current attempt stopped. Your completed trials are still saved.',
    );
    _tracker.reset();
    _isFinalizingMaximumHoldTrial = false;
    _currentTrialElapsedSeconds = 0.0;
    _resetLiveSignalState();
    await _persistBaselineState(
      baselineStatus: _trials.isEmpty ? 'in_progress' : 'in_progress',
    );
  }

  Future<bool> _handleLeavePage() async {
    if (_hasActiveAttemptRecording) {
      final bool? shouldLeave = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: const Text('Leave Baseline Assessment?'),
            content: const Text(
              'You are currently recording a maximum-hold attempt. Leaving now will stop this attempt. Do you want to leave?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Stay'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Leave'),
              ),
            ],
          );
        },
      );
      if (shouldLeave != true) return false;
      await _discardActiveAttemptForLeave();
      return true;
    }

    final String status = _isMaximumThresholdComplete
        ? 'completed'
        : (_trials.isEmpty ? 'not_started' : 'in_progress');
    await _persistBaselineState(
      baselineStatus: status,
      baselineMeanSec: _isMaximumThresholdComplete
          ? _averageMaximumThresholdSeconds
          : 0.0,
      targetHoldSec: _isMaximumThresholdComplete
          ? (_currentTargetHoldSeconds() ?? 0.0)
          : 0.0,
      baselineCompletedAt: _isMaximumThresholdComplete
          ? (_participantProfile?.baselineCompletedAt ?? DateTime.now())
          : null,
    );
    return true;
  }

  void _resetLiveSignalState() {
    unawaited(_warningTone.stopStabilityWarningLoop());
    _testStartAt = null;
    _restCaptureStartedAt = null;
    _restSamplesDeg.clear();
    _candidateHoldSamplesDeg.clear();
    _rollingAngleDeltaWindow.clear();
    _activeHoldDeltaSamples.clear();
    _liveSignalSpots.clear();
    _restCenterDeg = null;
    _holdTargetCenterDeg = null;
    _baseHoldBandHalfWidthDeg = null;
    _baseRmsThresholdDeg = null;
    _baseVarianceThresholdDeg = null;
    _latestEntryMagnitudeDeg = 0.0;
    _latestSignedEntryDeltaDeg = 0.0;
    _latestEntryVelocityOk = false;
    _latestEntryStabilityOk = false;
    _entryMagnitudeAtHoldDetected = null;
    _holdEntryMethod = null;
    _lastLiveMetricsRefreshAt = null;
    _baselineMicroBreathing.resetAll();
    _baselineAttemptPhase = BaselineAttemptPhase.idle;
    _notifyLiveChartChanged();
  }

  void _appendLivePoint(DateTime now) {
    if (_testStartAt == null) return;
    final double elapsedSeconds =
        now.difference(_testStartAt!).inMilliseconds / 1000.0;
    _liveSignalSpots.add(FlSpot(elapsedSeconds, _currentAngleDeltaDeg));
    const int maxPoints = 600;
    if (_liveSignalSpots.length > maxPoints) {
      _liveSignalSpots.removeRange(0, _liveSignalSpots.length - maxPoints);
    }
  }

  void _notifyLiveChartChanged() {
    if (!mounted) return;
    _liveChartRevision.value += 1;
  }

  void _refreshLiveMonitorMetrics({bool force = false}) {
    if (!mounted) return;
    final DateTime now = DateTime.now();
    if (!force &&
        _lastLiveMetricsRefreshAt != null &&
        now.difference(_lastLiveMetricsRefreshAt!) <
            _liveMetricsRefreshInterval) {
      return;
    }
    _lastLiveMetricsRefreshAt = now;
    setState(() {});
  }

  void _updatePhaseLabel({
    required bool withinRange,
    required bool unstableMovement,
  }) {
    if (_baselineAttemptPhase == BaselineAttemptPhase.redoRequired) {
      return;
    }
    if (unstableMovement) {
      _baselineAttemptPhase = BaselineAttemptPhase.unstableMovement;
      return;
    }
    if (withinRange) {
      _baselineAttemptPhase = BaselineAttemptPhase.withinRange;
      return;
    }
    _baselineAttemptPhase = BaselineAttemptPhase.outOfRange;
  }

  Future<void> _triggerBaselineMicroBreathingWarning() async {
    final int warningCount = _baselineMicroBreathing.warningCountCurrentSet;
    _baselineAttemptPhase = BaselineAttemptPhase.microBreathingWarning;
    _statusMessage = warningCount >= microBreathingWarningLimit
        ? 'Repeated small breathing-like movement detected. Try to keep your hold still.'
        : 'Small breathing-like movement detected. Try to keep your hold still.';
    await playMicroBreathingWarningFeedback();
    _refreshLiveMonitorMetrics(force: true);
  }

  Future<bool> _evaluateBaselineMicroBreathing({
    required DateTime now,
    required double angleDeltaDeg,
    required bool insideBand,
  }) async {
    if (!_trialActive ||
        _holdTargetCenterDeg == null ||
        _trialStartedAt == null) {
      await _warningTone.stopStabilityWarningLoop();
      return false;
    }
    final int sampleTimeMs = now.difference(_trialStartedAt!).inMilliseconds;
    final MicroBreathingGuardUpdate update = updateMicroBreathingGuard(
      state: _baselineMicroBreathing,
      now: now,
      sampleTimeMs: sampleTimeMs,
      sampleAngleDeltaDeg: angleDeltaDeg,
      insideBand: insideBand,
      holdTargetCenterDeg: _holdTargetCenterDeg!,
      minPeakProminenceDeg: _microBreathingMinPeakProminenceDeg,
      peakToPeakThreshold: _microBreathingPeakToPeakThresholdDeg,
      warningMarkerSeconds: sampleTimeMs / 1000.0,
    );
    if (update.detection?.detected == true) {
      await _warningTone.startStabilityWarningLoop(
        pitchHz: _currentWarningPitchHz(),
      );
    } else {
      await _warningTone.stopStabilityWarningLoop();
    }
    if (update.triggeredWarning) {
      await _triggerBaselineMicroBreathingWarning();
      return true;
    }
    return false;
  }

  Future<void> _setCurrentPositionAsHoldTarget({
    bool manual = false,
    DateTime? now,
  }) async {
    if (_restCenterDeg == null) return;
    if (manual && _latestEntryMagnitudeDeg < 0.3) {
      final bool? shouldForceLock = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: const Text('Signal Change Is Very Small'),
            content: const Text(
              'Signal change is very small. Please check phone placement. Do you still want to set the current position as the hold target?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Set Anyway'),
              ),
            ],
          );
        },
      );
      if (shouldForceLock != true) {
        if (mounted) {
          setState(() {
            _statusMessage =
                'Signal change is very small. Please check phone placement.';
          });
        }
        return;
      }
    }
    final DateTime timestamp = now ?? DateTime.now();
    final MaximumHoldThresholdSettings settings = _thresholdSettings;
    final List<double> sourceSamples = _candidateHoldSamplesDeg.isNotEmpty
        ? _candidateHoldSamplesDeg
        : _rollingAngleDeltaWindow;
    final double angleMeanDelta = sourceSamples.isEmpty
        ? _currentAngleDeltaDeg
        : medianOf(sourceSamples);
    final double rollingStdDev = sourceSamples.length < 2
        ? 0.0
        : stdDevOf(sourceSamples);
    final double rollingVariance = sourceSamples.length < 2
        ? 0.0
        : varianceOf(sourceSamples);

    _holdTargetCenterDeg = angleMeanDelta;
    _baseHoldBandHalfWidthDeg = max(
      settings.bandToleranceFloorDeg,
      rollingStdDev * settings.bandToleranceVarianceMultiplier +
          settings.bandToleranceOffsetDeg,
    );
    _baseRmsThresholdDeg = max(0.6, rollingStdDev * 1.2 + 0.2);
    _baseVarianceThresholdDeg = max(
      settings.varianceLimitFloorDeg,
      rollingVariance * settings.varianceLimitVarianceMultiplier +
          settings.varianceLimitOffsetDeg,
    );
    if (!_holdBandAdjustedManually) {
      _holdBandHalfWidthDeg = _baseHoldBandHalfWidthDeg!
          .clamp(0.5, 6.0)
          .toDouble();
    }
    _trialActive = true;
    _trialStartedAt = timestamp;
    _currentAttemptStartedAt ??= timestamp;
    _currentTrialElapsedSeconds = 0.0;
    _holdExitStartedAt = null;
    _activeHoldDeltaSamples.clear();
    _baselineMicroBreathing.resetForNewSet();
    _entryMagnitudeAtHoldDetected = _latestEntryMagnitudeDeg;
    _holdEntryMethod = manual ? 'manual' : 'auto';
    _statusMessage = manual
        ? 'Hold detected. Manual hold target locked. Keep holding inside the band.'
        : 'Hold detected. Keep holding inside the band.';
    _baselineAttemptPhase = BaselineAttemptPhase.holdDetected;
    _candidateHoldSamplesDeg.clear();
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    await _saveCurrentThresholdSelection();
    await _haptics.start(
      amplitude: _currentAmplitude(),
      pitchHz: _currentPitchHz(),
    );
    _refreshLiveMonitorMetrics(force: true);
  }

  Future<void> _recordCompletedBaselineAttempt() async {
    if (_restCenterDeg == null || _holdTargetCenterDeg == null) return;
    final DateTime endTime = DateTime.now();
    final DateTime startTime = _currentAttemptStartedAt ?? endTime;
    final double holdRms = _activeHoldDeltaSamples.length < 2
        ? 0.0
        : stdDevOf(_activeHoldDeltaSamples);
    final double holdVariance = _activeHoldDeltaSamples.length < 2
        ? 0.0
        : varianceOf(_activeHoldDeltaSamples);
    final int attemptIndex = _pendingTrialNumber ?? _nextTrialNumber;
    final DayTrainingRecord? todayRecord =
        await DayTrainingService.getTodayRecord(widget.userInfo.participantId);
    final String attemptId =
        'baseline_${safeFileToken(widget.userInfo.participantId)}_attempt_$attemptIndex'
        '_${endTime.millisecondsSinceEpoch}';
    final BaselineThresholdSelection thresholdSelection =
        _buildThresholdSelection(
          baselineAttemptId: attemptId,
          studyDayIndex: todayRecord?.studyDayIndex,
        );
    final BaselineAttemptRecord record = BaselineAttemptRecord(
      participantId: widget.userInfo.participantId,
      displayName: widget.userInfo.name,
      baselineAttemptId: attemptId,
      attemptIndex: attemptIndex,
      studyDayIndex: todayRecord?.studyDayIndex,
      startTime: startTime,
      endTime: endTime,
      entryDeltaThresholdDeg: _entryDeltaThresholdDeg,
      entryMagnitudeAtHoldDetected: _entryMagnitudeAtHoldDetected ?? 0.0,
      holdEntryMethod: _holdEntryMethod ?? 'auto',
      maxHoldDurationSec: _currentTrialElapsedSeconds,
      restCenter: _restCenterDeg!,
      holdTargetCenter: _holdTargetCenterDeg!,
      holdUpperBound: _holdUpperBoundDeg ?? _holdTargetCenterDeg!,
      holdLowerBound: _holdLowerBoundDeg ?? _holdTargetCenterDeg!,
      effectiveHoldBandHalfWidth: _effectiveHoldBandHalfWidthDeg ?? 0.0,
      rmsDuringHold: holdRms,
      varianceDuringHold: holdVariance,
      thresholdSettingsUsed: thresholdSelection,
      microBreathingWarningCount:
          _baselineMicroBreathing.warningCountCurrentSet,
      microBreathingRedoRequired: false,
      microBreathingEventTimesMs: List<int>.from(
        _baselineMicroBreathing.eventTimesMs,
      ),
      microBreathingWindowSec: microBreathingWindowSec,
      microBreathingRobustPeakToPeakValues: List<double>.from(
        _baselineMicroBreathing.robustPeakToPeakValues,
      ),
      microBreathingInsideBandRatios: List<double>.from(
        _baselineMicroBreathing.insideBandRatios,
      ),
      microBreathingValidTurningPointCounts: List<int>.from(
        _baselineMicroBreathing.validTurningPointCounts,
      ),
      microBreathingValidPeakCounts: List<int>.from(
        _baselineMicroBreathing.validPeakCounts,
      ),
      microBreathingValidTroughCounts: List<int>.from(
        _baselineMicroBreathing.validTroughCounts,
      ),
      microBreathingDetectionEnabled: true,
      microBreathingDetectionMethod: microBreathingDetectionMethod,
      redoReason: '',
    );
    await BaselineDataService.saveAttemptRecord(record);
    _baselineAttemptRecords
      ..removeWhere(
        (BaselineAttemptRecord item) => item.attemptIndex == attemptIndex,
      )
      ..add(record)
      ..sort((a, b) => a.attemptIndex.compareTo(b.attemptIndex));
  }

  Future<void> _stopCurrentAttempt({
    required bool keepForReview,
    String? statusMessage,
  }) async {
    await _stopSensors();
    await _haptics.stop();
    await _warningTone.stopStabilityWarningLoop();
    _isTesting = false;
    _trialActive = false;
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    _holdExitStartedAt = null;
    _trialStartedAt = null;
    _baselineAttemptPhase = keepForReview
        ? BaselineAttemptPhase.holdEnded
        : BaselineAttemptPhase.idle;
    if (!keepForReview) {
      _currentTrialElapsedSeconds = 0.0;
      _currentAttemptStartedAt = null;
    }
    _statusMessage = statusMessage ?? _statusMessage;
    _refreshLiveMonitorMetrics(force: true);
  }

  Future<void> _manuallyStopAttempt() async {
    if (!_isTesting && !_trialActive) return;
    if (_trialActive && _currentTrialElapsedSeconds > 0) {
      await _finalizeTrialForReview(
        elapsedSeconds: _currentTrialElapsedSeconds,
        endedReason: 'Stopped manually.',
      );
      return;
    }
    await _stopCurrentAttempt(
      keepForReview: false,
      statusMessage: 'Attempt stopped before a valid hold was detected.',
    );
    if (mounted) setState(() {});
  }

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
        _notifyLiveChartChanged();
        _refreshLiveMonitorMetrics();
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

  Future<void> _openMaximumHoldThresholdSettings() async {
    final MaximumHoldThresholdSettings? updatedSettings =
        await showModalBottomSheet<MaximumHoldThresholdSettings>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (BuildContext _) =>
              MaximumHoldThresholdSheet(initialSettings: _thresholdSettings),
        );

    if (updatedSettings != null && mounted) {
      setState(() {
        _thresholdSettings = updatedSettings;
        _holdCandidateStartedAt = null;
        _holdCandidateGlitches = 0;
        _holdExitStartedAt = null;
        _statusMessage = _trials.isEmpty
            ? 'Maximum-hold thresholds updated. Start Trial 1 when you are ready.'
            : 'Maximum-hold thresholds updated. New values will apply to the next trial.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum-hold threshold settings updated.'),
        ),
      );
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
    _resetLiveSignalState();
    final DateTime now = DateTime.now();
    _testStartAt = now;
    _restCaptureStartedAt = now;
    _currentAttemptStartedAt = now;
    _holdCandidateStartedAt = null;
    _holdCandidateGlitches = 0;
    _holdExitStartedAt = null;
    _trialStartedAt = null;
    _trialActive = false;
    _isFinalizingMaximumHoldTrial = false;
    _currentTrialElapsedSeconds = 0.0;

    setState(() {
      _isTesting = true;
      _baselineAttemptPhase = BaselineAttemptPhase.restCapture;
      _statusMessage = 'Capturing resting position...';
    });
    _refreshLiveMonitorMetrics(force: true);

    await _persistBaselineState(
      baselineStatus: _trials.isEmpty ? 'in_progress' : 'in_progress',
    );
    await _startSensors();
  }

  Future<void> _finalizeTrialForReview({
    required double elapsedSeconds,
    String? endedReason,
  }) async {
    if (_isFinalizingMaximumHoldTrial || _isMaximumThresholdComplete) return;

    _isFinalizingMaximumHoldTrial = true;
    final int trialNumber = _nextTrialNumber;

    await _recordCompletedBaselineAttempt();
    await _stopCurrentAttempt(
      keepForReview: true,
      statusMessage: endedReason ?? 'Trial $trialNumber measured.',
    );
    _trialStartedAt = null;
    _currentTrialElapsedSeconds = 0.0;
    _pendingTrialNumber = trialNumber;
    _pendingMeasuredDurationSeconds = elapsedSeconds;
    _trialReviewController.text = elapsedSeconds.toStringAsFixed(2);
    _statusMessage =
        '${endedReason ?? 'Trial $trialNumber measured.'} Review and confirm the duration before continuing.';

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
    final int recordIndex = _baselineAttemptRecords.indexWhere(
      (BaselineAttemptRecord item) => item.attemptIndex == confirmedTrialNumber,
    );
    if (recordIndex >= 0) {
      final BaselineAttemptRecord existing =
          _baselineAttemptRecords[recordIndex];
      final BaselineAttemptRecord updatedRecord = BaselineAttemptRecord(
        participantId: existing.participantId,
        displayName: existing.displayName,
        baselineAttemptId: existing.baselineAttemptId,
        attemptIndex: existing.attemptIndex,
        studyDayIndex: existing.studyDayIndex,
        startTime: existing.startTime,
        endTime: existing.endTime,
        entryDeltaThresholdDeg: existing.entryDeltaThresholdDeg,
        entryMagnitudeAtHoldDetected: existing.entryMagnitudeAtHoldDetected,
        holdEntryMethod: existing.holdEntryMethod,
        maxHoldDurationSec: durationSeconds,
        restCenter: existing.restCenter,
        holdTargetCenter: existing.holdTargetCenter,
        holdUpperBound: existing.holdUpperBound,
        holdLowerBound: existing.holdLowerBound,
        effectiveHoldBandHalfWidth: existing.effectiveHoldBandHalfWidth,
        rmsDuringHold: existing.rmsDuringHold,
        varianceDuringHold: existing.varianceDuringHold,
        thresholdSettingsUsed: existing.thresholdSettingsUsed,
        microBreathingWarningCount: existing.microBreathingWarningCount,
        microBreathingRedoRequired: existing.microBreathingRedoRequired,
        microBreathingEventTimesMs: existing.microBreathingEventTimesMs,
        microBreathingWindowSec: existing.microBreathingWindowSec,
        microBreathingRobustPeakToPeakValues:
            existing.microBreathingRobustPeakToPeakValues,
        microBreathingInsideBandRatios: existing.microBreathingInsideBandRatios,
        microBreathingValidTurningPointCounts:
            existing.microBreathingValidTurningPointCounts,
        microBreathingValidPeakCounts: existing.microBreathingValidPeakCounts,
        microBreathingValidTroughCounts:
            existing.microBreathingValidTroughCounts,
        microBreathingDetectionEnabled: existing.microBreathingDetectionEnabled,
        microBreathingDetectionMethod: existing.microBreathingDetectionMethod,
        redoReason: existing.redoReason,
      );
      _baselineAttemptRecords[recordIndex] = updatedRecord;
      await BaselineDataService.saveAttemptRecord(updatedRecord);
    }

    if (_trials.length >= _requiredTrials) {
      final double averageMaximumThresholdSeconds =
          _averageMaximumThresholdSeconds;
      final double targetHoldSeconds = averageMaximumThresholdSeconds * 0.70;
      _isMaximumThresholdComplete = true;
      _isSetupConfirmed = true;
      _statusMessage =
          'Maximum hold duration ready. 3 confirmed trials saved. Review the computed values, adjust if needed, then confirm Page 3.';
      _ratioController.text = '70';
      _syncTargetDurationFromRatio();
      await _persistBaselineState(
        baselineStatus: 'completed',
        baselineMeanSec: averageMaximumThresholdSeconds,
        targetHoldSec: targetHoldSeconds,
        baselineCompletedAt: DateTime.now(),
      );
    } else {
      _statusMessage =
          'Trial $confirmedTrialNumber confirmed. Start Trial ${confirmedTrialNumber + 1} when you are ready.';
      await _persistBaselineState(baselineStatus: 'in_progress');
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
    unawaited(_persistBaselineState(baselineStatus: 'in_progress'));
    setState(() {});
  }

  Future<void> _resetTrials() async {
    await _stopCurrentAttempt(
      keepForReview: false,
      statusMessage:
          'Maximum-hold trials reset. Start Trial 1 when you are ready.',
    );
    _tracker.reset();
    _resetLiveSignalState();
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

    await _persistBaselineState(
      baselineStatus: 'not_started',
      attempts: const <double>[],
      baselineMeanSec: 0.0,
      targetHoldSec: 0.0,
      baselineCompletedAt: null,
    );
    await BaselineDataService.clearAttempts(widget.userInfo.participantId);
    _baselineAttemptRecords.clear();

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _processMaximumThresholdSample() async {
    if (_isMaximumThresholdComplete || _isFinalizingMaximumHoldTrial) return;
    if (_hasPendingTrialReview) return;
    if (!_tracker.hasRecentWindow) return;

    final DateTime now = DateTime.now();
    final double signedAngleDeg = _signedAngleDeg;
    final MaximumHoldThresholdSettings settings = _thresholdSettings;
    if (_restCenterDeg == null) {
      _restCaptureStartedAt ??= now;
      _restSamplesDeg.add(signedAngleDeg);
      _appendLivePoint(now);
      _latestEntryMagnitudeDeg = 0.0;
      _latestSignedEntryDeltaDeg = 0.0;
      _latestEntryVelocityOk = false;
      _latestEntryStabilityOk = false;
      final int restCaptureMs = now
          .difference(_restCaptureStartedAt!)
          .inMilliseconds;
      if (restCaptureMs >= 3000) {
        _restCenterDeg = medianOf(_restSamplesDeg);
        _baselineAttemptPhase = BaselineAttemptPhase.inhaleDeeper;
        _statusMessage = 'Inhale deeply and hold as long as possible.';
      } else {
        _statusMessage = 'Capturing resting position...';
      }
      return;
    }

    final double angleDeltaDeg = signedAngleDeg - _restCenterDeg!;
    final double entryMagnitudeDeg = angleDeltaDeg.abs();
    _rollingAngleDeltaWindow.add(angleDeltaDeg);
    if (_rollingAngleDeltaWindow.length > 100) {
      _rollingAngleDeltaWindow.removeAt(0);
    }
    _appendLivePoint(now);

    final double rollingStdDev = _rollingAngleDeltaWindow.length < 2
        ? 0.0
        : stdDevOf(_rollingAngleDeltaWindow);
    final double rollingVariance = _rollingAngleDeltaWindow.length < 2
        ? 0.0
        : varianceOf(_rollingAngleDeltaWindow);
    final bool flatEnough =
        _tracker.smoothedAngleVelocityDegS.abs() <=
        settings.holdEntryVelocityThresholdDegS;
    final bool signalStableEnough =
        rollingStdDev <= settings.candidateVarianceThresholdDeg;
    final bool candidateReady = flatEnough && signalStableEnough;
    final bool entryThresholdReached =
        entryMagnitudeDeg >= _entryDeltaThresholdDeg;

    _latestSignedEntryDeltaDeg = angleDeltaDeg;
    _latestEntryMagnitudeDeg = entryMagnitudeDeg;
    _latestEntryVelocityOk = flatEnough;
    _latestEntryStabilityOk = signalStableEnough;

    if (_holdTargetCenterDeg == null) {
      if (!entryThresholdReached) {
        _holdCandidateStartedAt = null;
        _holdCandidateGlitches = 0;
        _candidateHoldSamplesDeg.clear();
        _baselineAttemptPhase = BaselineAttemptPhase.inhaleDeeper;
        _statusMessage =
            'Inhale deeper, lower the entry threshold, or set current position as hold target.';
        return;
      }

      _baselineAttemptPhase = BaselineAttemptPhase.waitingForStability;
      _statusMessage = 'Hold position reached. Waiting for stability...';

      if (candidateReady) {
        _holdCandidateStartedAt ??= now;
        _candidateHoldSamplesDeg.add(angleDeltaDeg);
        if (_candidateHoldSamplesDeg.length > 100) {
          _candidateHoldSamplesDeg.removeAt(0);
        }
        _holdCandidateGlitches = 0;
        if (now.difference(_holdCandidateStartedAt!).inMilliseconds >=
            settings.holdStableRequiredMs) {
          await _setCurrentPositionAsHoldTarget(now: now);
        }
        return;
      }

      if (_holdCandidateStartedAt != null) {
        _holdCandidateGlitches += 1;
        if (_holdCandidateGlitches > _holdCandidateGlitchTolerance) {
          _holdCandidateStartedAt = null;
          _holdCandidateGlitches = 0;
          _candidateHoldSamplesDeg.clear();
        }
      }
      return;
    }

    if (_trialActive) {
      _currentTrialElapsedSeconds =
          now.difference(_trialStartedAt!).inMilliseconds / 1000.0;
      _activeHoldDeltaSamples.add(angleDeltaDeg);
      final bool insideBand =
          angleDeltaDeg >= (_holdLowerBoundDeg ?? double.negativeInfinity) &&
          angleDeltaDeg <= (_holdUpperBoundDeg ?? double.infinity);
      final bool rmsOk =
          rollingStdDev <= (_effectiveRmsThresholdDeg ?? double.infinity);
      final bool varianceOk =
          rollingVariance <=
          (_effectiveVarianceThresholdDeg ?? double.infinity);
      final bool stableEnough = rmsOk && varianceOk;

      if (insideBand) {
        _holdExitStartedAt = null;
        _updatePhaseLabel(
          withinRange: stableEnough,
          unstableMovement: !stableEnough,
        );
        final bool warningTriggered = await _evaluateBaselineMicroBreathing(
          now: now,
          angleDeltaDeg: angleDeltaDeg,
          insideBand: true,
        );
        if (_baselineMicroBreathing.redoRequired) {
          return;
        }
        if (warningTriggered) {
          return;
        }
        _statusMessage = stableEnough
            ? 'Within range. Keep holding.'
            : 'Small breathing-like movement detected. Try to keep your hold still.';
        return;
      }

      _baselineMicroBreathing.clearTransientWindow();
      await _warningTone.stopStabilityWarningLoop();
      _updatePhaseLabel(withinRange: false, unstableMovement: false);
      _holdExitStartedAt ??= now;
      _statusMessage = 'Out of range';

      if (now.difference(_holdExitStartedAt!).inMilliseconds <
          _effectiveDropoutGraceMs) {
        return;
      }

      await _finalizeTrialForReview(
        elapsedSeconds: _currentTrialElapsedSeconds,
        endedReason: 'Hold ended after moving out of range.',
      );
      return;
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
      fusionAxis: _fusionAxis,
      invertFusionSign: _invertFusionSign,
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
    unawaited(
      _persistBaselineState(
        baselineStatus: 'completed',
        baselineMeanSec: result.averageMaximumHoldSeconds,
        targetHoldSec: result.targetHoldSeconds,
        baselineCompletedAt:
            _participantProfile?.baselineCompletedAt ?? DateTime.now(),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Baseline maximum-hold settings confirmed.'),
      ),
    );
  }

  Future<void> _goToFullCalibrationPage() async {
    if (!_isSetupConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Confirm the baseline maximum-hold results before moving on.',
          ),
        ),
      );
      return;
    }

    final PredeterminedSetupResult? result = _buildSetupResult();
    if (result == null) return;

    final ParticipantProfile baseProfile =
        await ParticipantService.createParticipantProfile(
          widget.userInfo.participantId,
          widget.userInfo.name,
        );
    await ParticipantService.saveParticipantProfile(
      baseProfile.copyWith(
        displayName: widget.userInfo.name,
        baselineStatus: 'completed',
        maxHoldAttemptsSec: result.trials
            .map((MaximumHoldTrialResult trial) => trial.durationSeconds)
            .toList(),
        maxHoldAttemptsCompleted: result.trials.length,
        baselineMaxHoldMeanSec: result.averageMaximumHoldSeconds,
        targetHoldSec: result.targetHoldSeconds,
        baselineCompletedAt:
            _participantProfile?.baselineCompletedAt ?? DateTime.now(),
        preferredHapticAmplitude: result.hapticAmplitude,
        preferredHapticPitchHz: result.hapticPitchHz,
        preferredFusionAxis: result.fusionAxis,
        preferredInvertFusionSign: result.invertFusionSign,
      ),
    );
    await persistCurrentUserSession(
      userInfo: widget.userInfo,
      fallbackRegisteredAt: baseProfile.studyStartDate,
    );

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CalibrationTimingPage(
          userInfo: widget.userInfo,
          setupResult: result,
        ),
      ),
    );
  }

  void _updateHoldEntrySensitivity(double value, {bool persist = false}) {
    setState(() {
      _entryDeltaThresholdDeg = value.clamp(0.5, 8.0).toDouble();
      _statusMessage = _holdTargetCenterDeg == null
          ? 'Hold entry sensitivity updated.'
          : 'Hold entry sensitivity updated for the next test.';
    });
    if (persist) {
      unawaited(_saveCurrentThresholdSelection());
    }
  }

  void _updateHoldBandHalfWidth(double value, {bool persist = false}) {
    setState(() {
      _holdBandHalfWidthDeg = value.clamp(0.5, 6.0).toDouble();
      _holdBandAdjustedManually = true;
      _statusMessage = _holdTargetCenterDeg == null
          ? 'Hold position band updated. Threshold lines will appear after the hold target is detected.'
          : 'Hold position band updated.';
    });
    if (persist) {
      unawaited(_saveCurrentThresholdSelection());
    }
  }

  void _updateMotionSensitivityValue(double value, {bool persist = false}) {
    setState(() {
      _stabilityMultiplier = value.clamp(0.5, 2.0).toDouble();
      _statusMessage = 'Motion sensitivity updated.';
    });
    if (persist) {
      unawaited(_saveCurrentThresholdSelection());
    }
  }

  void _updateAlertDelayMs(double value, {bool persist = false}) {
    setState(() {
      _dropoutGraceMs = value.round().clamp(100, 1500).toInt();
      _statusMessage = 'Alert delay updated.';
    });
    if (persist) {
      unawaited(_saveCurrentThresholdSelection());
    }
  }

  String _baselineBandTone() {
    if (_holdBandHalfWidthDeg <= 1.5) return 'Strict';
    if (_holdBandHalfWidthDeg >= 3.5) return 'Forgiving';
    return 'Balanced';
  }

  String _motionSensitivityTone() {
    if (_stabilityMultiplier <= 0.8) return 'Strict';
    if (_stabilityMultiplier >= 1.35) return 'Forgiving';
    return 'Balanced';
  }

  String _alertDelayTone() {
    if (_dropoutGraceMs <= 300) return 'Short';
    if (_dropoutGraceMs >= 800) return 'Long';
    return 'Normal';
  }

  Widget _buildSliderAnchors({
    required String left,
    required String center,
    required String right,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              left,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
          Expanded(
            child: Text(
              center,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
          Expanded(
            child: Text(
              right,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  (String, Color) _baselineStatusChip() {
    switch (_baselineAttemptPhase) {
      case BaselineAttemptPhase.restCapture:
        return ('Rest capture', const Color(0xFF2563EB));
      case BaselineAttemptPhase.inhaleAndHold:
      case BaselineAttemptPhase.inhaleDeeper:
        return ('Inhale deeper', const Color(0xFF7C3AED));
      case BaselineAttemptPhase.waitingForStability:
        return ('Waiting for stability', const Color(0xFFB45309));
      case BaselineAttemptPhase.holdDetected:
        return ('Hold Detected', const Color(0xFF0F766E));
      case BaselineAttemptPhase.withinRange:
        return ('Within range', const Color(0xFF15803D));
      case BaselineAttemptPhase.outOfRange:
        return ('Out of range', const Color(0xFFB45309));
      case BaselineAttemptPhase.microBreathingWarning:
        return (
          'Stability warning ${_baselineMicroBreathing.warningCountCurrentSet}/$microBreathingWarningLimit',
          const Color(0xFFD97706),
        );
      case BaselineAttemptPhase.redoRequired:
        return ('Redo required', const Color(0xFFB42318));
      case BaselineAttemptPhase.unstableMovement:
        return ('Unstable movement', const Color(0xFFD97706));
      case BaselineAttemptPhase.holdEnded:
        return ('Hold ended', const Color(0xFFB42318));
      case BaselineAttemptPhase.idle:
        return ('Ready', const Color(0xFF6B7280));
    }
  }

  String _holdEntryTone() {
    if (_entryDeltaThresholdDeg <= 1.5) return 'Sensitive';
    if (_entryDeltaThresholdDeg >= 4.5) return 'Strict';
    return 'Balanced';
  }

  String _entryReasonText() {
    if (_restCenterDeg == null) {
      return 'Capturing resting position...';
    }
    if (_baselineAttemptPhase == BaselineAttemptPhase.redoRequired) {
      return 'Repeated small breathing-like movements were detected. Please redo this set.';
    }
    if (_baselineAttemptPhase == BaselineAttemptPhase.microBreathingWarning) {
      return 'Small breathing-like movement detected. Try to keep your hold still.';
    }
    if (_holdTargetCenterDeg != null && _trialActive) {
      return _statusMessage;
    }
    if (_holdTargetCenterDeg != null) {
      return _holdEntryMethod == 'manual'
          ? 'Hold target was set manually.'
          : 'Hold target was detected automatically.';
    }
    if (_latestEntryMagnitudeDeg < _entryDeltaThresholdDeg) {
      return 'Inhale deeper, lower the entry threshold, or set current position as hold target.';
    }
    if (!_latestEntryVelocityOk) {
      return 'Hold position reached, but the signal is still moving too quickly.';
    }
    if (!_latestEntryStabilityOk) {
      return 'Hold position reached, but the signal is still settling.';
    }
    return 'Hold position reached. Waiting for stability...';
  }

  (String, Color) _baselineStatusDisplayChip() {
    final (_, Color color) = _baselineStatusChip();
    switch (_baselineAttemptPhase) {
      case BaselineAttemptPhase.restCapture:
        return ('Rest', color);
      case BaselineAttemptPhase.inhaleAndHold:
      case BaselineAttemptPhase.inhaleDeeper:
        return ('Inhale', color);
      case BaselineAttemptPhase.waitingForStability:
        return ('Waiting', color);
      case BaselineAttemptPhase.holdDetected:
        return ('Locked', color);
      case BaselineAttemptPhase.withinRange:
        return ('Within', color);
      case BaselineAttemptPhase.outOfRange:
        return ('Out', color);
      case BaselineAttemptPhase.microBreathingWarning:
        return (
          'Warn ${_baselineMicroBreathing.warningCountCurrentSet}/3',
          color,
        );
      case BaselineAttemptPhase.redoRequired:
        return ('Redo', color);
      case BaselineAttemptPhase.unstableMovement:
        return ('Unstable', color);
      case BaselineAttemptPhase.holdEnded:
        return ('Ended', color);
      case BaselineAttemptPhase.idle:
        return ('Ready', color);
    }
  }

  String _liveStabilitySummary() {
    if (_baselineAttemptPhase == BaselineAttemptPhase.redoRequired) {
      return 'Redo';
    }
    if (_baselineAttemptPhase == BaselineAttemptPhase.microBreathingWarning) {
      return 'Warn';
    }
    if (_holdTargetCenterDeg != null) return 'Locked';
    if (_latestEntryMagnitudeDeg < _entryDeltaThresholdDeg) return 'Inhale';
    if (_latestEntryVelocityOk && _latestEntryStabilityOk) return 'Ready';
    return 'Waiting';
  }

  Widget _buildLiveMetricCard({
    required String label,
    required String value,
    String? subtitle,
  }) {
    return SizedBox(
      height: 104,
      child: Container(
        padding: const EdgeInsets.all(12),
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 92,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const Spacer(),
            if (subtitle != null)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black45),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveMonitorSummaryTile({
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactLiveSummaryGrid() {
    return SizedBox(
      height: 92,
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _buildLiveMonitorSummaryTile(
                    label: 'Target',
                    value:
                        '${_holdTargetCenterDeg?.toStringAsFixed(1) ?? '--'}°',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildLiveMonitorSummaryTile(
                    label: 'Upper',
                    value: '${_holdUpperBoundDeg?.toStringAsFixed(1) ?? '--'}°',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _buildLiveMonitorSummaryTile(
                    label: 'Lower',
                    value: '${_holdLowerBoundDeg?.toStringAsFixed(1) ?? '--'}°',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildLiveMonitorSummaryTile(
                    label: 'Band',
                    value: '±${_holdBandHalfWidthDeg.toStringAsFixed(1)}°',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBaselineSliderCard({
    required String label,
    required String description,
    required String headlineValue,
    String? detailText,
    required Widget slider,
    Widget? footer,
  }) {
    return Container(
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
            label,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(color: Colors.black54, height: 1.35),
          ),
          const SizedBox(height: 12),
          Text(
            headlineValue,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          if (detailText != null) ...[
            const SizedBox(height: 4),
            Text(
              detailText,
              style: const TextStyle(color: Colors.black54, height: 1.35),
            ),
          ],
          const SizedBox(height: 10),
          slider,
          if (footer != null) ...[const SizedBox(height: 8), footer],
        ],
      ),
    );
  }

  Widget _buildLiveSignalChart() {
    const double chartHeight = 240;
    if (_liveSignalSpots.isEmpty) {
      return Container(
        height: chartHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFD9E3F0)),
        ),
        child: const Text(
          'Live signal will appear when the test starts.',
          style: TextStyle(color: Colors.black54, fontWeight: FontWeight.w600),
        ),
      );
    }

    final double minX = _liveSignalSpots.first.x;
    final double maxX = _liveSignalSpots.last.x <= minX
        ? minX + 1.0
        : _liveSignalSpots.last.x;
    final List<double> yValues = _liveSignalSpots
        .map((FlSpot spot) => spot.y)
        .toList();
    if (_holdTargetCenterDeg == null && _restCenterDeg != null) {
      yValues.add(_entryDeltaThresholdDeg);
      yValues.add(-_entryDeltaThresholdDeg);
    }
    if (_holdUpperBoundDeg != null) yValues.add(_holdUpperBoundDeg!);
    if (_holdLowerBoundDeg != null) yValues.add(_holdLowerBoundDeg!);
    if (_holdTargetCenterDeg != null) yValues.add(_holdTargetCenterDeg!);
    final double minY = (yValues.reduce(min) - 1.5);
    final double maxY = (yValues.reduce(max) + 1.5);

    return Container(
      height: chartHeight,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          clipData: const FlClipData.all(),
          gridData: const FlGridData(show: true),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              axisNameWidget: const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Angle change from rest (deg)'),
              ),
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (double value, TitleMeta meta) => Text(
                  value.toStringAsFixed(0),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              axisNameWidget: const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Time (s)'),
              ),
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: max(1, ((maxX - minX) / 5).ceil()).toDouble(),
                getTitlesWidget: (double value, TitleMeta meta) => Text(
                  value.toStringAsFixed(0),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (_holdTargetCenterDeg == null && _restCenterDeg != null)
                HorizontalLine(
                  y: _entryDeltaThresholdDeg,
                  strokeWidth: 1.3,
                  color: const Color(0xFF7C3AED),
                  dashArray: const [6, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topRight,
                    style: const TextStyle(
                      color: Color(0xFF7C3AED),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    labelResolver: (_) => '+Entry',
                  ),
                ),
              if (_holdTargetCenterDeg == null && _restCenterDeg != null)
                HorizontalLine(
                  y: -_entryDeltaThresholdDeg,
                  strokeWidth: 1.3,
                  color: const Color(0xFF7C3AED),
                  dashArray: const [6, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.bottomRight,
                    style: const TextStyle(
                      color: Color(0xFF7C3AED),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    labelResolver: (_) => '-Entry',
                  ),
                ),
              if (_holdTargetCenterDeg != null)
                HorizontalLine(
                  y: _holdTargetCenterDeg!,
                  strokeWidth: 1.5,
                  color: const Color(0xFF1D4ED8),
                  dashArray: const [6, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topRight,
                    labelResolver: (_) => 'Target',
                  ),
                ),
              if (_holdUpperBoundDeg != null)
                HorizontalLine(
                  y: _holdUpperBoundDeg!,
                  strokeWidth: 1.6,
                  color: const Color(0xFF15803D),
                  dashArray: const [4, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topRight,
                    padding: const EdgeInsets.only(right: 4),
                    style: const TextStyle(
                      color: Color(0xFF15803D),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    labelResolver: (_) => 'Upper',
                  ),
                ),
              if (_holdLowerBoundDeg != null)
                HorizontalLine(
                  y: _holdLowerBoundDeg!,
                  strokeWidth: 1.6,
                  color: const Color(0xFF15803D),
                  dashArray: const [4, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.bottomRight,
                    padding: const EdgeInsets.only(right: 4),
                    style: const TextStyle(
                      color: Color(0xFF15803D),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                    labelResolver: (_) => 'Lower',
                  ),
                ),
            ],
          ),
          rangeAnnotations: RangeAnnotations(
            horizontalRangeAnnotations: [
              if (_holdUpperBoundDeg != null && _holdLowerBoundDeg != null)
                HorizontalRangeAnnotation(
                  y1: _holdLowerBoundDeg!,
                  y2: _holdUpperBoundDeg!,
                  color: const Color(0xFFDCFCE7).withValues(alpha: 0.45),
                ),
            ],
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (List<LineBarSpot> touchedSpots) {
                return touchedSpots.map((LineBarSpot spot) {
                  return LineTooltipItem(
                    '${spot.x.toStringAsFixed(1)} s\n${spot.y.toStringAsFixed(2)}°',
                    const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              isCurved: false,
              spots: _liveSignalSpots,
              color: const Color(0xFF0F766E),
              barWidth: 2.2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: false),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingBaselineState) {
      return GuidedPageScaffold(
        appBarTitle: 'Page 2: Baseline Maximum Hold',
        stepLabel: 'Step 2 of 6',
        title: 'Baseline Maximum-Hold Assessment',
        subtitle: 'Loading this participant’s saved baseline progress...',
        userInfo: widget.userInfo,
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    final int activeTrialNumber = (_trials.length + (_trialActive ? 1 : 0) + 1)
        .clamp(1, _requiredTrials);
    final String targetValue = _targetDurationController.text.isEmpty
        ? '--'
        : '${_targetDurationController.text} s';
    final int completedAttempts = _trials.length;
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

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, void _) async {
        if (didPop) return;
        final bool shouldLeave = await _handleLeavePage();
        if (shouldLeave && mounted) {
          Navigator.of(this.context).pop();
        }
      },
      child: GuidedPageScaffold(
        appBarTitle: 'Page 2: Baseline Maximum Hold',
        stepLabel: 'Step 2 of 6',
        title: 'Baseline Maximum-Hold Assessment',
        subtitle:
            'Run the one-time 3-trial maximum-hold assessment first. The average duration becomes the reusable baseline maximum hold time for future training sessions.',
        userInfo: widget.userInfo,
        children: [
          SectionPanel(
            title: 'Instruction Card',
            subtitle:
                'This page first captures your resting position, then tracks your maximum breath hold using participant-specific thresholds.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('1. Tap "Start Test".'),
                SizedBox(height: 8),
                Text('2. Relax normally during the 3-second rest capture.'),
                SizedBox(height: 8),
                Text(
                  '3. When prompted, inhale deeply and hold as long as possible.',
                ),
                SizedBox(height: 8),
                Text(
                  '4. The chart and threshold bounds will update live during the attempt.',
                ),
                SizedBox(height: 8),
                Text(
                  '5. If hold is not detected automatically, tap "Set Current as Hold Target".',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Baseline Detection Setup',
            subtitle:
                'Use the three simple controls below to tune how the app detects hold entry and monitors your breath-hold position.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Adjust Baseline Thresholds',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                _buildBaselineSliderCard(
                  label: 'Hold Entry Threshold',
                  description:
                      'Controls how much inhale movement is needed before the app detects a hold.',
                  headlineValue:
                      '${_holdEntryTone()} • ≥${_entryDeltaThresholdDeg.toStringAsFixed(1)}°',
                  detailText:
                      'Required inhale change: ≥ ${_entryDeltaThresholdDeg.toStringAsFixed(1)}° • Current inhale change: ${_latestEntryMagnitudeDeg.toStringAsFixed(1)}°',
                  slider: Slider(
                    value: _entryDeltaThresholdDeg,
                    min: 0.5,
                    max: 8.0,
                    divisions: 75,
                    label: '≥${_entryDeltaThresholdDeg.toStringAsFixed(1)}°',
                    onChanged: _updateHoldEntrySensitivity,
                    onChangeEnd: (double value) =>
                        _updateHoldEntrySensitivity(value, persist: true),
                  ),
                  footer: _buildSliderAnchors(
                    left: 'Sensitive',
                    center: 'Balanced',
                    right: 'Strict',
                  ),
                ),
                const SizedBox(height: 12),
                _buildBaselineSliderCard(
                  label: 'Hold Position Band',
                  description:
                      'Adjust how tightly your hold position must stay near the target.',
                  headlineValue:
                      '${_baselineBandTone()} • ±${_holdBandHalfWidthDeg.toStringAsFixed(1)}°',
                  detailText: _holdTargetCenterDeg == null
                      ? 'Threshold lines will appear after the hold target is detected.'
                      : 'Upper: ${_holdUpperBoundDeg!.toStringAsFixed(1)}° • Lower: ${_holdLowerBoundDeg!.toStringAsFixed(1)}°',
                  slider: Slider(
                    value: _holdBandHalfWidthDeg,
                    min: 0.5,
                    max: 6.0,
                    divisions: 55,
                    label: '±${_holdBandHalfWidthDeg.toStringAsFixed(1)}°',
                    onChanged: _updateHoldBandHalfWidth,
                    onChangeEnd: (double value) =>
                        _updateHoldBandHalfWidth(value, persist: true),
                  ),
                  footer: _buildSliderAnchors(
                    left: 'Strict',
                    center: 'Balanced',
                    right: 'Forgiving',
                  ),
                ),
                const SizedBox(height: 12),
                _buildBaselineSliderCard(
                  label: 'Motion Sensitivity',
                  description:
                      'Adjust how much movement is allowed while holding.',
                  headlineValue:
                      '${_motionSensitivityTone()} • ${_stabilityMultiplier.toStringAsFixed(2)}x',
                  detailText:
                      'RMS threshold: ${_effectiveRmsThresholdDeg?.toStringAsFixed(3) ?? '--'}° • Variance threshold: ${_effectiveVarianceThresholdDeg?.toStringAsFixed(3) ?? '--'} deg²',
                  slider: Slider(
                    value: _stabilityMultiplier,
                    min: 0.5,
                    max: 2.0,
                    divisions: 30,
                    label: _stabilityMultiplier.toStringAsFixed(2),
                    onChanged: _updateMotionSensitivityValue,
                    onChangeEnd: (double value) =>
                        _updateMotionSensitivityValue(value, persist: true),
                  ),
                  footer: _buildSliderAnchors(
                    left: 'Strict',
                    center: 'Balanced',
                    right: 'Forgiving',
                  ),
                ),
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  title: const Text(
                    'Advanced Settings',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Technical baseline detector parameters for research or troubleshooting.',
                  ),
                  onExpansionChanged: (bool expanded) {
                    setState(() => _showAdvancedBaselineSettings = expanded);
                  },
                  initiallyExpanded: _showAdvancedBaselineSettings,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFD9E3F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Alert Delay',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Controls how quickly the app warns you after moving out of range. Current response: ${_alertDelayTone()}.',
                            style: const TextStyle(
                              color: Colors.black54,
                              height: 1.35,
                            ),
                          ),
                          Slider(
                            value: _dropoutGraceMs.toDouble(),
                            min: 100,
                            max: 1500,
                            divisions: 28,
                            label: '$_dropoutGraceMs ms',
                            onChanged: _updateAlertDelayMs,
                            onChangeEnd: (double value) =>
                                _updateAlertDelayMs(value, persist: true),
                          ),
                          Text(
                            'Alert delay: $_dropoutGraceMs ms',
                            style: const TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Fusion axis: $_fusionAxis • Invert sign: ${_invertFusionSign ? 'Yes' : 'No'}',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Entry velocity <= ${_thresholdSettings.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s • candidate variance <= ${_thresholdSettings.candidateVarianceThresholdDeg.toStringAsFixed(2)}°',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Directional exit: ${_thresholdSettings.directionalExitDeltaDeg.toStringAsFixed(1)}° at ${_thresholdSettings.directionalExitVelocityThresholdDegS.toStringAsFixed(2)}°/s',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _fusionAxis,
                            decoration: const InputDecoration(
                              labelText: 'Fusion axis',
                            ),
                            items: const [
                              DropdownMenuItem(value: 'X', child: Text('X')),
                              DropdownMenuItem(value: 'Y', child: Text('Y')),
                              DropdownMenuItem(value: 'Z', child: Text('Z')),
                            ],
                            onChanged:
                                _isTesting ||
                                    _trials.isNotEmpty ||
                                    _hasPendingTrialReview
                                ? null
                                : (String? value) {
                                    if (value == null) return;
                                    setState(() => _fusionAxis = value);
                                  },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Invert sign'),
                            value: _invertFusionSign,
                            onChanged:
                                _isTesting ||
                                    _trials.isNotEmpty ||
                                    _hasPendingTrialReview
                                ? null
                                : (bool value) {
                                    setState(() => _invertFusionSign = value);
                                  },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _isTesting || _hasPendingTrialReview
                          ? null
                          : _openMaximumHoldThresholdSettings,
                      icon: const Icon(Icons.tune),
                      label: const Text('Open Advanced Thresholds'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Live Signal Monitor',
            subtitle:
                'The chart streams angle change from rest during each maximum breath-hold attempt and overlays the hold target band when available.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      Builder(
                        builder: (BuildContext context) {
                          final (String label, Color color) =
                              _baselineStatusDisplayChip();
                          return SizedBox(
                            width: 112,
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.30),
                                ),
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _restCenterDeg == null
                                  ? 'Rest center will be captured at the start of the test.'
                                  : 'Rest ${_restCenterDeg!.toStringAsFixed(1)}° • Target ${_holdTargetCenterDeg?.toStringAsFixed(1) ?? '--'}°',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.black54),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildLiveMetricCard(
                        label: 'Current',
                        value:
                            '${_latestEntryMagnitudeDeg.toStringAsFixed(1)}°',
                        subtitle:
                            'Signed ${_latestSignedEntryDeltaDeg.toStringAsFixed(1)}°',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildLiveMetricCard(
                        label: 'Required',
                        value:
                            '≥ ${_entryDeltaThresholdDeg.toStringAsFixed(1)}°',
                        subtitle: 'Entry threshold',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildLiveMetricCard(
                        label: 'Stability',
                        value: _liveStabilitySummary(),
                        subtitle: _holdTargetCenterDeg != null
                            ? 'Target locked'
                            : _latestEntryVelocityOk
                            ? (_latestEntryStabilityOk
                                  ? 'Stable signal'
                                  : 'Signal settling')
                            : 'Velocity too fast',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<int>(
                  valueListenable: _liveChartRevision,
                  builder: (BuildContext context, int _, Widget? child) {
                    return _buildLiveSignalChart();
                  },
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _holdTargetCenterDeg != null ? 1.0 : _entryProgress,
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(999),
                  backgroundColor: const Color(0xFFE2E8F0),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _holdTargetCenterDeg != null
                        ? const Color(0xFF0F766E)
                        : const Color(0xFF2563EB),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: Text(
                    _holdTargetCenterDeg == null &&
                            _latestEntryMagnitudeDeg >= _entryDeltaThresholdDeg
                        ? '${_entryReasonText()} Stable window ${min(_entryStableProgressMs, _thresholdSettings.holdStableRequiredMs)} / ${_thresholdSettings.holdStableRequiredMs} ms'
                        : _entryReasonText(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.black87,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                Text(
                  'Stability warnings: ${_baselineMicroBreathing.warningCountCurrentSet} / $microBreathingWarningLimit',
                  style: TextStyle(
                    color: Colors.black.withValues(alpha: 0.62),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                _buildCompactLiveSummaryGrid(),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: (!_isTesting || _restCenterDeg == null)
                      ? null
                      : () => _setCurrentPositionAsHoldTarget(manual: true),
                  icon: const Icon(Icons.gps_fixed),
                  label: const Text('Set Current as Hold Target'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Maximum Breath-Hold Attempts',
            subtitle:
                'Each attempt begins with a 3-second rest capture, then starts the live hold monitor and duration timer.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFD9E3F0)),
                  ),
                  child: Text(
                    _isMaximumThresholdComplete
                        ? 'Attempt progress: 3 of $_requiredTrials completed'
                        : 'Attempt progress: $completedAttempts of $_requiredTrials completed',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _statusMessage,
                  style: const TextStyle(fontSize: 15, color: Colors.black87),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: MetricTile(
                        label: 'Live delta',
                        value: _isTesting || _trialActive
                            ? '${_currentAngleDeltaDeg.toStringAsFixed(1)}°'
                            : 'Paused',
                        subtitle: _isTesting || _trialActive
                            ? 'Elapsed ${_testStartAt == null ? '--' : (_liveSignalSpots.isEmpty ? '0.0 s' : '${_liveSignalSpots.last.x.toStringAsFixed(1)} s')}'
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
                if (_trialActive &&
                    _holdTargetCenterDeg != null &&
                    _holdLowerBoundDeg != null &&
                    _holdUpperBoundDeg != null)
                  Text(
                    'Active hold band: ${_holdLowerBoundDeg!.toStringAsFixed(1)}° to ${_holdUpperBoundDeg!.toStringAsFixed(1)}° • RMS ${_effectiveRmsThresholdDeg?.toStringAsFixed(2) ?? '--'}° • variance ${_effectiveVarianceThresholdDeg?.toStringAsFixed(2) ?? '--'}°',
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
                        onPressed: _hasPendingTrialReview
                            ? null
                            : (_isTesting || _trialActive)
                            ? _manuallyStopAttempt
                            : _startTest,
                        child: Text(
                          _isTesting || _trialActive
                              ? 'Stop Test'
                              : 'Start Test',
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
            title: 'Completed Attempts Summary',
            subtitle:
                'The average of the 3 confirmed durations becomes the user’s maximum hold duration.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...List<Widget>.generate(_requiredTrials, (int index) {
                  final BaselineAttemptRecord? record =
                      index < _baselineAttemptRecords.length
                      ? _baselineAttemptRecords[index]
                      : null;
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Attempt ${index + 1}'),
                              const SizedBox(height: 4),
                              Text(
                                record == null
                                    ? 'RMS -- • Variance --'
                                    : 'RMS ${record.rmsDuringHold.toStringAsFixed(2)}° • Variance ${record.varianceDuringHold.toStringAsFixed(2)} deg²',
                                style: const TextStyle(color: Colors.black54),
                              ),
                              if (record != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Band ±${record.thresholdSettingsUsed.holdBandHalfWidthDeg.toStringAsFixed(1)}° • Alert ${record.thresholdSettingsUsed.alertDelayValueMs} ms',
                                  style: const TextStyle(
                                    color: Colors.black45,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Entry ${record.holdEntryMethod} • Detected at ${record.entryMagnitudeAtHoldDetected.toStringAsFixed(1)}° (threshold ${record.entryDeltaThresholdDeg.toStringAsFixed(1)}°)',
                                  style: const TextStyle(
                                    color: Colors.black45,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Stability warnings ${record.microBreathingWarningCount}/$microBreathingWarningLimit${record.redoReason.isEmpty ? '' : ' • ${record.redoReason}'}',
                                  style: const TextStyle(
                                    color: Colors.black45,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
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
                'The target defaults to 70% of the averaged maximum hold duration. You can manually adjust these reusable practice settings before moving into full calibration.',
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
                        'Default is 70% of the averaged baseline maximum hold duration',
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
                        ? 'Baseline Results Confirmed'
                        : 'Confirm Baseline Results',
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
                ? _goToFullCalibrationPage
                : null,
            child: const Text('Go to Page 3: Full Calibration'),
          ),
        ],
      ),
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
  late final TextEditingController _directionalExitDeltaController;
  late final TextEditingController _directionalExitVelocityController;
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
    _directionalExitDeltaController = TextEditingController(
      text: baseline.directionalExitDeltaDeg.toStringAsFixed(2),
    );
    _directionalExitVelocityController = TextEditingController(
      text: baseline.directionalExitVelocityThresholdDegS.toStringAsFixed(2),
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
    _directionalExitDeltaController.dispose();
    _directionalExitVelocityController.dispose();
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
    _directionalExitDeltaController.text = defaults.directionalExitDeltaDeg
        .toStringAsFixed(2);
    _directionalExitVelocityController.text = defaults
        .directionalExitVelocityThresholdDegS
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
            directionalExitDeltaDeg: _parsePositiveDouble(
              _directionalExitDeltaController.text,
              'Directional exit delta',
            ),
            directionalExitVelocityThresholdDegS: _parsePositiveDouble(
              _directionalExitVelocityController.text,
              'Directional exit velocity threshold',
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
              controller: _directionalExitDeltaController,
              label: 'Directional exit delta (deg)',
              helper:
                  'How far the live angle can drift away from the hold center before exhale-like departure starts ending the trial.',
            ),
            _SheetNumberField(
              controller: _directionalExitVelocityController,
              label: 'Directional exit velocity (deg/s)',
              helper:
                  'How strong the away-from-hold motion must be before the trial ends early.',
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
  const CalibrationTimingPage({
    super.key,
    required this.userInfo,
    required this.setupResult,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;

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
  final List<double> _currentInhaleSamplesDeg = [];
  final List<double> _currentHoldSamplesDeg = [];
  final List<double> _currentExhaleSamplesDeg = [];
  final List<TrialHoldStats> _trialResults = [];
  final List<double> _trialRestCenters = [];
  HoldCalibrationResult? _calibrationResult;
  FullCalibrationProfile? _savedCalibrationProfile;

  @override
  void initState() {
    super.initState();
    _fusionAxis = widget.setupResult.fusionAxis;
    _invertFusionSign = widget.setupResult.invertFusionSign;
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
    _currentInhaleSamplesDeg.clear();
    _currentHoldSamplesDeg.clear();
    _currentExhaleSamplesDeg.clear();
    _trialResults.clear();
    _trialRestCenters.clear();
    _calibrationResult = null;
    _savedCalibrationProfile = null;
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

  List<double> _extractRestReferenceSamples({
    required List<double> inhaleSamples,
    required List<double> exhaleSamples,
  }) {
    final int inhaleCount = max(5, inhaleSamples.length ~/ 4);
    final int exhaleCount = max(5, exhaleSamples.length ~/ 3);
    final List<double> samples = <double>[];
    samples.addAll(inhaleSamples.take(inhaleCount));
    if (exhaleSamples.length <= exhaleCount) {
      samples.addAll(exhaleSamples);
    } else {
      samples.addAll(exhaleSamples.sublist(exhaleSamples.length - exhaleCount));
    }
    return samples;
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

    switch (_stage) {
      case CalibrationStage.inhale:
        _currentInhaleSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.hold:
        _currentHoldSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.exhale:
        _currentExhaleSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.idle:
      case CalibrationStage.complete:
        break;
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
        _currentExhaleSamplesDeg.clear();
        unawaited(_announceCalibrationStage(_stage));
        return;
      case CalibrationStage.exhale:
        final List<double> restReferenceSamples = _extractRestReferenceSamples(
          inhaleSamples: _currentInhaleSamplesDeg,
          exhaleSamples: _currentExhaleSamplesDeg,
        );
        if (restReferenceSamples.length < 5) {
          await _stopCalibrationWithMessage(
            'Trial $_currentTrial did not collect enough resting data.',
          );
          return;
        }
        _trialRestCenters.add(meanOf(restReferenceSamples));
        if (_currentTrial >= _requiredTrials) {
          await _finishCalibration();
        } else {
          _currentTrial += 1;
          _stage = CalibrationStage.inhale;
          _stageStartedAt = now;
          _stageSecondsRemaining = _inhaleSeconds;
          _currentInhaleSamplesDeg.clear();
          _currentHoldSamplesDeg.clear();
          _currentExhaleSamplesDeg.clear();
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
    if (_trialResults.length != _requiredTrials ||
        _trialRestCenters.length != _requiredTrials) {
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
    final double averageRestCenter = meanOf(_trialRestCenters);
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
      _savedCalibrationProfile = buildFullCalibrationProfile(
        userInfo: widget.userInfo,
        setupResult: widget.setupResult,
        calibrationResult: _calibrationResult!,
        fullCalibrationRestCenter: averageRestCenter,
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
        title: 'Review Hold Settings',
        subtitle:
            'Review the personalized hold settings before moving forward. Most users only need the three simple controls.',
        applyLabel: 'Use These Hold Settings',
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

  Future<void> _completeInitialSetup() async {
    if (_calibrationResult == null ||
        !_isBenchmarkConfirmed ||
        _savedCalibrationProfile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Review and confirm the full calibration thresholds before starting practice.',
          ),
        ),
      );
      return;
    }

    final FullCalibrationProfile profile = _savedCalibrationProfile!;
    await CalibrationProfileStore.saveProfile(profile);
    await persistCurrentUserSession(
      userInfo: widget.userInfo,
      fallbackRegisteredAt: profile.createdAt,
    );
    final PersistedUserSession? persistedSession =
        await CurrentUserStore.loadCurrentUser();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: widget.userInfo,
          registeredAt: persistedSession?.registeredAt ?? profile.createdAt,
        ),
      ),
      (Route<dynamic> route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final RecorderSensitivitySettings? sensitivity =
        _estimatedSensitivitySettings;

    return GuidedPageScaffold(
      appBarTitle: 'Page 3: Full Calibration',
      stepLabel: 'Step 3 of 6',
      title: 'Build The Reusable Full Calibration Profile',
      subtitle:
          'Run 2 to 3 inhale-hold-exhale trials to estimate the participant-specific rest-to-hold motion pattern and the reusable hold stability model that later sessions can align to quickly.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Page 2 Baseline Summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Baseline maximum hold: ${formatSeconds(widget.setupResult.averageMaximumHoldSeconds)}',
              ),
              const SizedBox(height: 6),
              Text(
                'Practice target: ${formatSeconds(widget.setupResult.targetHoldSeconds)}'
                ' (${(widget.setupResult.targetHoldRatio * 100).toStringAsFixed(1)}%)',
              ),
              const SizedBox(height: 6),
              Text(
                'Reusable haptics: amplitude ${widget.setupResult.hapticAmplitude}, pitch ${widget.setupResult.hapticPitchHz.toStringAsFixed(1)} Hz',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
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
            title: 'Estimated Reusable Full Calibration Profile',
            subtitle:
                'These automatically estimated values will be saved as the reusable full calibration profile and reused by later quick alignment sessions.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_trialRestCenters.isNotEmpty) ...[
                  Text(
                    'Rest center: ${meanOf(_trialRestCenters).toStringAsFixed(1)}°',
                  ),
                  const SizedBox(height: 6),
                ],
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
                              ? 'Full Calibration Confirmed'
                              : 'Confirm Full Calibration',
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
          onPressed: _isBenchmarkConfirmed ? _completeInitialSetup : null,
          child: const Text('Save Profile and Continue to Alignment'),
        ),
      ],
    );
  }
}

class SessionAlignmentPage extends StatefulWidget {
  const SessionAlignmentPage({
    super.key,
    required this.userInfo,
    required this.calibrationProfile,
  });

  final UserRegistration userInfo;
  final FullCalibrationProfile calibrationProfile;

  @override
  State<SessionAlignmentPage> createState() => _SessionAlignmentPageState();
}

class _SessionAlignmentPageState extends State<SessionAlignmentPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final TextEditingController _restSecondsController = TextEditingController(
    text: '4',
  );
  final TextEditingController _anchorSecondsController = TextEditingController(
    text: '6',
  );

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSub;

  late final PredeterminedSetupResult _setupResult;
  late final HoldCalibrationResult _calibrationTemplate;
  late final AlignmentValidationSettings _validationSettings;
  late final String _sessionId;

  bool _collectAnchorHold = false;
  bool _isRunning = false;
  bool _requiresFullRecalibration = false;
  SessionAlignmentStage _stage = SessionAlignmentStage.idle;
  int _stageSecondsRemaining = 0;
  int _failedAlignmentAttempts = 0;
  int _restSeconds = 4;
  int _anchorSeconds = 6;
  int? _trainingIndex;
  DayTrainingRecord? _dayRecord;
  DateTime? _stageStartedAt;
  SessionAlignmentProfile? _alignmentProfile;
  HoldCalibrationResult? _sessionCalibrationResult;
  final List<double> _restSamplesDeg = <double>[];
  final List<double> _anchorSamplesDeg = <double>[];
  String _statusMessage = 'Checking phone placement and posture...';

  @override
  void initState() {
    super.initState();
    _setupResult = buildSetupResultFromProfile(widget.calibrationProfile);
    _calibrationTemplate = buildCalibrationTemplateFromProfile(
      widget.calibrationProfile,
    );
    _validationSettings = AlignmentValidationSettings.defaultsFor(
      widget.calibrationProfile,
    );
    _sessionId = 'sess_${DateTime.now().millisecondsSinceEpoch}';
    unawaited(_prepareTrainingIndex());
  }

  @override
  void dispose() {
    _restSecondsController.dispose();
    _anchorSecondsController.dispose();
    unawaited(_stopSensors());
    super.dispose();
  }

  double get _signedAngleDeg =>
      _tracker.signedAngleDeg(widget.calibrationProfile.invertFusionSign);

  Future<void> _prepareTrainingIndex() async {
    final DayTrainingRecord dayRecord =
        await DayTrainingService.getOrCreateTodayRecord(
          widget.userInfo.participantId,
        );
    final int trainingIndex = await DayTrainingService.getNextTrainingIndex(
      widget.userInfo.participantId,
      dayRecord.studyDayIndex,
    );
    if (!mounted) return;
    setState(() {
      _dayRecord = dayRecord;
      _trainingIndex = trainingIndex;
    });
  }

  int _parsePositiveInt(TextEditingController controller, String label) {
    final int? parsed = int.tryParse(controller.text.trim());
    if (parsed == null || parsed <= 0) {
      throw FormatException('$label must be a positive whole number.');
    }
    return parsed;
  }

  Future<void> _startSensors() async {
    await _stopSensors();
    _accelerometerSub = accelerometerEventStream(samplingPeriod: _samplePeriod)
        .listen(
          _tracker.updateAccelerometer,
          onError: (Object error) =>
              debugPrint('Alignment accelerometer error: $error'),
          cancelOnError: true,
        );
    _gyroscopeSub = gyroscopeEventStream(samplingPeriod: _samplePeriod).listen(
      (GyroscopeEvent event) async {
        if (!_isRunning) return;

        _tracker.updateGyroscope(
          event: event,
          fusionAxis: widget.calibrationProfile.fusionAxis,
          invertSign: widget.calibrationProfile.invertFusionSign,
        );
        await _advanceAlignment();

        if (mounted) {
          setState(() {});
        }
      },
      onError: (Object error) =>
          debugPrint('Alignment gyroscope error: $error'),
      cancelOnError: true,
    );
  }

  Future<void> _stopSensors() async {
    await _accelerometerSub?.cancel();
    await _gyroscopeSub?.cancel();
    _accelerometerSub = null;
    _gyroscopeSub = null;
  }

  Future<void> _startAlignment() async {
    try {
      _restSeconds = _parsePositiveInt(_restSecondsController, 'Rest window');
      _anchorSeconds = _parsePositiveInt(
        _anchorSecondsController,
        'Short hold check window',
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    if (_trainingIndex == null) {
      await _prepareTrainingIndex();
      if (!mounted) return;
      if (_trainingIndex == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Training index is still loading. Please try again.'),
          ),
        );
        return;
      }
    }

    _tracker.reset();
    _restSamplesDeg.clear();
    _anchorSamplesDeg.clear();

    setState(() {
      _alignmentProfile = null;
      _sessionCalibrationResult = null;
      _requiresFullRecalibration = false;
      _isRunning = true;
      _stage = SessionAlignmentStage.rest;
      _stageStartedAt = DateTime.now();
      _stageSecondsRemaining = _restSeconds;
      _statusMessage = 'Checking phone placement and posture...';
    });

    await _startSensors();
  }

  Future<void> _advanceAlignment() async {
    if (!_isRunning || _stageStartedAt == null) return;

    final DateTime now = DateTime.now();
    final int stageDuration = switch (_stage) {
      SessionAlignmentStage.rest => _restSeconds,
      SessionAlignmentStage.anchorHold => _anchorSeconds,
      SessionAlignmentStage.evaluating => 0,
      SessionAlignmentStage.complete => 0,
      SessionAlignmentStage.idle => 0,
    };

    switch (_stage) {
      case SessionAlignmentStage.rest:
        _restSamplesDeg.add(_signedAngleDeg);
        break;
      case SessionAlignmentStage.anchorHold:
        _anchorSamplesDeg.add(_signedAngleDeg);
        break;
      case SessionAlignmentStage.evaluating:
      case SessionAlignmentStage.complete:
      case SessionAlignmentStage.idle:
        break;
    }

    final double elapsedSeconds =
        now.difference(_stageStartedAt!).inMilliseconds / 1000.0;
    _stageSecondsRemaining = max(0, stageDuration - elapsedSeconds.ceil());
    if (elapsedSeconds < stageDuration) return;

    if (_stage == SessionAlignmentStage.rest && _collectAnchorHold) {
      _stage = SessionAlignmentStage.anchorHold;
      _stageStartedAt = now;
      _stageSecondsRemaining = _anchorSeconds;
      _statusMessage =
          'Collecting one short hold check so the session thresholds can be shifted safely.';
      return;
    }

    await _evaluateAlignment();
  }

  String _alignmentFailureMessage(String reason) {
    switch (reason) {
      case 'rest_signal_unstable':
        return 'Resting signal was too unstable. Please relax and retry.';
      case 'anchor_hold_unstable':
        return 'The short hold check was too unstable. Please reposition the phone and retry.';
      case 'rest_to_hold_delta_too_small':
        return 'The current hold angle changed too little compared with the saved profile.';
      case 'rest_to_hold_delta_too_large':
        return 'The current hold angle changed too much compared with the saved profile.';
      case 'phone_position_mismatch':
        return 'Phone placement or posture appears different. Please reposition the phone and try again.';
      case 'requires_full_recalibration':
        return 'Full recalibration required.';
      case 'missing_signal':
      default:
        return 'Signal quality was not usable. Please retry the alignment check.';
    }
  }

  Future<void> _evaluateAlignment() async {
    await _stopSensors();
    final DateTime alignmentTimestamp = DateTime.now();
    final DayTrainingRecord dayRecord =
        _dayRecord ??
        await DayTrainingService.getOrCreateTodayRecord(
          widget.userInfo.participantId,
        );
    final int trainingIndex = _trainingIndex ?? 1;
    final int failureOrdinal = _failedAlignmentAttempts + 1;

    setState(() {
      _isRunning = false;
      _stage = SessionAlignmentStage.evaluating;
      _stageSecondsRemaining = 0;
      _statusMessage = 'Checking phone placement and posture...';
    });

    final SessionAlignmentOutcome outcome = SessionAlignmentEngine.evaluate(
      calibrationProfile: widget.calibrationProfile,
      userId: widget.userInfo.participantId,
      sessionId: _sessionId,
      day: dayRecord.calendarDate,
      studyDayIndex: dayRecord.studyDayIndex,
      trainingIndex: trainingIndex,
      alignmentTimestamp: alignmentTimestamp,
      restSamplesDeg: List<double>.from(_restSamplesDeg),
      anchorSamplesDeg: List<double>.from(_anchorSamplesDeg),
      collectAnchorHold: _collectAnchorHold,
      validationSettings: _validationSettings,
      repeatedFailureCount: failureOrdinal,
    );
    await CalibrationProfileStore.appendAlignmentProfile(outcome.profile);

    if (!mounted) return;
    final bool passed = outcome.profile.alignmentPassed;
    final HoldCalibrationResult? sessionCalibration = passed
        ? buildSessionCalibrationResult(
            calibrationProfile: widget.calibrationProfile,
            alignmentProfile: outcome.profile,
            calibrationTemplate: _calibrationTemplate,
          )
        : null;

    setState(() {
      _stage = SessionAlignmentStage.complete;
      _alignmentProfile = outcome.profile;
      _sessionCalibrationResult = sessionCalibration;
      _requiresFullRecalibration = outcome.requiresFullRecalibration;
      if (passed) {
        _statusMessage = 'Alignment complete. Starting practice.';
      } else {
        _failedAlignmentAttempts = failureOrdinal;
        _statusMessage = _alignmentFailureMessage(
          outcome.profile.alignmentFailureReason,
        );
      }
    });

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_statusMessage)));
  }

  void _goToFinalConfirmation() {
    if (_alignmentProfile == null ||
        !_alignmentProfile!.alignmentPassed ||
        _sessionCalibrationResult == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Complete the alignment check successfully first.'),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => FinalConfirmationPage(
          userInfo: widget.userInfo,
          setupResult: _setupResult,
          calibrationResult: _sessionCalibrationResult!,
          calibrationProfile: widget.calibrationProfile,
          alignmentProfile: _alignmentProfile!,
        ),
      ),
    );
  }

  void _goToFullRecalibration() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CalibrationTimingPage(
          userInfo: widget.userInfo,
          setupResult: _setupResult,
        ),
      ),
    );
  }

  String _stageTitle(SessionAlignmentStage stage) {
    switch (stage) {
      case SessionAlignmentStage.rest:
        return 'REST BASELINE';
      case SessionAlignmentStage.anchorHold:
        return 'SHORT HOLD CHECK';
      case SessionAlignmentStage.evaluating:
        return 'EVALUATING';
      case SessionAlignmentStage.complete:
        return 'COMPLETE';
      case SessionAlignmentStage.idle:
        return 'READY';
    }
  }

  String _stageInstruction(SessionAlignmentStage stage) {
    switch (stage) {
      case SessionAlignmentStage.rest:
        return 'Rest baseline means: keep the phone where it is, relax your chest, and breathe normally for a few seconds.';
      case SessionAlignmentStage.anchorHold:
        return 'Short hold check means: do one brief comfortable hold so the app can verify today’s hold angle against the saved profile.';
      case SessionAlignmentStage.evaluating:
        return 'Validating the current session against the saved full calibration profile.';
      case SessionAlignmentStage.complete:
        return _statusMessage;
      case SessionAlignmentStage.idle:
        return 'Start with a short rest baseline. Add one short hold check only if you want extra placement verification.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final SessionAlignmentProfile? alignment = _alignmentProfile;
    final HoldCalibrationResult? sessionCalibration = _sessionCalibrationResult;

    return GuidedPageScaffold(
      appBarTitle: 'Pre-Session Alignment',
      stepLabel: 'Step 4 of 6',
      title: 'Check Phone Placement And Posture',
      subtitle:
          'Before each practice session, do one short placement check. The app first records a relaxed resting baseline, and can optionally verify one brief hold before shifting the saved thresholds for today.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Saved Full Calibration Profile',
          subtitle:
              'This reusable profile stays fixed across sessions. Quick alignment only shifts the center; it never widens the saved hold band.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profile ID: ${widget.calibrationProfile.calibrationProfileId}',
              ),
              const SizedBox(height: 6),
              Text(
                'Saved rest center: ${widget.calibrationProfile.fullCalibrationRestCenter.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Saved rest-to-hold delta: ${widget.calibrationProfile.restToHoldDelta.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Saved half-width: ${widget.calibrationProfile.holdBandHalfWidth.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Saved target hold: ${widget.calibrationProfile.targetHoldSec.toStringAsFixed(2)} s',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'How To Use This Page',
          subtitle:
              'This page is only a quick alignment check, not a full recalibration.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                '1. Rest baseline: place the phone as usual, stay relaxed, and breathe normally while the app learns today’s resting angle.',
              ),
              SizedBox(height: 8),
              Text(
                '2. Short hold check: optional. Do one short comfortable hold only if you want the app to verify today’s hold angle too.',
              ),
              SizedBox(height: 8),
              Text(
                '3. If the check passes, the app shifts the saved hold center for this session only. It does not widen the saved hold band.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Quick Alignment Setup',
          subtitle:
              'These short windows are only for session alignment. They do not replace the saved full calibration profile.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _restSecondsController,
                keyboardType: TextInputType.number,
                enabled: !_isRunning,
                decoration: const InputDecoration(
                  labelText: 'Rest baseline time (seconds)',
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Add one short hold check'),
                subtitle: const Text(
                  'Optional. Turn this on only if you want the app to verify today’s hold angle too.',
                ),
                value: _collectAnchorHold,
                onChanged: _isRunning
                    ? null
                    : (bool value) {
                        setState(() => _collectAnchorHold = value);
                      },
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _anchorSecondsController,
                keyboardType: TextInputType.number,
                enabled: !_isRunning && _collectAnchorHold,
                decoration: const InputDecoration(
                  labelText: 'Short hold check time (seconds)',
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFD9E3F0)),
                ),
                child: Text(
                  'Validation tolerances: rest RMS <= ${_validationSettings.restStabilityRmsMax.toStringAsFixed(2)}°, '
                  'delta ratio ${_validationSettings.deltaRatioMin.toStringAsFixed(2)} to ${_validationSettings.deltaRatioMax.toStringAsFixed(2)}, '
                  'anchor RMS <= ${_validationSettings.anchorRmsMax.toStringAsFixed(2)}°.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Live Alignment Status',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Stage',
                      value: _stageTitle(_stage),
                      subtitle: _isRunning
                          ? '$_stageSecondsRemaining s left'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricTile(
                      label: 'Live angle',
                      value: _isRunning
                          ? '${_signedAngleDeg.toStringAsFixed(1)}°'
                          : 'Paused',
                      subtitle: _isRunning
                          ? 'Velocity ${_tracker.smoothedAngleVelocityDegS.toStringAsFixed(1)}°/s'
                          : 'Sensors idle between alignment attempts',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(_stageInstruction(_stage)),
            ],
          ),
        ),
        if (alignment != null) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: alignment.alignmentPassed
                ? 'Alignment Passed'
                : 'Alignment Result',
            subtitle: alignment.alignmentPassed
                ? 'The saved profile has been shifted to the current session baseline.'
                : 'Use the failure reason below to decide whether to retry or fully recalibrate.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status: ${alignment.alignmentPassed ? 'Passed' : 'Failed'}',
                ),
                const SizedBox(height: 6),
                if (!alignment.alignmentPassed)
                  Text(
                    'Failure reason: ${alignment.alignmentFailureReason}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (alignment.alignmentPassed &&
                    sessionCalibration != null) ...[
                  Text(
                    'Current rest center: ${alignment.currentRestCenter.toStringAsFixed(2)}°',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Current short-hold center: ${alignment.currentAnchorHoldCenter?.toStringAsFixed(2) ?? '--'}°',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Current rest-to-hold delta: ${alignment.currentRestToHoldDelta?.toStringAsFixed(2) ?? '--'}°',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Session hold range: ${sessionCalibration.holdMinAngleDeg.toStringAsFixed(2)}° to ${sessionCalibration.holdMaxAngleDeg.toStringAsFixed(2)}°',
                  ),
                  const SizedBox(height: 6),
                  Text('Threshold source: ${alignment.thresholdSource}'),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: _isRunning ? null : _startAlignment,
                child: Text(
                  _alignmentProfile == null
                      ? 'Start Alignment'
                      : (_alignmentProfile!.alignmentPassed
                            ? 'Run Alignment Again'
                            : 'Retry Alignment'),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: alignment?.alignmentPassed == true
                    ? _goToFinalConfirmation
                    : null,
                child: const Text('Continue to Final Confirmation'),
              ),
            ),
          ],
        ),
        if (_requiresFullRecalibration) ...[
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: _goToFullRecalibration,
            child: const Text('Run Full Recalibration'),
          ),
        ],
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
    required this.calibrationProfile,
    required this.alignmentProfile,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;
  final HoldCalibrationResult calibrationResult;
  final FullCalibrationProfile calibrationProfile;
  final SessionAlignmentProfile alignmentProfile;

  @override
  State<FinalConfirmationPage> createState() => _FinalConfirmationPageState();
}

class _FinalConfirmationPageState extends State<FinalConfirmationPage> {
  late HoldCalibrationResult _calibrationResult;
  late PredeterminedSetupResult _setupResult;
  late SessionAlignmentProfile _alignmentProfile;
  late final FullCalibrationProfile _calibrationProfile;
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
    _alignmentProfile = widget.alignmentProfile;
    _calibrationProfile = widget.calibrationProfile;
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

  void _syncAlignmentThresholdsWithCalibration() {
    final double center =
        (_calibrationResult.holdMinAngleDeg +
            _calibrationResult.holdMaxAngleDeg) /
        2.0;
    _alignmentProfile = _alignmentProfile.copyWith(
      sessionTargetHoldCenter: center,
      sessionHoldMin: _calibrationResult.holdMinAngleDeg,
      sessionHoldMax: _calibrationResult.holdMaxAngleDeg,
    );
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
        title: 'Final Hold Settings',
        subtitle:
            'Make any last hold-setting adjustments here before formal recording.',
        applyLabel: 'Apply Final Hold Settings',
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
        _syncAlignmentThresholdsWithCalibration();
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
        _syncAlignmentThresholdsWithCalibration();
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
          calibrationProfile: _calibrationProfile,
          alignmentProfile: _alignmentProfile,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuidedPageScaffold(
      appBarTitle: 'Final Confirmation',
      stepLabel: 'Step 5 of 6',
      title: 'Confirm The Full Recording Setup',
      subtitle:
          'Review the shifted session thresholds, maximum-hold results, and vibration-triggering setup one final time before formal data collection.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Pre-Session Alignment Summary',
          subtitle:
              'These are the session-specific thresholds produced by the quick alignment check. Recorder will use these values unless you adjust them here.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profile used: ${_alignmentProfile.calibrationProfileIdUsed}',
              ),
              const SizedBox(height: 6),
              Text(
                'Alignment passed: ${_alignmentProfile.alignmentPassed ? 'Yes' : 'No'}',
              ),
              const SizedBox(height: 6),
              Text(
                'Current rest center: ${_alignmentProfile.currentRestCenter.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Current short-hold center: ${_alignmentProfile.currentAnchorHoldCenter?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Current rest-to-hold delta: ${_alignmentProfile.currentRestToHoldDelta?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Session hold range: ${_alignmentProfile.sessionHoldMin?.toStringAsFixed(2) ?? '--'}° to ${_alignmentProfile.sessionHoldMax?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text('Threshold source: ${_alignmentProfile.thresholdSource}'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Page 3 Full Calibration Thresholds',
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
                    _setupResult = _setupResult.copyWith(fusionAxis: value);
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
                    _setupResult = _setupResult.copyWith(
                      invertFusionSign: value,
                    );
                  });
                },
              ),
              OutlinedButton.icon(
                onPressed: _openBenchmarkThresholdReview,
                icon: const Icon(Icons.tune),
                label: const Text('Adjust Hold Settings'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Page 2 Baseline Maximum Hold',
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
    this.title = 'Adjust Hold Settings',
    this.subtitle =
        'Use the simple controls below to decide how tightly the app should detect your breath hold. Advanced settings are optional.',
    this.applyLabel = 'Apply',
  });

  @override
  State<RecorderSensitivitySheet> createState() =>
      _RecorderSensitivitySheetState();
}

class _RecorderSensitivitySheetState extends State<RecorderSensitivitySheet> {
  late final RecorderSensitivitySettings _calibrationDefaults;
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
  late SimpleHoldLevel _holdRangeLevel;
  late SimpleHoldLevel _motionSensitivityLevel;
  late AlertDelayLevel _alertDelayLevel;
  HoldSensitivityPreset? _selectedPreset;
  bool _advancedExpanded = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _calibrationDefaults = RecorderSensitivitySettings.fromCalibration(
      widget.calibrationResult,
    );
    _minController = TextEditingController();
    _maxController = TextEditingController();
    _entryPaddingController = TextEditingController();
    _exitPaddingController = TextEditingController();
    _varianceController = TextEditingController();
    _exitVarianceController = TextEditingController();
    _entryVelocityController = TextEditingController();
    _reentryVelocityController = TextEditingController();
    _holdStableController = TextEditingController();
    _reentryStableController = TextEditingController();
    _dropoutGraceController = TextEditingController();
    _syncControllersFromSettings(widget.initialSettings);
    _syncSimpleSelections(widget.initialSettings);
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

  void _syncControllersFromSettings(RecorderSensitivitySettings settings) {
    _minController.text = settings.holdMinAngleDeg.toStringAsFixed(2);
    _maxController.text = settings.holdMaxAngleDeg.toStringAsFixed(2);
    _entryPaddingController.text = settings.holdEntryPaddingDeg.toStringAsFixed(
      2,
    );
    _exitPaddingController.text = settings.holdExitPaddingDeg.toStringAsFixed(
      2,
    );
    _varianceController.text = settings.holdVarianceThresholdDeg
        .toStringAsFixed(2);
    _exitVarianceController.text = settings.holdExitVarianceMultiplier
        .toStringAsFixed(2);
    _entryVelocityController.text = settings.holdEntryVelocityThresholdDegS
        .toStringAsFixed(1);
    _reentryVelocityController.text = settings.holdReentryVelocityThresholdDegS
        .toStringAsFixed(1);
    _holdStableController.text = settings.holdStableRequiredMs.toString();
    _reentryStableController.text = settings.holdReentryStableRequiredMs
        .toString();
    _dropoutGraceController.text = settings.dropoutGraceMs.toString();
  }

  SimpleHoldLevel _nearestHoldLevel(
    double value,
    double Function(SimpleHoldLevel level) selector,
  ) {
    SimpleHoldLevel best = SimpleHoldLevel.balanced;
    double smallestDelta = double.infinity;
    for (final SimpleHoldLevel level in SimpleHoldLevel.values) {
      final double delta = (selector(level) - value).abs();
      if (delta < smallestDelta) {
        smallestDelta = delta;
        best = level;
      }
    }
    return best;
  }

  AlertDelayLevel _nearestAlertDelayLevel(int value) {
    AlertDelayLevel best = AlertDelayLevel.normal;
    int smallestDelta = 1 << 30;
    for (final AlertDelayLevel level in AlertDelayLevel.values) {
      final int delta = (level.dropoutGraceMs - value).abs();
      if (delta < smallestDelta) {
        smallestDelta = delta;
        best = level;
      }
    }
    return best;
  }

  HoldSensitivityPreset? _matchingPreset({
    required SimpleHoldLevel holdRange,
    required SimpleHoldLevel motionSensitivity,
    required AlertDelayLevel alertDelay,
  }) {
    for (final HoldSensitivityPreset preset in HoldSensitivityPreset.values) {
      if (preset.holdRange == holdRange &&
          preset.motionSensitivity == motionSensitivity &&
          preset.alertDelay == alertDelay) {
        return preset;
      }
    }
    return null;
  }

  void _syncSimpleSelections(RecorderSensitivitySettings settings) {
    final double calibratedHalfWidth =
        _calibrationDefaults.holdBandHalfWidthDeg;
    final double currentHalfWidth = settings.holdBandHalfWidthDeg;
    final double rangeRatio = calibratedHalfWidth <= 0
        ? 1.0
        : currentHalfWidth / calibratedHalfWidth;
    final double calibratedVariance =
        _calibrationDefaults.holdVarianceThresholdDeg;
    final double varianceRatio = calibratedVariance <= 0
        ? 1.0
        : sqrt(settings.holdVarianceThresholdDeg / calibratedVariance);

    _holdRangeLevel = _nearestHoldLevel(
      rangeRatio,
      (SimpleHoldLevel level) => level.rangeMultiplier,
    );
    _motionSensitivityLevel = _nearestHoldLevel(
      varianceRatio,
      (SimpleHoldLevel level) => level.stabilityMultiplier,
    );
    _alertDelayLevel = _nearestAlertDelayLevel(settings.dropoutGraceMs);
    _selectedPreset = _matchingPreset(
      holdRange: _holdRangeLevel,
      motionSensitivity: _motionSensitivityLevel,
      alertDelay: _alertDelayLevel,
    );
  }

  void _applySimpleControls({
    required SimpleHoldLevel holdRange,
    required SimpleHoldLevel motionSensitivity,
    required AlertDelayLevel alertDelay,
  }) {
    final double calibratedCenter = _calibrationDefaults.holdCenterDeg;
    final double effectiveHalfWidth =
        _calibrationDefaults.holdBandHalfWidthDeg * holdRange.rangeMultiplier;
    final double effectiveVarianceThreshold =
        _calibrationDefaults.holdVarianceThresholdDeg *
        motionSensitivity.stabilityMultiplier *
        motionSensitivity.stabilityMultiplier;

    _minController.text = (calibratedCenter - effectiveHalfWidth)
        .toStringAsFixed(2);
    _maxController.text = (calibratedCenter + effectiveHalfWidth)
        .toStringAsFixed(2);
    _varianceController.text = effectiveVarianceThreshold.toStringAsFixed(2);
    _dropoutGraceController.text = alertDelay.dropoutGraceMs.toString();

    setState(() {
      _holdRangeLevel = holdRange;
      _motionSensitivityLevel = motionSensitivity;
      _alertDelayLevel = alertDelay;
      _selectedPreset = _matchingPreset(
        holdRange: holdRange,
        motionSensitivity: motionSensitivity,
        alertDelay: alertDelay,
      );
      _errorText = null;
    });
  }

  void _resetToCalibrationDefaults() {
    _syncControllersFromSettings(_calibrationDefaults);
    setState(() {
      _syncSimpleSelections(_calibrationDefaults);
      _advancedExpanded = false;
      _errorText = null;
    });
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

  Widget _buildChoiceChips<T>({
    required List<T> options,
    required T selected,
    required String Function(T value) labelFor,
    required ValueChanged<T> onSelected,
  }) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: options.map((T option) {
        return ChoiceChip(
          label: Text(labelFor(option)),
          selected: selected == option,
          onSelected: (_) => onSelected(option),
        );
      }).toList(),
    );
  }

  Widget _buildPrimaryControl({
    required String title,
    required String description,
    required Widget selector,
  }) {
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
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(color: Colors.black54, height: 1.35),
          ),
          const SizedBox(height: 14),
          selector,
        ],
      ),
    );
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
            _buildPrimaryControl(
              title: 'Preset',
              description:
                  'Choose a ready-made starting point. You can still fine-tune the three main controls below.',
              selector: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: HoldSensitivityPreset.values.map((preset) {
                      return ChoiceChip(
                        label: Text(preset.label),
                        selected: _selectedPreset == preset,
                        onSelected: (_) => _applySimpleControls(
                          holdRange: preset.holdRange,
                          motionSensitivity: preset.motionSensitivity,
                          alertDelay: preset.alertDelay,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _selectedPreset == null
                        ? 'Current setup: custom mix'
                        : 'Current setup: ${_selectedPreset!.label}',
                    style: const TextStyle(
                      color: Colors.black54,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _buildPrimaryControl(
              title: 'Hold Range',
              description:
                  'Controls how closely you need to stay near your target breath-hold position.',
              selector: _buildChoiceChips<SimpleHoldLevel>(
                options: SimpleHoldLevel.values,
                selected: _holdRangeLevel,
                labelFor: (SimpleHoldLevel level) => level.label,
                onSelected: (SimpleHoldLevel level) => _applySimpleControls(
                  holdRange: level,
                  motionSensitivity: _motionSensitivityLevel,
                  alertDelay: _alertDelayLevel,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildPrimaryControl(
              title: 'Motion Sensitivity',
              description:
                  'Controls how much movement is allowed during the hold.',
              selector: _buildChoiceChips<SimpleHoldLevel>(
                options: SimpleHoldLevel.values,
                selected: _motionSensitivityLevel,
                labelFor: (SimpleHoldLevel level) => level.label,
                onSelected: (SimpleHoldLevel level) => _applySimpleControls(
                  holdRange: _holdRangeLevel,
                  motionSensitivity: level,
                  alertDelay: _alertDelayLevel,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildPrimaryControl(
              title: 'Alert Delay',
              description:
                  'Controls how quickly the app warns you after you move out of range.',
              selector: _buildChoiceChips<AlertDelayLevel>(
                options: AlertDelayLevel.values,
                selected: _alertDelayLevel,
                labelFor: (AlertDelayLevel level) => level.label,
                onSelected: (AlertDelayLevel level) => _applySimpleControls(
                  holdRange: _holdRangeLevel,
                  motionSensitivity: _motionSensitivityLevel,
                  alertDelay: level,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFD9E3F0)),
              ),
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  initiallyExpanded: _advancedExpanded,
                  onExpansionChanged: (bool expanded) {
                    setState(() => _advancedExpanded = expanded);
                  },
                  title: const Text(
                    'Advanced Settings',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Optional technical controls for research or troubleshooting.',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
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
                      label: 'Hold entry padding (deg)',
                      helper: 'Extra range allowed when entering hold.',
                    ),
                    _SheetNumberField(
                      controller: _exitPaddingController,
                      label: 'Hold exit padding (deg)',
                      helper:
                          'Extra range allowed before hold is considered lost.',
                    ),
                    _SheetNumberField(
                      controller: _varianceController,
                      label: 'Hold variance threshold (deg)',
                      helper: 'Raw variance threshold used by motion checks.',
                    ),
                    _SheetNumberField(
                      controller: _exitVarianceController,
                      label: 'Hold exit variance multiplier',
                    ),
                    _SheetNumberField(
                      controller: _entryVelocityController,
                      label: 'Hold entry velocity (deg/s)',
                    ),
                    _SheetNumberField(
                      controller: _reentryVelocityController,
                      label: 'Hold re-entry velocity (deg/s)',
                    ),
                    _SheetNumberField(
                      controller: _holdStableController,
                      label: 'Hold confirm time (ms)',
                    ),
                    _SheetNumberField(
                      controller: _reentryStableController,
                      label: 'Hold re-entry confirm time (ms)',
                    ),
                    _SheetNumberField(
                      controller: _dropoutGraceController,
                      label: 'Hold dropout grace time (ms)',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFD9E3F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Current applied values',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hold window: ${_minController.text}° to ${_maxController.text}°',
                  ),
                  Text(
                    'Motion allowance: variance up to ${_varianceController.text}°',
                  ),
                  Text('Alert starts after ${_dropoutGraceController.text} ms'),
                ],
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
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
                    child: const Text('Reset to Calibrated Defaults'),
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

class SessionSummaryScreen extends StatelessWidget {
  const SessionSummaryScreen({
    super.key,
    required this.userInfo,
    required this.summary,
  });

  final UserRegistration userInfo;
  final TrainingSessionSummary summary;

  Future<void> _openShell(BuildContext context, {required int tabIndex}) async {
    final PersistedUserSession? persisted =
        await CurrentUserStore.loadCurrentUser();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: userInfo,
          registeredAt: persisted?.registeredAt ?? summary.completedAt,
          initialIndex: tabIndex,
        ),
      ),
      (Route<dynamic> route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Session Summary')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionPanel(
                title: summary.missionCompleted
                    ? 'Mission Complete'
                    : 'Session Saved',
                subtitle:
                    'Raw IMU data and the session summary have been saved automatically for this training attempt.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('User: ${userInfo.name}'),
                    const SizedBox(height: 6),
                    Text('Session ${summary.trainingIndex} • ${summary.day}'),
                    const SizedBox(height: 6),
                    Text(
                      'Best hold duration: ${summary.bestHoldDurationSec.toStringAsFixed(2)} s',
                    ),
                    const SizedBox(height: 6),
                    Text('RMS: ${summary.holdRmsDeg.toStringAsFixed(2)}°'),
                    const SizedBox(height: 6),
                    Text(
                      'Variance: ${summary.holdVarianceDeg.toStringAsFixed(2)}°',
                    ),
                    const SizedBox(height: 6),
                    Text('Failure count: ${summary.failureCount}'),
                    const SizedBox(height: 6),
                    Text(
                      'Alignment status: ${summary.alignmentPassed ? 'passed' : summary.alignmentFailureReason}',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Calibration profile used: ${summary.calibrationProfileIdUsed}',
                    ),
                    const SizedBox(height: 6),
                    Text('Threshold source: ${summary.thresholdSource}'),
                    const SizedBox(height: 6),
                    Text(
                      'Stability warnings: ${summary.microBreathingWarningCount}',
                    ),
                    if (summary.microBreathingRedoRequired) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Redo required: ${summary.redoReason.isEmpty ? 'Yes' : summary.redoReason}',
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text('CSV saved to: ${summary.csvPath}'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => _openShell(context, tabIndex: 1),
                child: const Text('Start Another Session'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => _openShell(context, tabIndex: 2),
                child: const Text('View Progress'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => _openShell(context, tabIndex: 0),
                child: const Text('End for Today'),
              ),
            ],
          ),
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
    required this.calibrationProfile,
    required this.alignmentProfile,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;
  final HoldCalibrationResult calibrationResult;
  final FullCalibrationProfile calibrationProfile;
  final SessionAlignmentProfile alignmentProfile;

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
  final MicroBreathingGuardState _recorderMicroBreathing =
      MicroBreathingGuardState();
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
  bool _microBreathingRedoPending = false;
  bool _microBreathingRedoEverTriggered = false;
  BreathPhase _phase = BreathPhase.idle;
  String _statusMessage = 'Ready to record.';
  String? _lastCsvPath;

  DateTime? _recordingStartedAt;
  DateTime? _holdCandidateStartedAt;
  DateTime? _holdLossStartedAt;
  int _holdCandidateGlitches = 0;
  DateTime? _currentHoldStartedAt;
  int _currentHoldElapsedMs = 0;
  int _bestHoldElapsedMs = 0;
  int _failureCount = 0;
  final List<double> _sessionAngleSamples = <double>[];
  final List<double> _sessionVarianceSamples = <double>[];
  final List<double> _holdAngleSamples = <double>[];
  final List<double> _holdVarianceSamples = <double>[];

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

  double get _recorderMicroBreathingMinPeakProminenceDeg =>
      max(0.10, _sensitivitySettings.holdBandHalfWidthDeg * 0.15);

  double get _recorderMicroBreathingPeakToPeakThresholdDeg =>
      max(0.20, _sensitivitySettings.holdBandHalfWidthDeg * 0.35);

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
        'maximum_threshold_ms,target_ratio,phase,session_event,failure_count,'
        'calibration_profile_id_used,alignment_passed,alignment_failure_reason,'
        'current_rest_center,current_anchor_hold_center,current_rest_to_hold_delta,'
        'session_target_hold_center,session_hold_min,session_hold_max,'
        'full_recalibration_triggered,threshold_source,'
        'micro_breathing_warning_count,micro_breathing_redo_required,'
        'micro_breathing_event_times_ms,micro_breathing_window_sec,'
        'micro_breathing_robust_peak_to_peak_values,micro_breathing_inside_band_ratios,'
        'micro_breathing_valid_turning_point_counts,micro_breathing_valid_peak_counts,'
        'micro_breathing_valid_trough_counts,micro_breathing_detection_method,'
        'micro_breathing_detection_enabled,redo_reason',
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
    _bestHoldElapsedMs = 0;
    _failureCount = 0;
    _missionCompleted = false;
    _missionCompletionLogged = false;
    unawaited(_missionTts.stop());
    _awaitingHoldReentry = false;
    _microBreathingRedoPending = false;
    _microBreathingRedoEverTriggered = false;
    _sessionAngleSamples.clear();
    _sessionVarianceSamples.clear();
    _holdAngleSamples.clear();
    _holdVarianceSamples.clear();
    _recorderMicroBreathing.resetAll();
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

  Future<void> _startSensors({bool resetClock = true}) async {
    await _stopSensors();
    _recordingStartedAt = (resetClock || _recordingStartedAt == null)
        ? DateTime.now()
        : _recordingStartedAt;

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
        if (_microBreathingRedoPending) {
          _pushLiveStreamSnapshot();
          if (mounted) {
            setState(() {});
          }
          return;
        }

        final int timeMs = DateTime.now()
            .difference(_recordingStartedAt!)
            .inMilliseconds;
        _sessionAngleSamples.add(_signedAngleDeg);
        _sessionVarianceSamples.add(_tracker.recentVarianceDeg);
        if (_phase == BreathPhase.holding) {
          _holdAngleSamples.add(_signedAngleDeg);
          _holdVarianceSamples.add(_tracker.recentVarianceDeg);
          _bestHoldElapsedMs = max(_bestHoldElapsedMs, _currentHoldElapsedMs);
        }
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
        '$_failureCount,'
        '${csvEscape(widget.alignmentProfile.calibrationProfileIdUsed)},'
        '${widget.alignmentProfile.alignmentPassed},'
        '${csvEscape(widget.alignmentProfile.alignmentFailureReason)},'
        '${widget.alignmentProfile.currentRestCenter.toStringAsFixed(4)},'
        '${widget.alignmentProfile.currentAnchorHoldCenter?.toStringAsFixed(4) ?? ''},'
        '${widget.alignmentProfile.currentRestToHoldDelta?.toStringAsFixed(4) ?? ''},'
        '${widget.alignmentProfile.sessionTargetHoldCenter?.toStringAsFixed(4) ?? ''},'
        '${widget.alignmentProfile.sessionHoldMin?.toStringAsFixed(4) ?? ''},'
        '${widget.alignmentProfile.sessionHoldMax?.toStringAsFixed(4) ?? ''},'
        '${widget.alignmentProfile.fullRecalibrationTriggered},'
        '${csvEscape(widget.alignmentProfile.thresholdSource)},'
        '${_recorderMicroBreathing.warningCountTotal},'
        '${_microBreathingRedoEverTriggered || _recorderMicroBreathing.redoRequired},'
        '${csvList<int>(_recorderMicroBreathing.eventTimesMs)},'
        '${microBreathingWindowSec.toStringAsFixed(1)},'
        '${csvList<String>(_recorderMicroBreathing.robustPeakToPeakValues.map((double value) => value.toStringAsFixed(4)))},'
        '${csvList<String>(_recorderMicroBreathing.insideBandRatios.map((double value) => value.toStringAsFixed(4)))},'
        '${csvList<int>(_recorderMicroBreathing.validTurningPointCounts)},'
        '${csvList<int>(_recorderMicroBreathing.validPeakCounts)},'
        '${csvList<int>(_recorderMicroBreathing.validTroughCounts)},'
        '${csvEscape(microBreathingDetectionMethod)},'
        'true,'
        '${csvEscape(_recorderMicroBreathing.redoReason ?? '')}';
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

  TrainingSessionSummary _buildSessionSummary({required String savedPath}) {
    final double holdRmsDeg = _holdAngleSamples.isEmpty
        ? 0.0
        : stdDevOf(_holdAngleSamples);
    final double holdVarianceDeg = _holdAngleSamples.isEmpty
        ? 0.0
        : varianceOf(_holdAngleSamples);
    return TrainingSessionSummary(
      userId: widget.userInfo.participantId,
      displayName: widget.userInfo.name,
      sessionId: widget.alignmentProfile.sessionId,
      day: widget.alignmentProfile.day,
      studyDayIndex: widget.alignmentProfile.studyDayIndex,
      trainingIndex: widget.alignmentProfile.trainingIndex,
      completedAt: DateTime.now(),
      bestHoldDurationSec: _bestHoldElapsedMs / 1000.0,
      holdRmsDeg: holdRmsDeg,
      holdVarianceDeg: holdVarianceDeg,
      failureCount: _failureCount,
      missionCompleted: _missionCompleted,
      alignmentPassed: widget.alignmentProfile.alignmentPassed,
      alignmentFailureReason: widget.alignmentProfile.alignmentFailureReason,
      calibrationProfileIdUsed:
          widget.alignmentProfile.calibrationProfileIdUsed,
      thresholdSource: widget.alignmentProfile.thresholdSource,
      fullRecalibrationTriggered:
          widget.alignmentProfile.fullRecalibrationTriggered,
      currentRestCenter: widget.alignmentProfile.currentRestCenter,
      currentAnchorHoldCenter: widget.alignmentProfile.currentAnchorHoldCenter,
      currentRestToHoldDelta: widget.alignmentProfile.currentRestToHoldDelta,
      sessionTargetHoldCenter: widget.alignmentProfile.sessionTargetHoldCenter,
      sessionHoldMin: widget.alignmentProfile.sessionHoldMin,
      sessionHoldMax: widget.alignmentProfile.sessionHoldMax,
      csvPath: savedPath,
      summaryJsonPath: '',
      targetHoldSec: widget.setupResult.targetHoldSeconds,
      baselineMaximumHoldSec: widget.setupResult.averageMaximumHoldSeconds,
      microBreathingWarningCount: _recorderMicroBreathing.warningCountTotal,
      microBreathingRedoRequired:
          _microBreathingRedoEverTriggered ||
          _recorderMicroBreathing.redoRequired,
      microBreathingEventTimesMs: List<int>.from(
        _recorderMicroBreathing.eventTimesMs,
      ),
      microBreathingWindowSec: microBreathingWindowSec,
      microBreathingRobustPeakToPeakValues: List<double>.from(
        _recorderMicroBreathing.robustPeakToPeakValues,
      ),
      microBreathingInsideBandRatios: List<double>.from(
        _recorderMicroBreathing.insideBandRatios,
      ),
      microBreathingValidTurningPointCounts: List<int>.from(
        _recorderMicroBreathing.validTurningPointCounts,
      ),
      microBreathingValidPeakCounts: List<int>.from(
        _recorderMicroBreathing.validPeakCounts,
      ),
      microBreathingValidTroughCounts: List<int>.from(
        _recorderMicroBreathing.validTroughCounts,
      ),
      microBreathingDetectionEnabled: true,
      microBreathingDetectionMethod: microBreathingDetectionMethod,
      redoReason: _recorderMicroBreathing.redoReason ?? '',
    );
  }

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

  Future<void> _showRecorderRedoPrompt() async {
    if (!mounted) return;
    final bool? shouldRedo = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Hold stability needs a reset'),
          content: const Text(
            'We detected repeated small breathing-like movements during the hold. Please redo this set and try to keep your chest still after the hold cue.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Review Signal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Redo Set'),
            ),
          ],
        );
      },
    );
    if (shouldRedo == true) {
      await _redoRecorderSet();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _pauseRecorderForRedoRequired() async {
    if (_microBreathingRedoPending) return;
    _microBreathingRedoPending = true;
    _microBreathingRedoEverTriggered = true;
    _recorderMicroBreathing.redoRequired = true;
    _recorderMicroBreathing.redoReason = 'micro_breathing_like_motion';
    _appendCsvEvent('redo_required');
    await _setPhase(BreathPhase.idle);
    await _stopSensors();
    _holdCandidateStartedAt = null;
    _holdLossStartedAt = null;
    _holdCandidateGlitches = 0;
    _currentHoldStartedAt = null;
    _currentHoldElapsedMs = 0;
    _awaitingHoldReentry = false;
    _statusMessage =
        'Hold stability needs a reset. Review the signal or redo this set.';
    if (mounted) {
      setState(() {});
    }
    await _showRecorderRedoPrompt();
  }

  Future<void> _triggerRecorderMicroBreathingWarning() async {
    _statusMessage =
        'Small breathing-like movement detected. Try to keep your hold still.';
    _appendCsvEvent('micro_breathing_warning');
    await playMicroBreathingWarningFeedback();
    if (_recorderMicroBreathing.warningCountCurrentSet >=
        microBreathingWarningLimit) {
      await _pauseRecorderForRedoRequired();
      return;
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _evaluateRecorderMicroBreathing({
    required DateTime now,
    required double angleDeg,
    required bool insideBand,
  }) async {
    if (_recordingStartedAt == null ||
        widget.alignmentProfile.sessionTargetHoldCenter == null) {
      await _holdTone.stopStabilityWarningLoop();
      return;
    }
    final int sampleTimeMs = now
        .difference(_recordingStartedAt!)
        .inMilliseconds;
    final MicroBreathingGuardUpdate update = updateMicroBreathingGuard(
      state: _recorderMicroBreathing,
      now: now,
      sampleTimeMs: sampleTimeMs,
      sampleAngleDeltaDeg: angleDeg,
      insideBand: insideBand,
      holdTargetCenterDeg: widget.alignmentProfile.sessionTargetHoldCenter!,
      minPeakProminenceDeg: _recorderMicroBreathingMinPeakProminenceDeg,
      peakToPeakThreshold: _recorderMicroBreathingPeakToPeakThresholdDeg,
      warningMarkerSeconds: sampleTimeMs / 1000.0,
    );
    if (update.detection?.detected == true) {
      await _holdTone.startStabilityWarningLoop(
        pitchHz: widget.setupResult.hapticPitchHz,
      );
    } else {
      await _holdTone.stopStabilityWarningLoop();
    }
    if (update.triggeredWarning) {
      await _triggerRecorderMicroBreathingWarning();
    }
  }

  Future<void> _redoRecorderSet() async {
    if (!_isRecording) return;
    await _haptics.stop(cancelActivePulse: true);
    await _holdTone.stopStabilityWarningLoop();
    await _holdTone.stop();
    _tracker.reset();
    _phase = BreathPhase.idle;
    _statusMessage = 'Redoing this set. Enter hold again when you are ready.';
    _holdCandidateStartedAt = null;
    _holdLossStartedAt = null;
    _holdCandidateGlitches = 0;
    _currentHoldStartedAt = null;
    _currentHoldElapsedMs = 0;
    _bestHoldElapsedMs = 0;
    _failureCount = 0;
    _missionCompleted = false;
    _missionCompletionLogged = false;
    _awaitingHoldReentry = false;
    _microBreathingRedoPending = false;
    _recorderMicroBreathing.resetForNewSet(keepHistory: true);
    _sessionAngleSamples.clear();
    _sessionVarianceSamples.clear();
    _holdAngleSamples.clear();
    _holdVarianceSamples.clear();
    _liveStreamNotifier.value = const LiveStreamSnapshot.empty();
    if (mounted) {
      setState(() {});
    }
    await _startSensors(resetClock: false);
  }

  (String, Color) _stabilityStatusDisplay() {
    if (_microBreathingRedoPending) {
      return ('Redo required', const Color(0xFFB42318));
    }
    if (_recorderMicroBreathing.warningCountCurrentSet > 0 &&
        _recorderMicroBreathing.lastDetection?.detected == true) {
      return (
        'Stability warning ${_recorderMicroBreathing.warningCountCurrentSet}/$microBreathingWarningLimit',
        const Color(0xFFD97706),
      );
    }
    if (_phase == BreathPhase.holding) {
      return ('Stable hold', const Color(0xFF15803D));
    }
    return ('Monitoring', const Color(0xFF6B7280));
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
      await _holdTone.stopStabilityWarningLoop();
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
    _recorderMicroBreathing.clearTransientWindow();
    await _holdTone.stopStabilityWarningLoop();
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
    if (_microBreathingRedoPending) return;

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
      final bool stillInsideBand = insideExitBand;
      if (stillInsideBand) {
        _holdLossStartedAt = null;
        _currentHoldStartedAt ??= now;
        _currentHoldElapsedMs = now
            .difference(_currentHoldStartedAt!)
            .inMilliseconds;
        await _evaluateRecorderMicroBreathing(
          now: now,
          angleDeg: angleDeg,
          insideBand: true,
        );
        if (_microBreathingRedoPending) {
          return;
        }
        if (!_missionCompleted && _currentHoldElapsedMs >= _targetHoldMs) {
          await _markMissionComplete();
        }
        if (_recorderMicroBreathing.lastDetection?.detected != true &&
            !_missionCompleted) {
          _statusMessage = varianceOkExit
              ? 'Hold detected. Keep holding.'
              : 'Small breathing-like movement detected. Try to keep your hold still.';
        }
        return;
      }

      _recorderMicroBreathing.clearTransientWindow();
      await _holdTone.stopStabilityWarningLoop();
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
    await _holdTone.stopStabilityWarningLoop();
    await _holdTone.stop();
    await _missionTts.stop();

    final String savedPath = await _saveCsv();
    final TrainingSessionSummary summary = _buildSessionSummary(
      savedPath: savedPath,
    );
    final TrainingSessionSummary storedSummary =
        await TrainingSessionStore.appendSummary(summary);
    _lastCsvPath = savedPath;

    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('CSV saved to $savedPath')));
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SessionSummaryScreen(
          userInfo: widget.userInfo,
          summary: storedSummary,
        ),
      ),
    );
  }

  Future<void> _resetRecorder() async {
    await _stopSensors();
    await _haptics.stop(cancelActivePulse: true);
    await _holdTone.stopStabilityWarningLoop();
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
    if (_microBreathingRedoPending) {
      return ('REDO REQUIRED', const Color(0xFFB42318));
    }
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
    if (_microBreathingRedoPending) {
      return 'This set is paused. Redo the set or stop the recording.';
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
    final (String stabilityLabel, Color stabilityColor) =
        _stabilityStatusDisplay();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Page 4: Recorder'),
        actions: [
          IconButton(
            onPressed: _openSensitivitySettings,
            tooltip: 'Hold settings',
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
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: stabilityColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: stabilityColor.withValues(alpha: 0.20),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            stabilityLabel,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: stabilityColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Stability warnings: ${_recorderMicroBreathing.warningCountCurrentSet} / $microBreathingWarningLimit',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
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
                _microBreathingRedoPending
                    ? Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _redoRecorderSet,
                              icon: const Icon(Icons.replay),
                              label: const Text('Redo Set'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _stopRecordingFromButton,
                              icon: const Icon(Icons.stop_circle_outlined),
                              label: const Text('Stop Recording'),
                            ),
                          ),
                        ],
                      )
                    : SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _stopRecordingFromButton,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFB42318),
                            foregroundColor: Colors.white,
                            minimumSize: Size.fromHeight(
                              _missionCompleted ? 74 : 66,
                            ),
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
