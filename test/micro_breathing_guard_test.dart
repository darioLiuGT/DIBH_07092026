import 'dart:math';

import 'package:dibh_demo/dibh_demo.dart';
import 'package:flutter_test/flutter_test.dart';

List<HoldPhaseSignalSample> _flatHoldSamples({
  required double center,
  int count = 70,
  int spacingMs = 100,
  double jitter = 0.01,
}) {
  return List<HoldPhaseSignalSample>.generate(count, (int index) {
    final double noise = index.isEven ? jitter : -jitter;
    return HoldPhaseSignalSample(
      timeMs: index * spacingMs,
      angleDeltaDeg: center + noise,
      insideBand: true,
    );
  });
}

List<HoldPhaseSignalSample> _singleSpikeSamples({required double center}) {
  return <HoldPhaseSignalSample>[
    for (int index = 0; index < 70; index += 1)
      HoldPhaseSignalSample(
        timeMs: index * 100,
        angleDeltaDeg: center + (index == 32 ? 1.3 : 0.02),
        insideBand: true,
      ),
  ];
}

List<HoldPhaseSignalSample> _driftSamples({required double center}) {
  return <HoldPhaseSignalSample>[
    for (int index = 0; index < 70; index += 1)
      HoldPhaseSignalSample(
        timeMs: index * 100,
        angleDeltaDeg: center + ((index / 69.0) * 0.6 - 0.3),
        insideBand: true,
      ),
  ];
}

List<HoldPhaseSignalSample> _oscillationSamples({
  required double center,
  int count = 70,
  int spacingMs = 100,
  double amplitude = 0.45,
  double periodMs = 900,
  bool insideBand = true,
}) {
  return List<HoldPhaseSignalSample>.generate(count, (int index) {
    final double timeMs = index * spacingMs.toDouble();
    final double radians = (timeMs / periodMs) * 2 * pi;
    return HoldPhaseSignalSample(
      timeMs: timeMs.round(),
      angleDeltaDeg: center + amplitude * sin(radians),
      insideBand: insideBand,
    );
  });
}

void main() {
  test('stable flat hold does not trigger micro-breathing detection', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _flatHoldSamples(center: 12.0),
      holdTargetCenterDeg: 12.0,
      minPeakProminenceDeg: 0.10,
      peakToPeakThreshold: 0.30,
    );

    expect(result, isNotNull);
    expect(result!.validTurningPointCount, lessThan(5));
    expect(result.detected, isFalse);
  });

  test('one isolated spike does not trigger the peak trough detector', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _singleSpikeSamples(center: 10.0),
      holdTargetCenterDeg: 10.0,
      minPeakProminenceDeg: 0.10,
      peakToPeakThreshold: 0.30,
    );

    expect(result, isNotNull);
    expect(result!.validTurningPointCount, lessThan(5));
    expect(result.detected, isFalse);
  });

  test('slow drift does not trigger without repeated peaks and troughs', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _driftSamples(center: 8.0),
      holdTargetCenterDeg: 8.0,
      minPeakProminenceDeg: 0.10,
      peakToPeakThreshold: 0.30,
    );

    expect(result, isNotNull);
    expect(result!.robustPeakToPeak, greaterThan(0.0));
    expect(result.validTurningPointCount, lessThan(5));
    expect(result.detected, isFalse);
  });

  test('repeated oscillation inside the hold band triggers warning', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _oscillationSamples(center: 14.0),
      holdTargetCenterDeg: 14.0,
      minPeakProminenceDeg: 0.10,
      peakToPeakThreshold: 0.30,
    );

    expect(result, isNotNull);
    expect(result!.insideBandRatio, greaterThanOrEqualTo(0.70));
    expect(result.validPeakCount, greaterThan(0));
    expect(result.validTroughCount, greaterThan(0));
    expect(result.validTurningPointCount, greaterThanOrEqualTo(5));
    expect(result.robustPeakToPeak, greaterThanOrEqualTo(0.30));
    expect(result.detected, isTrue);
  });

  test('continuous oscillation only creates one warning during cooldown', () {
    final MicroBreathingGuardState state = MicroBreathingGuardState();
    int warningCount = 0;
    final DateTime start = DateTime(2026, 5, 19, 10, 0, 0);

    for (int index = 0; index < 90; index += 1) {
      final DateTime now = start.add(Duration(milliseconds: index * 100));
      final double radians = ((index * 100) / 900.0) * 2 * pi;
      final MicroBreathingGuardUpdate update = updateMicroBreathingGuard(
        state: state,
        now: now,
        sampleTimeMs: index * 100,
        sampleAngleDeltaDeg: 16.0 + 0.45 * sin(radians),
        insideBand: true,
        holdTargetCenterDeg: 16.0,
        minPeakProminenceDeg: 0.10,
        peakToPeakThreshold: 0.30,
        warningMarkerSeconds: (index * 100) / 1000.0,
      );
      if (update.triggeredWarning) {
        warningCount += 1;
      }
    }

    expect(warningCount, 1);
    expect(state.warningCountCurrentSet, 1);
  });
}
