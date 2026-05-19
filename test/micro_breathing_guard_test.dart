import 'package:dibh_demo/main.dart';
import 'package:flutter_test/flutter_test.dart';

List<HoldPhaseSignalSample> _oscillatorySamples({
  required double center,
  int count = 50,
  int spacingMs = 100,
  double amplitude = 1.0,
  bool insideBand = true,
}) {
  return List<HoldPhaseSignalSample>.generate(count, (int index) {
    final double direction = index.isEven ? 1.0 : -1.0;
    return HoldPhaseSignalSample(
      timeMs: index * spacingMs,
      angleDeltaDeg: center + (amplitude * direction),
      insideBand: insideBand,
    );
  });
}

List<HoldPhaseSignalSample> _singleArtifactSamples({required double center}) {
  return <HoldPhaseSignalSample>[
    for (int index = 0; index < 50; index += 1)
      HoldPhaseSignalSample(
        timeMs: index * 100,
        angleDeltaDeg: center + (index == 24 ? 1.8 : 0.05),
        insideBand: true,
      ),
  ];
}

void main() {
  test('detects rhythmic micro-breathing-like motion inside the hold band', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _oscillatorySamples(center: 12.0, amplitude: 1.1),
      holdTargetCenterDeg: 12.0,
      effectiveRmsThreshold: 0.4,
      effectiveVarianceThreshold: 0.2,
      effectivePeakToPeakThreshold: 1.0,
    );

    expect(result, isNotNull);
    expect(result!.insideBandRatio, greaterThanOrEqualTo(0.70));
    expect(result.zeroCrossingCount, greaterThanOrEqualTo(3));
    expect(result.derivativeSignChangeCount, greaterThanOrEqualTo(4));
    expect(result.detected, isTrue);
  });

  test('does not flag one isolated movement artifact as micro-breathing', () {
    final MicroBreathingDetectionResult? result = analyzeMicroBreathingWindow(
      samples: _singleArtifactSamples(center: 10.0),
      holdTargetCenterDeg: 10.0,
      effectiveRmsThreshold: 0.3,
      effectiveVarianceThreshold: 0.12,
      effectivePeakToPeakThreshold: 0.8,
    );

    expect(result, isNotNull);
    expect(result!.oscillatory, isFalse);
    expect(result.detected, isFalse);
  });

  test(
    'guard does not repeatedly warn for one continuous oscillation block',
    () {
      final MicroBreathingGuardState state = MicroBreathingGuardState();
      int warningCount = 0;

      for (int index = 0; index < 70; index += 1) {
        final DateTime now = DateTime(
          2026,
          5,
          18,
          10,
          0,
          0,
        ).add(Duration(milliseconds: index * 100));
        final MicroBreathingGuardUpdate update = updateMicroBreathingGuard(
          state: state,
          now: now,
          sampleTimeMs: index * 100,
          sampleAngleDeltaDeg: 15.0 + (index.isEven ? 1.0 : -1.0),
          insideBand: true,
          holdTargetCenterDeg: 15.0,
          effectiveRmsThreshold: 0.4,
          effectiveVarianceThreshold: 0.2,
          effectivePeakToPeakThreshold: 1.0,
          warningMarkerSeconds: (index * 100) / 1000.0,
        );
        if (update.triggeredWarning) {
          warningCount += 1;
        }
      }

      expect(warningCount, 1);
      expect(state.warningCountCurrentSet, 1);
    },
  );
}
