import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/calibration_timing_page.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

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
    if (warningCount >= microBreathingWarningLimit){
      await _pauseBaselineForRedoRequired();
      return;
    }

    _baselineAttemptPhase = BaselineAttemptPhase.microBreathingWarning;
    _statusMessage = 
      'Repeated small breathing-like movement detected. Please keep holding still.'; 

    await playMicroBreathingWarningFeedback();
    _refreshLiveMonitorMetrics(force: true); 
  }

  Future<void> _pauseBaselineForRedoRequired() async {
    if (_baselineMicroBreathing.redoRequired) return;

    final int redoTrialNumber = _nextTrialNumber;

    _baselineMicroBreathing.redoRequired = true;
    _baselineMicroBreathing.redoReason = "micro_breathing_like_motion";

    await _stopCurrentAttempt(
      keepForReview: false,
      statusMessage:
          'Baseline attempt paused due to repeated small breathing-like movement. Please redo the attempt.',
      
    );

    await _playCriticalBaselineWarningHaptics();

    _baselineAttemptPhase = BaselineAttemptPhase.redoRequired;
    _currentAttemptStartedAt = null;
    _pendingTrialNumber = null;
    _pendingMeasuredDurationSeconds = null;
    _trialReviewController.clear();

    _statusMessage =
        'Repeated small breathing-like movement detected. Please redo the attempt.';

    if (!mounted) return;
    setState(() {});
    

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Redo Required'),
          content: const Text(
            'We detected repeated small breathing-like movements during the hold. This can make the result inaccurate and may make the hold less comfortable. Please rest briefly and redo the same trial.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
    if (!mounted) return;

    await _warningTone.stopStabilityWarningLoop();
    await _haptics.stop();
    _baselineMicroBreathing.resetForNewSet();
    _baselineAttemptPhase = BaselineAttemptPhase.idle;
    _statusMessage =
        'Trial $redoTrialNumber stopped after repeated stability warnings. Rest briefly and start Trial $redoTrialNumber again when you are ready.';
    _refreshLiveMonitorMetrics(force: true);
    setState(() {});
  }

  Future<void> _playCriticalBaselineWarningHaptics() async {
    await _warningTone.stopStabilityWarningLoop();

    for (int i = 0; i < 3; i += 1){
      await _haptics.preview(
        amplitude: 255,
        pitchHz: 0,
        
      );

      if(i < 2){
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
    }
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
    Color? overlayColor;
    double overlayOpacity = 0.0;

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

    if (_baselineAttemptPhase == BaselineAttemptPhase.microBreathingWarning) {
      overlayColor = const Color(0xFFF59E0B);
      overlayOpacity = 0.20;
    } else if (_baselineAttemptPhase == BaselineAttemptPhase.redoRequired) {
      overlayColor = const Color(0xFFDC2626);
      overlayOpacity = 0.28;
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
        overlayColor: overlayColor,
        overlayOpacity: overlayOpacity,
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
            SheetNumberField(
              controller: _holdStableController,
              label: 'Hold confirm time (ms)',
              helper:
                  'How long the signal must stay stable before a trial starts.',
            ),
            SheetNumberField(
              controller: _holdExitController,
              label: 'Exit confirm time (ms)',
              helper:
                  'How long the signal must stay outside hold before the trial ends.',
            ),
            SheetNumberField(
              controller: _entryVelocityController,
              label: 'Entry velocity threshold (deg/s)',
              helper:
                  'Lower values require a calmer, more stable hold to begin.',
            ),
            SheetNumberField(
              controller: _varianceController,
              label: 'Entry variance threshold (deg)',
              helper:
                  'Lower values require less angle fluctuation before hold starts.',
            ),
            SheetNumberField(
              controller: _directionalExitDeltaController,
              label: 'Directional exit delta (deg)',
              helper:
                  'How far the live angle can drift away from the hold center before exhale-like departure starts ending the trial.',
            ),
            SheetNumberField(
              controller: _directionalExitVelocityController,
              label: 'Directional exit velocity (deg/s)',
              helper:
                  'How strong the away-from-hold motion must be before the trial ends early.',
            ),
            SheetNumberField(
              controller: _bandFloorController,
              label: 'Minimum hold band tolerance (deg)',
              helper: 'The smallest hold band allowed once a trial starts.',
            ),
            SheetNumberField(
              controller: _bandMultiplierController,
              label: 'Hold band variance multiplier',
              helper: 'Scales the active hold band from the live variance.',
            ),
            SheetNumberField(
              controller: _bandOffsetController,
              label: 'Hold band offset (deg)',
              helper: 'Extra buffer added to the active hold band.',
            ),
            SheetNumberField(
              controller: _varianceFloorController,
              label: 'Minimum active variance limit (deg)',
              helper:
                  'The smallest allowed fluctuation once a trial is active.',
            ),
            SheetNumberField(
              controller: _varianceMultiplierController,
              label: 'Active variance multiplier',
              helper:
                  'Scales the allowed in-trial variance from the live variance.',
            ),
            SheetNumberField(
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
