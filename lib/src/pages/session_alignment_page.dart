import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/calibration_timing_page.dart';
import 'package:dibh_demo/src/pages/final_confirmation_page.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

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
