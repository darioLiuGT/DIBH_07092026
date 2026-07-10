import 'package:dibh_demo/dibh_demo.dart';
import 'package:flutter_test/flutter_test.dart';

FullCalibrationProfile _sampleProfile() {
  return FullCalibrationProfile(
    userId: 'P01',
    calibrationProfileId: 'cal_profile_1',
    createdAt: DateTime(2026, 5, 17, 9),
    baselineMaxHoldMeanSec: 24.0,
    targetHoldSec: 16.8,
    fullCalibrationRestCenter: 10.0,
    fullCalibrationHoldCenter: 30.0,
    restToHoldDelta: 20.0,
    holdBandHalfWidth: 4.0,
    holdMinRelative: 16.0,
    holdMaxRelative: 24.0,
    stabilityRmsThreshold: 1.2,
    stabilityVarianceThreshold: 1.6,
    entryVelocityThreshold: 7.0,
    exitVelocityThreshold: 11.0,
    dropoutGraceMs: 220,
    samplingRateHz: 100.0,
    signalQualitySummary: 'sample',
    fusionAxis: 'X',
    invertFusionSign: false,
    holdEntryPaddingDeg: 2.0,
    holdExitPaddingDeg: 3.0,
    holdExitVarianceMultiplier: 1.5,
    holdStableRequiredMs: 350,
    holdReentryStableRequiredMs: 120,
    preferredHapticAmplitude: 180,
    preferredHapticPitchHz: 6.0,
  );
}

List<double> _stableSamples(
  double center, {
  int count = 60,
  double wobble = 0.3,
}) {
  return List<double>.generate(
    count,
    (int index) => center + (((index % 6) - 2.5) * wobble / 3.0),
  );
}

void main() {
  test(
    'session thresholds shift with current rest center while width stays fixed',
    () {
      final FullCalibrationProfile profile = _sampleProfile();

      final SessionAlignmentOutcome outcome = SessionAlignmentEngine.evaluate(
        calibrationProfile: profile,
        userId: 'P01',
        sessionId: 'sess_1',
        day: '2026-05-17',
        studyDayIndex: 1,
        trainingIndex: 1,
        alignmentTimestamp: DateTime(2026, 5, 17, 10),
        restSamplesDeg: _stableSamples(15.0),
        anchorSamplesDeg: const <double>[],
        collectAnchorHold: false,
        validationSettings: AlignmentValidationSettings.defaultsFor(profile),
        repeatedFailureCount: 1,
      );

      expect(outcome.profile.alignmentPassed, isTrue);
      expect(outcome.profile.sessionTargetHoldCenter, closeTo(35.0, 0.3));
      expect(outcome.profile.sessionHoldMin, closeTo(31.0, 0.3));
      expect(outcome.profile.sessionHoldMax, closeTo(39.0, 0.3));
      expect(
        outcome.profile.sessionHoldMax! - outcome.profile.sessionHoldMin!,
        closeTo(profile.holdBandHalfWidth * 2.0, 0.001),
      );
    },
  );

  test('quick alignment fails when anchor hold RMS is too high', () {
    final FullCalibrationProfile profile = _sampleProfile();
    final List<double> unstableAnchor = List<double>.generate(
      60,
      (int index) => index.isEven ? 22.0 : 38.0,
    );

    final SessionAlignmentOutcome outcome = SessionAlignmentEngine.evaluate(
      calibrationProfile: profile,
      userId: 'P01',
      sessionId: 'sess_2',
      day: '2026-05-17',
      studyDayIndex: 1,
      trainingIndex: 1,
      alignmentTimestamp: DateTime(2026, 5, 17, 10, 5),
      restSamplesDeg: _stableSamples(10.0),
      anchorSamplesDeg: unstableAnchor,
      collectAnchorHold: true,
      validationSettings: AlignmentValidationSettings.defaultsFor(profile),
      repeatedFailureCount: 1,
    );

    expect(outcome.profile.alignmentPassed, isFalse);
    expect(outcome.profile.alignmentFailureReason, 'anchor_hold_unstable');
  });

  test('quick alignment fails when anchor delta is far from saved delta', () {
    final FullCalibrationProfile profile = _sampleProfile();

    final SessionAlignmentOutcome outcome = SessionAlignmentEngine.evaluate(
      calibrationProfile: profile,
      userId: 'P01',
      sessionId: 'sess_3',
      day: '2026-05-17',
      studyDayIndex: 1,
      trainingIndex: 1,
      alignmentTimestamp: DateTime(2026, 5, 17, 10, 10),
      restSamplesDeg: _stableSamples(10.0),
      anchorSamplesDeg: _stableSamples(50.0, wobble: 0.2),
      collectAnchorHold: true,
      validationSettings: AlignmentValidationSettings.defaultsFor(profile),
      repeatedFailureCount: 1,
    );

    expect(outcome.profile.alignmentPassed, isFalse);
    expect(
      outcome.profile.alignmentFailureReason,
      'rest_to_hold_delta_too_large',
    );
  });

  test(
    'successful quick alignment produces session-specific practice thresholds',
    () {
      final FullCalibrationProfile profile = _sampleProfile();

      final SessionAlignmentOutcome outcome = SessionAlignmentEngine.evaluate(
        calibrationProfile: profile,
        userId: 'P01',
        sessionId: 'sess_4',
        day: '2026-05-17',
        studyDayIndex: 2,
        trainingIndex: 2,
        alignmentTimestamp: DateTime(2026, 5, 17, 11),
        restSamplesDeg: _stableSamples(12.0),
        anchorSamplesDeg: _stableSamples(31.8, wobble: 0.25),
        collectAnchorHold: true,
        validationSettings: AlignmentValidationSettings.defaultsFor(profile),
        repeatedFailureCount: 1,
      );

      final HoldCalibrationResult sessionCalibration =
          buildSessionCalibrationResult(
            calibrationProfile: profile,
            alignmentProfile: outcome.profile,
          );

      expect(outcome.profile.alignmentPassed, isTrue);
      expect(
        sessionCalibration.holdMinAngleDeg,
        closeTo(outcome.profile.sessionHoldMin!, 0.001),
      );
      expect(
        sessionCalibration.holdMaxAngleDeg,
        closeTo(outcome.profile.sessionHoldMax!, 0.001),
      );
    },
  );

  test(
    'full calibration profile can still build a reusable session calibration',
    () {
      const UserRegistration userInfo = UserRegistration(
        name: 'Dario',
        participantId: 'P01',
      );
      const PredeterminedSetupResult setupResult = PredeterminedSetupResult(
        averageMaximumHoldSeconds: 24.0,
        targetHoldRatio: 0.7,
        targetHoldSeconds: 16.8,
        hapticAmplitude: 180,
        hapticPitchHz: 6.0,
        hapticPulsePeriodMs: 167,
        fusionAxis: 'X',
        invertFusionSign: false,
        trials: <MaximumHoldTrialResult>[
          MaximumHoldTrialResult(durationSeconds: 23.5),
          MaximumHoldTrialResult(durationSeconds: 24.2),
          MaximumHoldTrialResult(durationSeconds: 24.3),
        ],
      );
      const HoldCalibrationResult calibrationResult = HoldCalibrationResult(
        inhaleSeconds: 4,
        holdSeconds: 4,
        exhaleSeconds: 4,
        holdMinAngleDeg: 26.0,
        holdMaxAngleDeg: 34.0,
        holdEntryPaddingDeg: 2.0,
        holdExitPaddingDeg: 3.0,
        holdVarianceThresholdDeg: 1.2,
        holdExitVarianceMultiplier: 1.5,
        holdEntryVelocityThresholdDegS: 7.0,
        holdReentryVelocityThresholdDegS: 11.0,
        holdStableRequiredMs: 350,
        holdReentryStableRequiredMs: 120,
        dropoutGraceMs: 220,
        fusionAxis: 'X',
        invertFusionSign: false,
        trials: <TrialHoldStats>[
          TrialHoldStats(
            durationSeconds: 4,
            minAngleDeg: 26.0,
            maxAngleDeg: 34.0,
            meanAngleDeg: 30.0,
            stdDevDeg: 0.8,
          ),
          TrialHoldStats(
            durationSeconds: 4,
            minAngleDeg: 25.8,
            maxAngleDeg: 34.2,
            meanAngleDeg: 30.1,
            stdDevDeg: 0.9,
          ),
          TrialHoldStats(
            durationSeconds: 4,
            minAngleDeg: 26.1,
            maxAngleDeg: 33.9,
            meanAngleDeg: 30.0,
            stdDevDeg: 0.85,
          ),
        ],
      );

      final FullCalibrationProfile profile = buildFullCalibrationProfile(
        userInfo: userInfo,
        setupResult: setupResult,
        calibrationResult: calibrationResult,
        fullCalibrationRestCenter: 10.0,
      );
      final SessionAlignmentProfile alignment =
          buildFullRecalibrationAlignmentProfile(
            userInfo: userInfo,
            calibrationProfile: profile,
            trainingIndex: 1,
          );
      final HoldCalibrationResult sessionCalibration =
          buildSessionCalibrationResult(
            calibrationProfile: profile,
            alignmentProfile: alignment,
            calibrationTemplate: calibrationResult,
          );

      expect(alignment.thresholdSource, 'full_recalibration');
      expect(
        sessionCalibration.holdMinAngleDeg,
        closeTo(
          profile.fullCalibrationHoldCenter - profile.holdBandHalfWidth,
          0.001,
        ),
      );
      expect(
        sessionCalibration.holdMaxAngleDeg,
        closeTo(
          profile.fullCalibrationHoldCenter + profile.holdBandHalfWidth,
          0.001,
        ),
      );
    },
  );
}
