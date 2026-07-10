import 'package:dibh_demo/src/core/micro_breathing_core.dart';
import 'package:dibh_demo/src/core/models.dart';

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
