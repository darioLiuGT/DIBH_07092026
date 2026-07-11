import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/app_shell.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/recorder_sensitivity_sheet.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

class CalibrationTimingPage extends StatefulWidget {
  const CalibrationTimingPage({
    super.key,
    required this.userInfo,
    required this.setupResult,
  });

  final UserRegistration userInfo;
  final PredeterminedSetupResult setupResult;

  @override
  State<CalibrationTimingPage> createState() => _CalibrationTimingPageState();
}

class _CalibrationTimingPageState extends State<CalibrationTimingPage> {
  static const Duration _samplePeriod = Duration(milliseconds: 10);
  static const int _requiredTrials = 3;

  final FusedAngleTracker _tracker = FusedAngleTracker();
  final FlutterTts _calibrationTts = FlutterTts();
  final TextEditingController _inhaleController = TextEditingController(
    text: '4',
  );
  final TextEditingController _holdController = TextEditingController(
    text: '4',
  );
  final TextEditingController _exhaleController = TextEditingController(
    text: '4',
  );

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSub;

  bool _isCalibrating = false;
  bool _isBenchmarkConfirmed = false;
  int _currentTrial = 1;
  int _stageSecondsRemaining = 0;
  int _inhaleSeconds = 4;
  int _holdSeconds = 4;
  int _exhaleSeconds = 4;
  String _fusionAxis = 'X';
  bool _invertFusionSign = false;
  bool _calibrationSpeechReady = false;

  CalibrationStage _stage = CalibrationStage.idle;
  DateTime? _stageStartedAt;
  final List<double> _currentInhaleSamplesDeg = [];
  final List<double> _currentHoldSamplesDeg = [];
  final List<double> _currentExhaleSamplesDeg = [];
  final List<TrialHoldStats> _trialResults = [];
  final List<double> _trialRestCenters = [];
  HoldCalibrationResult? _calibrationResult;
  FullCalibrationProfile? _savedCalibrationProfile;

  @override
  void initState() {
    super.initState();
    _fusionAxis = widget.setupResult.fusionAxis;
    _invertFusionSign = widget.setupResult.invertFusionSign;
    unawaited(_initializeCalibrationSpeech());
  }

  @override
  void dispose() {
    _inhaleController.dispose();
    _holdController.dispose();
    _exhaleController.dispose();
    unawaited(_stopSensors());
    unawaited(_calibrationTts.stop());
    super.dispose();
  }

  double get _signedAngleDeg => _tracker.signedAngleDeg(_invertFusionSign);

  RecorderSensitivitySettings? get _estimatedSensitivitySettings =>
      _calibrationResult == null
      ? null
      : RecorderSensitivitySettings.fromCalibration(_calibrationResult!);

  int _parsePositiveInt(TextEditingController controller, String label) {
    final int? parsed = int.tryParse(controller.text.trim());
    if (parsed == null || parsed <= 0) {
      throw FormatException('$label must be a positive whole number.');
    }
    return parsed;
  }

  Future<void> _initializeCalibrationSpeech() async {
    try {
      await _calibrationTts.setLanguage('en-US');
      await _calibrationTts.setSpeechRate(0.42);
      await _calibrationTts.setVolume(1.0);
      await _calibrationTts.setPitch(1.0);
      _calibrationSpeechReady = true;
    } catch (error) {
      debugPrint('Calibration TTS init failed: $error');
    }
  }

  Future<void> _announceCalibrationStage(CalibrationStage stage) async {
    final String? prompt = switch (stage) {
      CalibrationStage.inhale => 'Inhale',
      CalibrationStage.hold => 'Hold',
      CalibrationStage.exhale => 'Exhale',
      CalibrationStage.idle => null,
      CalibrationStage.complete => null,
    };
    if (prompt == null) return;

    try {
      if (!_calibrationSpeechReady) {
        await _initializeCalibrationSpeech();
      }
      await _calibrationTts.stop();
      await _calibrationTts.speak(prompt);
    } catch (error) {
      debugPrint('Calibration TTS speak failed: $error');
    }
  }

  Future<void> _startSensors() async {
    await _stopSensors();
    _accelerometerSub = accelerometerEventStream(samplingPeriod: _samplePeriod)
        .listen(
          _tracker.updateAccelerometer,
          onError: (Object error) =>
              debugPrint('Calibration accelerometer error: $error'),
          cancelOnError: true,
        );
    _gyroscopeSub = gyroscopeEventStream(samplingPeriod: _samplePeriod).listen(
      (GyroscopeEvent event) async {
        if (!_isCalibrating) return;

        _tracker.updateGyroscope(
          event: event,
          fusionAxis: _fusionAxis,
          invertSign: _invertFusionSign,
        );
        await _advanceCalibration();

        if (mounted) {
          setState(() {});
        }
      },
      onError: (Object error) =>
          debugPrint('Calibration gyroscope error: $error'),
      cancelOnError: true,
    );
  }

  Future<void> _stopSensors() async {
    await _accelerometerSub?.cancel();
    await _gyroscopeSub?.cancel();
    _accelerometerSub = null;
    _gyroscopeSub = null;
  }

  Future<void> _startCalibration() async {
    try {
      _inhaleSeconds = _parsePositiveInt(_inhaleController, 'Inhale time');
      _holdSeconds = _parsePositiveInt(_holdController, 'Hold time');
      _exhaleSeconds = _parsePositiveInt(_exhaleController, 'Exhale time');
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    _tracker.reset();
    _currentTrial = 1;
    _stage = CalibrationStage.inhale;
    _stageStartedAt = DateTime.now();
    _stageSecondsRemaining = _inhaleSeconds;
    _currentInhaleSamplesDeg.clear();
    _currentHoldSamplesDeg.clear();
    _currentExhaleSamplesDeg.clear();
    _trialResults.clear();
    _trialRestCenters.clear();
    _calibrationResult = null;
    _savedCalibrationProfile = null;
    _isBenchmarkConfirmed = false;

    setState(() {
      _isCalibrating = true;
    });

    await _startSensors();
    unawaited(_announceCalibrationStage(_stage));
  }

  String _stageTitle(CalibrationStage stage) {
    switch (stage) {
      case CalibrationStage.inhale:
        return 'Inhale';
      case CalibrationStage.hold:
        return 'Hold';
      case CalibrationStage.exhale:
        return 'Exhale';
      case CalibrationStage.complete:
        return 'Complete';
      case CalibrationStage.idle:
        return 'Idle';
    }
  }

  String _stageInstruction(CalibrationStage stage) {
    switch (stage) {
      case CalibrationStage.inhale:
        return 'Breathe in smoothly.';
      case CalibrationStage.hold:
        return 'Hold still while the app records your angle band.';
      case CalibrationStage.exhale:
        return 'Breathe out and relax.';
      case CalibrationStage.complete:
        return 'Calibration finished.';
      case CalibrationStage.idle:
        return 'Press Start Calibrate when you are ready.';
    }
  }

  List<double> _extractRestReferenceSamples({
    required List<double> inhaleSamples,
    required List<double> exhaleSamples,
  }) {
    final int inhaleCount = max(5, inhaleSamples.length ~/ 4);
    final int exhaleCount = max(5, exhaleSamples.length ~/ 3);
    final List<double> samples = <double>[];
    samples.addAll(inhaleSamples.take(inhaleCount));
    if (exhaleSamples.length <= exhaleCount) {
      samples.addAll(exhaleSamples);
    } else {
      samples.addAll(exhaleSamples.sublist(exhaleSamples.length - exhaleCount));
    }
    return samples;
  }

  Future<void> _advanceCalibration() async {
    if (!_isCalibrating || _stageStartedAt == null) return;

    final DateTime now = DateTime.now();
    final int stageDuration = switch (_stage) {
      CalibrationStage.inhale => _inhaleSeconds,
      CalibrationStage.hold => _holdSeconds,
      CalibrationStage.exhale => _exhaleSeconds,
      CalibrationStage.idle => 0,
      CalibrationStage.complete => 0,
    };

    switch (_stage) {
      case CalibrationStage.inhale:
        _currentInhaleSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.hold:
        _currentHoldSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.exhale:
        _currentExhaleSamplesDeg.add(_signedAngleDeg);
        break;
      case CalibrationStage.idle:
      case CalibrationStage.complete:
        break;
    }

    final double elapsedSeconds =
        now.difference(_stageStartedAt!).inMilliseconds / 1000.0;
    _stageSecondsRemaining = max(0, stageDuration - elapsedSeconds.ceil());
    if (elapsedSeconds < stageDuration) return;

    switch (_stage) {
      case CalibrationStage.inhale:
        _stage = CalibrationStage.hold;
        _stageStartedAt = now;
        _stageSecondsRemaining = _holdSeconds;
        _currentHoldSamplesDeg.clear();
        unawaited(_announceCalibrationStage(_stage));
        return;
      case CalibrationStage.hold:
        if (_currentHoldSamplesDeg.length < 5) {
          await _stopCalibrationWithMessage(
            'Trial $_currentTrial did not collect enough hold data.',
          );
          return;
        }
        _trialResults.add(
          TrialHoldStats(
            durationSeconds: _holdSeconds.toDouble(),
            minAngleDeg: _currentHoldSamplesDeg.reduce(min),
            maxAngleDeg: _currentHoldSamplesDeg.reduce(max),
            meanAngleDeg: meanOf(_currentHoldSamplesDeg),
            stdDevDeg: stdDevOf(_currentHoldSamplesDeg),
          ),
        );
        _stage = CalibrationStage.exhale;
        _stageStartedAt = now;
        _stageSecondsRemaining = _exhaleSeconds;
        _currentExhaleSamplesDeg.clear();
        unawaited(_announceCalibrationStage(_stage));
        return;
      case CalibrationStage.exhale:
        final List<double> restReferenceSamples = _extractRestReferenceSamples(
          inhaleSamples: _currentInhaleSamplesDeg,
          exhaleSamples: _currentExhaleSamplesDeg,
        );
        if (restReferenceSamples.length < 5) {
          await _stopCalibrationWithMessage(
            'Trial $_currentTrial did not collect enough resting data.',
          );
          return;
        }
        _trialRestCenters.add(meanOf(restReferenceSamples));
        if (_currentTrial >= _requiredTrials) {
          await _finishCalibration();
        } else {
          _currentTrial += 1;
          _stage = CalibrationStage.inhale;
          _stageStartedAt = now;
          _stageSecondsRemaining = _inhaleSeconds;
          _currentInhaleSamplesDeg.clear();
          _currentHoldSamplesDeg.clear();
          _currentExhaleSamplesDeg.clear();
          unawaited(_announceCalibrationStage(_stage));
        }
        return;
      case CalibrationStage.idle:
      case CalibrationStage.complete:
        return;
    }
  }

  Future<void> _stopCalibrationWithMessage(String message) async {
    await _stopSensors();
    await _calibrationTts.stop();
    if (!mounted) return;
    setState(() {
      _isCalibrating = false;
      _stage = CalibrationStage.idle;
      _stageSecondsRemaining = 0;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _finishCalibration() async {
    await _stopSensors();
    await _calibrationTts.stop();
    if (_trialResults.length != _requiredTrials ||
        _trialRestCenters.length != _requiredTrials) {
      await _stopCalibrationWithMessage(
        'Complete all 3 calibration trials first.',
      );
      return;
    }

    final double averageMin =
        _trialResults
            .map((trial) => trial.minAngleDeg)
            .reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageMax =
        _trialResults
            .map((trial) => trial.maxAngleDeg)
            .reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageRestCenter = meanOf(_trialRestCenters);
    final double averageStdDev =
        _trialResults.map((trial) => trial.stdDevDeg).reduce((a, b) => a + b) /
        _trialResults.length;
    final double averageWidth =
        _trialResults.map((trial) => trial.widthDeg).reduce((a, b) => a + b) /
        _trialResults.length;
    final double estimatedEntryVelocity =
        (averageWidth * 0.8 + averageStdDev * 2.4).clamp(3.5, 12.0).toDouble();
    final double estimatedReentryVelocity = max(
      estimatedEntryVelocity + 2.0,
      estimatedEntryVelocity * 1.45,
    );
    final int estimatedDropoutGraceMs =
        (180 + averageStdDev * 55 + averageWidth * 12).round().clamp(180, 420);
    final double estimatedExitVarianceMultiplier = (1.35 + averageStdDev * 0.18)
        .clamp(1.35, 2.2)
        .toDouble();

    setState(() {
      _isCalibrating = false;
      _stage = CalibrationStage.complete;
      _stageSecondsRemaining = 0;
      _isBenchmarkConfirmed = false;
      _calibrationResult = HoldCalibrationResult(
        inhaleSeconds: _inhaleSeconds,
        holdSeconds: _holdSeconds,
        exhaleSeconds: _exhaleSeconds,
        holdMinAngleDeg: averageMin,
        holdMaxAngleDeg: averageMax,
        holdEntryPaddingDeg: max(2.0, averageWidth * 0.40),
        holdExitPaddingDeg: max(3.0, averageWidth * 0.60),
        holdVarianceThresholdDeg: max(1.2, averageStdDev * 2.0 + 0.5),
        holdExitVarianceMultiplier: estimatedExitVarianceMultiplier,
        holdEntryVelocityThresholdDegS: estimatedEntryVelocity,
        holdReentryVelocityThresholdDegS: estimatedReentryVelocity,
        holdStableRequiredMs: defaultHoldStableRequiredMs,
        holdReentryStableRequiredMs: defaultHoldReentryStableRequiredMs,
        dropoutGraceMs: estimatedDropoutGraceMs,
        fusionAxis: _fusionAxis,
        invertFusionSign: _invertFusionSign,
        trials: List<TrialHoldStats>.from(_trialResults),
      );
      _savedCalibrationProfile = buildFullCalibrationProfile(
        userInfo: widget.userInfo,
        setupResult: widget.setupResult,
        calibrationResult: _calibrationResult!,
        fullCalibrationRestCenter: averageRestCenter,
      );
    });
  }

  Future<void> _openBenchmarkThresholdReview() async {
    if (_calibrationResult == null) return;

    final RecorderSensitivitySettings?
    updatedSettings = await showModalBottomSheet<RecorderSensitivitySettings>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext _) => RecorderSensitivitySheet(
        initialSettings: RecorderSensitivitySettings.fromCalibration(
          _calibrationResult!,
        ),
        calibrationResult: _calibrationResult!,
        title: 'Review Hold Settings',
        subtitle:
            'Review the personalized hold settings before moving forward. Most users only need the three simple controls.',
        applyLabel: 'Use These Hold Settings',
      ),
    );

    if (updatedSettings != null && mounted) {
      setState(() {
        _calibrationResult = _calibrationResult!.copyWith(
          holdMinAngleDeg: updatedSettings.holdMinAngleDeg,
          holdMaxAngleDeg: updatedSettings.holdMaxAngleDeg,
          holdEntryPaddingDeg: updatedSettings.holdEntryPaddingDeg,
          holdExitPaddingDeg: updatedSettings.holdExitPaddingDeg,
          holdVarianceThresholdDeg: updatedSettings.holdVarianceThresholdDeg,
          holdExitVarianceMultiplier:
              updatedSettings.holdExitVarianceMultiplier,
          holdEntryVelocityThresholdDegS:
              updatedSettings.holdEntryVelocityThresholdDegS,
          holdReentryVelocityThresholdDegS:
              updatedSettings.holdReentryVelocityThresholdDegS,
          holdStableRequiredMs: updatedSettings.holdStableRequiredMs,
          holdReentryStableRequiredMs:
              updatedSettings.holdReentryStableRequiredMs,
          dropoutGraceMs: updatedSettings.dropoutGraceMs,
        );
        _isBenchmarkConfirmed = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Benchmark thresholds updated. Please confirm them.'),
        ),
      );
    }
  }

  void _confirmBenchmarkCalibration() {
    if (_calibrationResult == null) return;
    setState(() {
      _isBenchmarkConfirmed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Benchmark calibration confirmed for Page 3.'),
      ),
    );
  }

  Future<void> _returnToPage2Baseline() async {
    final bool hasWorkToDiscard =
        _isCalibrating ||
        _trialResults.isNotEmpty ||
        _calibrationResult != null ||
        _isBenchmarkConfirmed;
    bool shouldLeave = true;
    if (hasWorkToDiscard) {
      shouldLeave =
          await showDialog<bool>(
            context: context,
            builder: (BuildContext dialogContext) {
              return AlertDialog(
                title: const Text('Return to Page 2?'),
                content: const Text(
                  'Going back to Page 2 will let you review or reset the baseline threshold setup. Any unfinished Page 3 calibration progress on this screen will be discarded.',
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
    await _stopSensors();
    await _calibrationTts.stop();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _completeInitialSetup() async {
    if (_calibrationResult == null ||
        !_isBenchmarkConfirmed ||
        _savedCalibrationProfile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Review and confirm the full calibration thresholds before starting practice.',
          ),
        ),
      );
      return;
    }

    final FullCalibrationProfile profile = _savedCalibrationProfile!;
    await CalibrationProfileStore.saveProfile(profile);
    await persistCurrentUserSession(
      userInfo: widget.userInfo,
      fallbackRegisteredAt: profile.createdAt,
    );
    final PersistedUserSession? persistedSession =
        await CurrentUserStore.loadCurrentUser();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: widget.userInfo,
          registeredAt: persistedSession?.registeredAt ?? profile.createdAt,
        ),
      ),
      (Route<dynamic> route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final RecorderSensitivitySettings? sensitivity =
        _estimatedSensitivitySettings;

    return GuidedPageScaffold(
      appBarTitle: 'Page 3: Full Calibration',
      stepLabel: 'Step 3 of 6',
      title: 'Build The Reusable Full Calibration Profile',
      subtitle:
          'Run 2 to 3 inhale-hold-exhale trials to estimate the participant-specific rest-to-hold motion pattern and the reusable hold stability model that later sessions can align to quickly.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Page 2 Baseline Summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Baseline maximum hold: ${formatSeconds(widget.setupResult.averageMaximumHoldSeconds)}',
              ),
              const SizedBox(height: 6),
              Text(
                'Practice target: ${formatSeconds(widget.setupResult.targetHoldSeconds)}'
                ' (${(widget.setupResult.targetHoldRatio * 100).toStringAsFixed(1)}%)',
              ),
              const SizedBox(height: 6),
              Text(
                'Reusable haptics: amplitude ${widget.setupResult.hapticAmplitude}, pitch ${widget.setupResult.hapticPitchHz.toStringAsFixed(1)} Hz',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _returnToPage2Baseline,
                icon: const Icon(Icons.arrow_back),
                label: const Text('Return to Page 2 / Reset Baseline Setup'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Calibration Timing',
          subtitle:
              'This page stays focused on timing the inhale, hold, and exhale stages for each calibration trial.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _inhaleController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Inhale seconds'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _holdController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Hold seconds'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _exhaleController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Exhale seconds'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _fusionAxis,
                decoration: const InputDecoration(labelText: 'Fusion axis'),
                items: const [
                  DropdownMenuItem(value: 'X', child: Text('X')),
                  DropdownMenuItem(value: 'Y', child: Text('Y')),
                  DropdownMenuItem(value: 'Z', child: Text('Z')),
                ],
                onChanged: _isCalibrating
                    ? null
                    : (String? value) {
                        if (value == null) return;
                        setState(() => _fusionAxis = value);
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invert sign'),
                value: _invertFusionSign,
                onChanged: _isCalibrating
                    ? null
                    : (bool value) {
                        setState(() => _invertFusionSign = value);
                      },
              ),
              ElevatedButton(
                onPressed: _isCalibrating ? null : _startCalibration,
                child: Text(
                  _isCalibrating ? 'Calibrating...' : 'Start Calibrate',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Live Calibration Status',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Trial',
                      value:
                          '${_currentTrial.clamp(1, _requiredTrials)} / $_requiredTrials',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricTile(
                      label: 'Stage',
                      value: _stageTitle(_stage),
                      subtitle: _isCalibrating
                          ? '$_stageSecondsRemaining s left'
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(_stageInstruction(_stage)),
              const SizedBox(height: 10),
              Text('Fused angle: ${_signedAngleDeg.toStringAsFixed(1)}°'),
            ],
          ),
        ),
        if (_trialResults.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Calibration Trial Results',
            subtitle:
                'These 3 trials are used to estimate the personalized hold-triggering benchmark.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._trialResults.asMap().entries.map((entry) {
                  final TrialHoldStats trial = entry.value;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'Trial ${entry.key + 1}: ${trial.minAngleDeg.toStringAsFixed(1)}° to '
                      '${trial.maxAngleDeg.toStringAsFixed(1)}° • std dev ${trial.stdDevDeg.toStringAsFixed(2)}°',
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
        if (_calibrationResult != null && sensitivity != null) ...[
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Review Dropout-Sensitive Parameters First',
            subtitle:
                'These settings most strongly affect whether hold is maintained or dropped during vibration triggering.',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MetricTile(
                        label: 'Micromovement buffer',
                        value: '${sensitivity.dropoutGraceMs} ms',
                        subtitle: 'Time outside hold before dropout',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MetricTile(
                        label: 'Exit padding',
                        value:
                            '${sensitivity.holdExitPaddingDeg.toStringAsFixed(2)}°',
                        subtitle: 'How far angle can drift before exit',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MetricTile(
                  label: 'Hold variance threshold',
                  value:
                      '${sensitivity.holdVarianceThresholdDeg.toStringAsFixed(2)}°',
                  subtitle:
                      'Lower values are stricter; higher values tolerate more fluctuation.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionPanel(
            title: 'Estimated Reusable Full Calibration Profile',
            subtitle:
                'These automatically estimated values will be saved as the reusable full calibration profile and reused by later quick alignment sessions.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_trialRestCenters.isNotEmpty) ...[
                  Text(
                    'Rest center: ${meanOf(_trialRestCenters).toStringAsFixed(1)}°',
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  'Hold angle range: ${_calibrationResult!.holdMinAngleDeg.toStringAsFixed(1)}° to ${_calibrationResult!.holdMaxAngleDeg.toStringAsFixed(1)}°',
                ),
                const SizedBox(height: 6),
                Text(
                  'Entry / exit padding: ${_calibrationResult!.holdEntryPaddingDeg.toStringAsFixed(2)}° / ${_calibrationResult!.holdExitPaddingDeg.toStringAsFixed(2)}°',
                ),
                const SizedBox(height: 6),
                Text(
                  'Entry / re-entry velocity: ${_calibrationResult!.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${_calibrationResult!.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
                ),
                const SizedBox(height: 6),
                Text(
                  'Variance / exit variance: ${_calibrationResult!.holdVarianceThresholdDeg.toStringAsFixed(2)}° / ${_calibrationResult!.holdExitVarianceMultiplier.toStringAsFixed(2)}x',
                ),
                const SizedBox(height: 6),
                Text(
                  'Confirm / re-entry / dropout timing: ${_calibrationResult!.holdStableRequiredMs} ms / ${_calibrationResult!.holdReentryStableRequiredMs} ms / ${_calibrationResult!.dropoutGraceMs} ms',
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openBenchmarkThresholdReview,
                        icon: const Icon(Icons.tune),
                        label: const Text('Review / Adjust'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _confirmBenchmarkCalibration,
                        child: Text(
                          _isBenchmarkConfirmed
                              ? 'Full Calibration Confirmed'
                              : 'Confirm Full Calibration',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isBenchmarkConfirmed ? _completeInitialSetup : null,
          child: const Text('Save Profile and Continue to Alignment'),
        ),
      ],
    );
  }
}
