import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/app_shell.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/predetermined_setup_page.dart';
import 'package:dibh_demo/src/pages/recorder_sensitivity_sheet.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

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

  Future<void> _goBackToPage2Baseline() async {
    bool shouldLeave = true;
    if (_isRecording) {
      shouldLeave =
          await showDialog<bool>(
            context: context,
            builder: (BuildContext dialogContext) {
              return AlertDialog(
                title: const Text('Return to Page 2?'),
                content: const Text(
                  'Returning to Page 2 will stop and discard the current unsaved recording so you can review or reset the baseline threshold setup.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Return to Page 2'),
                  ),
                ],
              );
            },
          ) ??
          false;
    }

    if (!shouldLeave || !mounted) return;

    await _resetRecorder();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PredeterminedSetupPage(userInfo: widget.userInfo),
      ),
      (Route<dynamic> route) => route.isFirst,
    );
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
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _goBackToPage2Baseline,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text(
                        'Open Page 2 / Review Or Reset Setup',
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
