import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/micro_breathing_core.dart';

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

class ParticipantDemographicSurvey {
  final DateTime completedAt;
  final String? age;
  final String? heightCm;
  final String? weightKg;
  final String? smokingStatus;
  final String? weeklyActivityLevel;
  final List<String> practicedActivities;
  final String? practicedActivitiesOther;
  final String? affectedBreastSide;
  final String? treatmentProcess;
  final List<String> treatmentHistory;
  final String? treatmentHistoryOther;
  final String? breathingOrLungConditions;
  final List<String> discomfortTriggers;
  final String? discomfortTriggersOther;
  final List<String> currentSymptoms;
  final String? dibhExperience;
  final String? clinicianInstructionsStatus;
  final List<String> clinicianInstructionDetails;
  final String? comfortableHoldEstimate;
  final int? breathHoldConfidence;
  final int? fatigueLevel;
  final int? painLevel;
  final int? shortnessOfBreathLevel;
  final int? stressLevel;
  final int? sleepQualityLevel;

  const ParticipantDemographicSurvey({
    required this.completedAt,
    this.age,
    this.heightCm,
    this.weightKg,
    this.smokingStatus,
    this.weeklyActivityLevel,
    this.practicedActivities = const <String>[],
    this.practicedActivitiesOther,
    this.affectedBreastSide,
    this.treatmentProcess,
    this.treatmentHistory = const <String>[],
    this.treatmentHistoryOther,
    this.breathingOrLungConditions,
    this.discomfortTriggers = const <String>[],
    this.discomfortTriggersOther,
    this.currentSymptoms = const <String>[],
    this.dibhExperience,
    this.clinicianInstructionsStatus,
    this.clinicianInstructionDetails = const <String>[],
    this.comfortableHoldEstimate,
    this.breathHoldConfidence,
    this.fatigueLevel,
    this.painLevel,
    this.shortnessOfBreathLevel,
    this.stressLevel,
    this.sleepQualityLevel,
  });

  ParticipantDemographicSurvey copyWith({
    DateTime? completedAt,
    Object? age = _participantFieldUnchanged,
    Object? heightCm = _participantFieldUnchanged,
    Object? weightKg = _participantFieldUnchanged,
    Object? smokingStatus = _participantFieldUnchanged,
    Object? weeklyActivityLevel = _participantFieldUnchanged,
    List<String>? practicedActivities,
    Object? practicedActivitiesOther = _participantFieldUnchanged,
    Object? affectedBreastSide = _participantFieldUnchanged,
    Object? treatmentProcess = _participantFieldUnchanged,
    List<String>? treatmentHistory,
    Object? treatmentHistoryOther = _participantFieldUnchanged,
    Object? breathingOrLungConditions = _participantFieldUnchanged,
    List<String>? discomfortTriggers,
    Object? discomfortTriggersOther = _participantFieldUnchanged,
    List<String>? currentSymptoms,
    Object? dibhExperience = _participantFieldUnchanged,
    Object? clinicianInstructionsStatus = _participantFieldUnchanged,
    List<String>? clinicianInstructionDetails,
    Object? comfortableHoldEstimate = _participantFieldUnchanged,
    Object? breathHoldConfidence = _participantFieldUnchanged,
    Object? fatigueLevel = _participantFieldUnchanged,
    Object? painLevel = _participantFieldUnchanged,
    Object? shortnessOfBreathLevel = _participantFieldUnchanged,
    Object? stressLevel = _participantFieldUnchanged,
    Object? sleepQualityLevel = _participantFieldUnchanged,
  }) {
    return ParticipantDemographicSurvey(
      completedAt: completedAt ?? this.completedAt,
      age: identical(age, _participantFieldUnchanged)
          ? this.age
          : age as String?,
      heightCm: identical(heightCm, _participantFieldUnchanged)
          ? this.heightCm
          : heightCm as String?,
      weightKg: identical(weightKg, _participantFieldUnchanged)
          ? this.weightKg
          : weightKg as String?,
      smokingStatus: identical(smokingStatus, _participantFieldUnchanged)
          ? this.smokingStatus
          : smokingStatus as String?,
      weeklyActivityLevel:
          identical(weeklyActivityLevel, _participantFieldUnchanged)
          ? this.weeklyActivityLevel
          : weeklyActivityLevel as String?,
      practicedActivities:
          practicedActivities ?? List<String>.from(this.practicedActivities),
      practicedActivitiesOther:
          identical(practicedActivitiesOther, _participantFieldUnchanged)
          ? this.practicedActivitiesOther
          : practicedActivitiesOther as String?,
      affectedBreastSide:
          identical(affectedBreastSide, _participantFieldUnchanged)
          ? this.affectedBreastSide
          : affectedBreastSide as String?,
      treatmentProcess: identical(treatmentProcess, _participantFieldUnchanged)
          ? this.treatmentProcess
          : treatmentProcess as String?,
      treatmentHistory:
          treatmentHistory ?? List<String>.from(this.treatmentHistory),
      treatmentHistoryOther:
          identical(treatmentHistoryOther, _participantFieldUnchanged)
          ? this.treatmentHistoryOther
          : treatmentHistoryOther as String?,
      breathingOrLungConditions:
          identical(breathingOrLungConditions, _participantFieldUnchanged)
          ? this.breathingOrLungConditions
          : breathingOrLungConditions as String?,
      discomfortTriggers:
          discomfortTriggers ?? List<String>.from(this.discomfortTriggers),
      discomfortTriggersOther:
          identical(discomfortTriggersOther, _participantFieldUnchanged)
          ? this.discomfortTriggersOther
          : discomfortTriggersOther as String?,
      currentSymptoms:
          currentSymptoms ?? List<String>.from(this.currentSymptoms),
      dibhExperience: identical(dibhExperience, _participantFieldUnchanged)
          ? this.dibhExperience
          : dibhExperience as String?,
      clinicianInstructionsStatus:
          identical(clinicianInstructionsStatus, _participantFieldUnchanged)
          ? this.clinicianInstructionsStatus
          : clinicianInstructionsStatus as String?,
      clinicianInstructionDetails:
          clinicianInstructionDetails ??
          List<String>.from(this.clinicianInstructionDetails),
      comfortableHoldEstimate:
          identical(comfortableHoldEstimate, _participantFieldUnchanged)
          ? this.comfortableHoldEstimate
          : comfortableHoldEstimate as String?,
      breathHoldConfidence:
          identical(breathHoldConfidence, _participantFieldUnchanged)
          ? this.breathHoldConfidence
          : breathHoldConfidence as int?,
      fatigueLevel: identical(fatigueLevel, _participantFieldUnchanged)
          ? this.fatigueLevel
          : fatigueLevel as int?,
      painLevel: identical(painLevel, _participantFieldUnchanged)
          ? this.painLevel
          : painLevel as int?,
      shortnessOfBreathLevel:
          identical(shortnessOfBreathLevel, _participantFieldUnchanged)
          ? this.shortnessOfBreathLevel
          : shortnessOfBreathLevel as int?,
      stressLevel: identical(stressLevel, _participantFieldUnchanged)
          ? this.stressLevel
          : stressLevel as int?,
      sleepQualityLevel:
          identical(sleepQualityLevel, _participantFieldUnchanged)
          ? this.sleepQualityLevel
          : sleepQualityLevel as int?,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'completedAt': completedAt.toIso8601String(),
      'age': age,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'smokingStatus': smokingStatus,
      'weeklyActivityLevel': weeklyActivityLevel,
      'practicedActivities': practicedActivities,
      'practicedActivitiesOther': practicedActivitiesOther,
      'affectedBreastSide': affectedBreastSide,
      'treatmentProcess': treatmentProcess,
      'treatmentHistory': treatmentHistory,
      'treatmentHistoryOther': treatmentHistoryOther,
      'breathingOrLungConditions': breathingOrLungConditions,
      'discomfortTriggers': discomfortTriggers,
      'discomfortTriggersOther': discomfortTriggersOther,
      'currentSymptoms': currentSymptoms,
      'dibhExperience': dibhExperience,
      'clinicianInstructionsStatus': clinicianInstructionsStatus,
      'clinicianInstructionDetails': clinicianInstructionDetails,
      'comfortableHoldEstimate': comfortableHoldEstimate,
      'breathHoldConfidence': breathHoldConfidence,
      'fatigueLevel': fatigueLevel,
      'painLevel': painLevel,
      'shortnessOfBreathLevel': shortnessOfBreathLevel,
      'stressLevel': stressLevel,
      'sleepQualityLevel': sleepQualityLevel,
    };
  }

  factory ParticipantDemographicSurvey.fromJson(Map<String, dynamic> json) {
    List<String> asStringList(String key) {
      return (json[key] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toList();
    }

    return ParticipantDemographicSurvey(
      completedAt: DateTime.parse(json['completedAt'] as String),
      age: json['age'] as String?,
      heightCm: json['heightCm'] as String?,
      weightKg: json['weightKg'] as String?,
      smokingStatus: json['smokingStatus'] as String?,
      weeklyActivityLevel: json['weeklyActivityLevel'] as String?,
      practicedActivities: asStringList('practicedActivities'),
      practicedActivitiesOther: json['practicedActivitiesOther'] as String?,
      affectedBreastSide: json['affectedBreastSide'] as String?,
      treatmentProcess: json['treatmentProcess'] as String?,
      treatmentHistory: asStringList('treatmentHistory'),
      treatmentHistoryOther: json['treatmentHistoryOther'] as String?,
      breathingOrLungConditions: json['breathingOrLungConditions'] as String?,
      discomfortTriggers: asStringList('discomfortTriggers'),
      discomfortTriggersOther: json['discomfortTriggersOther'] as String?,
      currentSymptoms: asStringList('currentSymptoms'),
      dibhExperience: json['dibhExperience'] as String?,
      clinicianInstructionsStatus:
          json['clinicianInstructionsStatus'] as String?,
      clinicianInstructionDetails: asStringList('clinicianInstructionDetails'),
      comfortableHoldEstimate: json['comfortableHoldEstimate'] as String?,
      breathHoldConfidence: json['breathHoldConfidence'] as int?,
      fatigueLevel: json['fatigueLevel'] as int?,
      painLevel: json['painLevel'] as int?,
      shortnessOfBreathLevel: json['shortnessOfBreathLevel'] as int?,
      stressLevel: json['stressLevel'] as int?,
      sleepQualityLevel: json['sleepQualityLevel'] as int?,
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
  final ParticipantDemographicSurvey? demographicSurvey;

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
    required this.demographicSurvey,
  });

  bool get hasBaselineSetup =>
      baselineStatus == 'completed' &&
      maxHoldAttemptsCompleted >= 3 &&
      baselineMaxHoldMeanSec > 0 &&
      targetHoldSec > 0;

  bool get hasBaselineProgress =>
      maxHoldAttemptsCompleted > 0 || baselineStatus == 'in_progress';

  bool get hasCompletedDemographicSurvey => demographicSurvey != null;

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
    Object? demographicSurvey = _participantFieldUnchanged,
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
      demographicSurvey:
          identical(demographicSurvey, _participantFieldUnchanged)
          ? this.demographicSurvey
          : demographicSurvey as ParticipantDemographicSurvey?,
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
      'demographicSurvey': demographicSurvey?.toJson(),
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
      demographicSurvey:
          (json['demographicSurvey'] as Map<String, dynamic>?) == null
          ? null
          : ParticipantDemographicSurvey.fromJson(
              json['demographicSurvey'] as Map<String, dynamic>,
            ),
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
