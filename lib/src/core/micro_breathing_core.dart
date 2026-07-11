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
const int microBreathingAutoregressionOrder = 6;
const double microBreathingFrequencyHzMin = 0.08;
const double microBreathingFrequencyHzMax = 1.0;
const double microBreathingDominantPowerRatioMin = 0.22;
const double microBreathingAutocorrelationPeakMin = 0.10;
const double microBreathingArPeakRatioMin = 2.4;
const double microBreathingRmsFloorDeg = 0.28;
const double microBreathingPeakToPeakCapDeg = 0.90;
const int microBreathingTurningPointSupportThreshold = 3;
const String microBreathingDetectionMethod = 'feature_ar_hybrid';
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
  final double detrendedRms;
  final int validPeakCount;
  final int validTroughCount;
  final int validTurningPointCount;
  final double insideBandRatio;
  final double localCenterDeg;
  final double targetOffsetDeg;
  final double driftSlopeDegPerSec;
  final double autocorrelationPeak;
  final double? dominantFrequencyHz;
  final double dominantPowerRatio;
  final double arPredictionGain;
  final double? arDominantFrequencyHz;
  final double arPeakRatio;
  final bool detected;

  const MicroBreathingDetectionResult({
    required this.windowSec,
    required this.robustPeakToPeak,
    required this.detrendedRms,
    required this.validPeakCount,
    required this.validTroughCount,
    required this.validTurningPointCount,
    required this.insideBandRatio,
    required this.localCenterDeg,
    required this.targetOffsetDeg,
    required this.driftSlopeDegPerSec,
    required this.autocorrelationPeak,
    required this.dominantFrequencyHz,
    required this.dominantPowerRatio,
    required this.arPredictionGain,
    required this.arDominantFrequencyHz,
    required this.arPeakRatio,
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

class _TrendLine {
  final double interceptDeg;
  final double slopeDegPerSec;

  const _TrendLine({
    required this.interceptDeg,
    required this.slopeDegPerSec,
  });
}

class _SpectralFeature {
  final double? dominantFrequencyHz;
  final double dominantPowerRatio;

  const _SpectralFeature({
    required this.dominantFrequencyHz,
    required this.dominantPowerRatio,
  });
}

class _AutoregressiveFeature {
  final int order;
  final List<double> coefficients;
  final double predictionGain;
  final double? dominantFrequencyHz;
  final double peakRatio;

  const _AutoregressiveFeature({
    required this.order,
    required this.coefficients,
    required this.predictionGain,
    required this.dominantFrequencyHz,
    required this.peakRatio,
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

List<_ResidualPoint> _smoothSignalWindow(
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
  return smoothed;
}

double _rootMeanSquare(List<double> values) {
  if (values.isEmpty) return 0.0;
  final double energy = values.fold(
    0.0,
    (double sum, double value) => sum + value * value,
  );
  return sqrt(energy / values.length);
}

double _medianSamplePeriodSec(List<_ResidualPoint> points) {
  if (points.length < 2) return 0.0;
  final List<double> deltasSec = <double>[];
  for (int index = 1; index < points.length; index += 1) {
    final double dtSec =
        (points[index].timeMs - points[index - 1].timeMs) / 1000.0;
    if (dtSec > 0) {
      deltasSec.add(dtSec);
    }
  }
  if (deltasSec.isEmpty) return 0.0;
  return medianOf(deltasSec);
}

_TrendLine _fitTrendLine(List<_ResidualPoint> points) {
  if (points.length < 2) {
    return points.isEmpty
        ? const _TrendLine(interceptDeg: 0.0, slopeDegPerSec: 0.0)
        : _TrendLine(interceptDeg: points.first.value, slopeDegPerSec: 0.0);
  }
  final int baseTimeMs = points.first.timeMs;
  final List<double> timesSec = points
      .map((point) => (point.timeMs - baseTimeMs) / 1000.0)
      .toList();
  final List<double> values = points.map((point) => point.value).toList();
  final double meanTime = meanOf(timesSec);
  final double meanValue = meanOf(values);
  final double denominator = timesSec.fold(
    0.0,
    (double sum, double value) => sum + pow(value - meanTime, 2),
  );
  if (denominator <= 1e-9) {
    return _TrendLine(interceptDeg: meanValue, slopeDegPerSec: 0.0);
  }
  final double numerator = List<double>.generate(
    points.length,
    (int index) => (timesSec[index] - meanTime) * (values[index] - meanValue),
  ).fold(0.0, (double sum, double value) => sum + value);
  final double slopeDegPerSec = numerator / denominator;
  final double interceptDeg = meanValue - slopeDegPerSec * meanTime;
  return _TrendLine(
    interceptDeg: interceptDeg,
    slopeDegPerSec: slopeDegPerSec,
  );
}

List<_ResidualPoint> _detrendWindow(List<_ResidualPoint> points) {
  if (points.isEmpty) return const <_ResidualPoint>[];
  final _TrendLine trend = _fitTrendLine(points);
  final int baseTimeMs = points.first.timeMs;
  final List<_ResidualPoint> detrended = points
      .map((_ResidualPoint point) {
        final double timeSec = (point.timeMs - baseTimeMs) / 1000.0;
        return _ResidualPoint(
          timeMs: point.timeMs,
          value: point.value - (trend.interceptDeg + trend.slopeDegPerSec * timeSec),
        );
      })
      .toList();
  final double localMedian = medianOf(
    detrended.map((point) => point.value).toList(),
  );
  return detrended
      .map(
        (_ResidualPoint point) => _ResidualPoint(
          timeMs: point.timeMs,
          value: point.value - localMedian,
        ),
      )
      .toList();
}

double _estimateAutocorrelationPeak(
  List<_ResidualPoint> points,
  List<double> values,
) {
  if (points.length < 4 || values.length < 4) return 0.0;
  final double samplePeriodSec = _medianSamplePeriodSec(points);
  if (samplePeriodSec <= 0) return 0.0;
  final int minLag = max(
    1,
    (microBreathingMinPeakDistanceMs / 1000.0 / samplePeriodSec).round(),
  );
  final int maxLag = min(
    values.length ~/ 2,
    max(
      minLag + 1,
      (microBreathingMaxPeakDistanceMs / 1000.0 / samplePeriodSec).round(),
    ),
  );
  if (maxLag <= minLag) return 0.0;
  final double mean = meanOf(values);
  double bestCorrelation = 0.0;
  for (int lag = minLag; lag <= maxLag; lag += 1) {
    double numerator = 0.0;
    double leftEnergy = 0.0;
    double rightEnergy = 0.0;
    for (int index = lag; index < values.length; index += 1) {
      final double left = values[index] - mean;
      final double right = values[index - lag] - mean;
      numerator += left * right;
      leftEnergy += left * left;
      rightEnergy += right * right;
    }
    final double denominator = sqrt(leftEnergy * rightEnergy);
    if (denominator <= 1e-9) continue;
    final double correlation = numerator / denominator;
    if (correlation > bestCorrelation) {
      bestCorrelation = correlation;
    }
  }
  return bestCorrelation.clamp(0.0, 1.0);
}

_SpectralFeature _estimateSpectralFeature(
  List<_ResidualPoint> points,
  List<double> values,
) {
  if (points.length < 8 || values.length < 8) {
    return const _SpectralFeature(
      dominantFrequencyHz: null,
      dominantPowerRatio: 0.0,
    );
  }
  final double samplePeriodSec = _medianSamplePeriodSec(points);
  if (samplePeriodSec <= 0) {
    return const _SpectralFeature(
      dominantFrequencyHz: null,
      dominantPowerRatio: 0.0,
    );
  }
  final int sampleCount = values.length;
  final double sampleRateHz = 1.0 / samplePeriodSec;
  final double totalPower = values.fold(
    0.0,
    (double sum, double value) => sum + value * value,
  );
  if (totalPower <= 1e-9) {
    return const _SpectralFeature(
      dominantFrequencyHz: null,
      dominantPowerRatio: 0.0,
    );
  }
  final int minBin = max(
    1,
    (microBreathingFrequencyHzMin * sampleCount / sampleRateHz).floor(),
  );
  final int maxBin = min(
    sampleCount ~/ 2,
    (microBreathingFrequencyHzMax * sampleCount / sampleRateHz).ceil(),
  );
  if (maxBin < minBin) {
    return const _SpectralFeature(
      dominantFrequencyHz: null,
      dominantPowerRatio: 0.0,
    );
  }
  double bestPower = 0.0;
  double? dominantFrequencyHz;
  for (int bin = minBin; bin <= maxBin; bin += 1) {
    double real = 0.0;
    double imaginary = 0.0;
    for (int index = 0; index < sampleCount; index += 1) {
      final double angle = 2 * pi * bin * index / sampleCount;
      real += values[index] * cos(angle);
      imaginary -= values[index] * sin(angle);
    }
    final double power = (real * real + imaginary * imaginary) / sampleCount;
    if (power > bestPower) {
      bestPower = power;
      dominantFrequencyHz = bin * sampleRateHz / sampleCount;
    }
  }
  return _SpectralFeature(
    dominantFrequencyHz: dominantFrequencyHz,
    dominantPowerRatio: (bestPower / totalPower).clamp(0.0, 1.0),
  );
}

List<double>? _solveLinearSystem(
  List<List<double>> matrix,
  List<double> rhs,
) {
  if (matrix.isEmpty || rhs.isEmpty || matrix.length != rhs.length) return null;
  final int size = matrix.length;
  final List<List<double>> augmented = List<List<double>>.generate(
    size,
    (int row) => <double>[...matrix[row], rhs[row]],
  );
  for (int column = 0; column < size; column += 1) {
    int pivotRow = column;
    double pivotValue = augmented[column][column].abs();
    for (int row = column + 1; row < size; row += 1) {
      final double candidate = augmented[row][column].abs();
      if (candidate > pivotValue) {
        pivotValue = candidate;
        pivotRow = row;
      }
    }
    if (pivotValue <= 1e-9) return null;
    if (pivotRow != column) {
      final List<double> temp = augmented[column];
      augmented[column] = augmented[pivotRow];
      augmented[pivotRow] = temp;
    }
    final double pivot = augmented[column][column];
    for (int entry = column; entry <= size; entry += 1) {
      augmented[column][entry] /= pivot;
    }
    for (int row = 0; row < size; row += 1) {
      if (row == column) continue;
      final double factor = augmented[row][column];
      if (factor == 0) continue;
      for (int entry = column; entry <= size; entry += 1) {
        augmented[row][entry] -= factor * augmented[column][entry];
      }
    }
  }
  return List<double>.generate(size, (int row) => augmented[row][size]);
}

_AutoregressiveFeature? _fitAutoregressiveFeature(
  List<_ResidualPoint> points,
  List<double> values, {
  int order = microBreathingAutoregressionOrder,
}) {
  if (points.length < 12 || values.length < 12) return null;
  final int effectiveOrder = min(order, values.length ~/ 3);
  if (effectiveOrder < 2) return null;
  final List<List<double>> xtx = List<List<double>>.generate(
    effectiveOrder,
    (_) => List<double>.filled(effectiveOrder, 0.0),
  );
  final List<double> xty = List<double>.filled(effectiveOrder, 0.0);
  for (int index = effectiveOrder; index < values.length; index += 1) {
    final List<double> predictors = List<double>.generate(
      effectiveOrder,
      (int lag) => values[index - lag - 1],
    );
    final double target = values[index];
    for (int row = 0; row < effectiveOrder; row += 1) {
      xty[row] += predictors[row] * target;
      for (int column = 0; column < effectiveOrder; column += 1) {
        xtx[row][column] += predictors[row] * predictors[column];
      }
    }
  }
  for (int index = 0; index < effectiveOrder; index += 1) {
    xtx[index][index] += 1e-6;
  }
  final List<double>? coefficients = _solveLinearSystem(xtx, xty);
  if (coefficients == null) return null;

  final List<double> predictionErrors = <double>[];
  for (int index = effectiveOrder; index < values.length; index += 1) {
    double predicted = 0.0;
    for (int lag = 0; lag < effectiveOrder; lag += 1) {
      predicted += coefficients[lag] * values[index - lag - 1];
    }
    predictionErrors.add(values[index] - predicted);
  }
  final double baseVariance = varianceOf(values);
  final double errorVariance = varianceOf(predictionErrors);
  final double predictionGain = baseVariance <= 1e-9
      ? 0.0
      : (1.0 - (errorVariance / baseVariance)).clamp(0.0, 1.0);

  final double samplePeriodSec = _medianSamplePeriodSec(points);
  if (samplePeriodSec <= 0) {
    return _AutoregressiveFeature(
      order: effectiveOrder,
      coefficients: coefficients,
      predictionGain: predictionGain,
      dominantFrequencyHz: null,
      peakRatio: 0.0,
    );
  }
  final List<double> spectralMagnitudes = <double>[];
  double bestMagnitude = 0.0;
  double? dominantFrequencyHz;
  for (int step = 0; step <= 96; step += 1) {
    final double frequencyHz = microBreathingFrequencyHzMin +
        (microBreathingFrequencyHzMax - microBreathingFrequencyHzMin) *
            (step / 96.0);
    final double omega = 2 * pi * frequencyHz * samplePeriodSec;
    double real = 1.0;
    double imaginary = 0.0;
    for (int lag = 0; lag < coefficients.length; lag += 1) {
      real -= coefficients[lag] * cos(omega * (lag + 1));
      imaginary += coefficients[lag] * sin(omega * (lag + 1));
    }
    final double denominator = max(1e-6, real * real + imaginary * imaginary);
    final double magnitude = 1.0 / denominator;
    spectralMagnitudes.add(magnitude);
    if (magnitude > bestMagnitude) {
      bestMagnitude = magnitude;
      dominantFrequencyHz = frequencyHz;
    }
  }
  final double medianMagnitude = spectralMagnitudes.isEmpty
      ? 0.0
      : medianOf(spectralMagnitudes);
  final double peakRatio = medianMagnitude <= 1e-9
      ? 0.0
      : bestMagnitude / medianMagnitude;

  return _AutoregressiveFeature(
    order: effectiveOrder,
    coefficients: coefficients,
    predictionGain: predictionGain,
    dominantFrequencyHz: dominantFrequencyHz,
    peakRatio: peakRatio,
  );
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

  final List<_ResidualPoint> smoothedSignal = _smoothSignalWindow(samples);
  final double localCenterDeg = medianOf(
    smoothedSignal.map((point) => point.value).toList(),
  );
  final double targetOffsetDeg = localCenterDeg - holdTargetCenterDeg;
  final _TrendLine trend = _fitTrendLine(smoothedSignal);
  final List<_ResidualPoint> detrendedResiduals = _detrendWindow(smoothedSignal);
  final List<double> residualValues = detrendedResiduals
      .map((_ResidualPoint point) => point.value)
      .toList();
  final double detrendedRms = _rootMeanSquare(residualValues);
  final double robustPeakToPeak = residualValues.isEmpty
      ? 0.0
      : percentileOf(residualValues, 0.95) - percentileOf(residualValues, 0.05);
  final double effectivePeakToPeakThreshold = max(
    0.30,
    min(peakToPeakThreshold, microBreathingPeakToPeakCapDeg),
  );
  final double effectiveRmsThreshold = max(
    microBreathingRmsFloorDeg,
    effectivePeakToPeakThreshold * 0.35,
  );
  final double effectiveProminenceThreshold = min(
    minPeakProminenceDeg,
    max(0.10, robustPeakToPeak * 0.16),
  );
  final List<_TurningPoint> turningPoints = _detectValidTurningPoints(
    points: detrendedResiduals,
    minPeakProminenceDeg: effectiveProminenceThreshold,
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
  final double autocorrelationPeak = _estimateAutocorrelationPeak(
    detrendedResiduals,
    residualValues,
  );
  final _SpectralFeature spectralFeature = _estimateSpectralFeature(
    detrendedResiduals,
    residualValues,
  );
  final _AutoregressiveFeature? autoregressiveFeature =
      _fitAutoregressiveFeature(
        detrendedResiduals,
        residualValues,
      );
  final bool amplitudeDetected =
      robustPeakToPeak >= effectivePeakToPeakThreshold ||
      detrendedRms >= effectiveRmsThreshold;
  final bool turningPointSupport =
      validTurningPointCount >= microBreathingTurningPointSupportThreshold &&
      validPeakCount > 0 &&
      validTroughCount > 0;
  final bool spectralSupport =
      spectralFeature.dominantFrequencyHz != null &&
      spectralFeature.dominantFrequencyHz! >= microBreathingFrequencyHzMin &&
      spectralFeature.dominantFrequencyHz! <= microBreathingFrequencyHzMax &&
      spectralFeature.dominantPowerRatio >=
          microBreathingDominantPowerRatioMin;
  final bool autocorrelationSupport =
      autocorrelationPeak >= microBreathingAutocorrelationPeakMin;
  final bool autoregressiveSupport =
      autoregressiveFeature != null &&
      autoregressiveFeature.dominantFrequencyHz != null &&
      autoregressiveFeature.dominantFrequencyHz! >=
          microBreathingFrequencyHzMin &&
      autoregressiveFeature.dominantFrequencyHz! <=
          microBreathingFrequencyHzMax &&
      autoregressiveFeature.peakRatio >= microBreathingArPeakRatioMin;
  return MicroBreathingDetectionResult(
    windowSec: durationMs / 1000.0,
    robustPeakToPeak: robustPeakToPeak,
    detrendedRms: detrendedRms,
    validPeakCount: validPeakCount,
    validTroughCount: validTroughCount,
    validTurningPointCount: validTurningPointCount,
    insideBandRatio: insideBandRatio,
    localCenterDeg: localCenterDeg,
    targetOffsetDeg: targetOffsetDeg,
    driftSlopeDegPerSec: trend.slopeDegPerSec,
    autocorrelationPeak: autocorrelationPeak,
    dominantFrequencyHz: spectralFeature.dominantFrequencyHz,
    dominantPowerRatio: spectralFeature.dominantPowerRatio,
    arPredictionGain: autoregressiveFeature?.predictionGain ?? 0.0,
    arDominantFrequencyHz: autoregressiveFeature?.dominantFrequencyHz,
    arPeakRatio: autoregressiveFeature?.peakRatio ?? 0.0,
    detected:
        insideBandRatio >= microBreathingInsideBandRatioMin &&
        amplitudeDetected &&
        (turningPointSupport ||
            spectralSupport ||
            (autocorrelationSupport && autoregressiveSupport)),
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
