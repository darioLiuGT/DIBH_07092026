import 'package:dibh_demo/src/app_dependencies.dart';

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

String dayStamp(DateTime timestamp) {
  return '${timestamp.year.toString().padLeft(4, '0')}-'
      '${timestamp.month.toString().padLeft(2, '0')}-'
      '${timestamp.day.toString().padLeft(2, '0')}';
}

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
