import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/predetermined_setup_page.dart';
import 'package:dibh_demo/src/pages/recorder_sensitivity_sheet.dart';
import 'package:dibh_demo/src/pages/recorder_views.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

class FinalConfirmationPage extends StatefulWidget {
  const FinalConfirmationPage({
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
  State<FinalConfirmationPage> createState() => _FinalConfirmationPageState();
}

class _FinalConfirmationPageState extends State<FinalConfirmationPage> {
  late HoldCalibrationResult _calibrationResult;
  late PredeterminedSetupResult _setupResult;
  late SessionAlignmentProfile _alignmentProfile;
  late final FullCalibrationProfile _calibrationProfile;
  late final TextEditingController _averageController;
  late final TextEditingController _ratioController;
  late final TextEditingController _targetController;
  late final TextEditingController _amplitudeController;
  late final TextEditingController _pitchController;
  bool _isSyncingTarget = false;
  bool _isSyncingRatio = false;

  @override
  void initState() {
    super.initState();
    _calibrationResult = widget.calibrationResult;
    _setupResult = widget.setupResult;
    _alignmentProfile = widget.alignmentProfile;
    _calibrationProfile = widget.calibrationProfile;
    _averageController = TextEditingController(
      text: widget.setupResult.averageMaximumHoldSeconds.toStringAsFixed(2),
    );
    _ratioController = TextEditingController(
      text: (widget.setupResult.targetHoldRatio * 100).toStringAsFixed(1),
    );
    _targetController = TextEditingController(
      text: widget.setupResult.targetHoldSeconds.toStringAsFixed(2),
    );
    _amplitudeController = TextEditingController(
      text: widget.setupResult.hapticAmplitude.toString(),
    );
    _pitchController = TextEditingController(
      text: widget.setupResult.hapticPitchHz.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    _averageController.dispose();
    _ratioController.dispose();
    _targetController.dispose();
    _amplitudeController.dispose();
    _pitchController.dispose();
    super.dispose();
  }

  double? _currentAverageMaximumSeconds() {
    final double? parsed = double.tryParse(_averageController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  double? _currentTargetRatio() {
    final double? percent = double.tryParse(_ratioController.text.trim());
    if (percent == null || percent <= 0) return null;
    return (percent / 100.0).clamp(0.05, 1.5).toDouble();
  }

  double? _currentTargetHoldSeconds() {
    final double? parsed = double.tryParse(_targetController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  void _syncAlignmentThresholdsWithCalibration() {
    final double center =
        (_calibrationResult.holdMinAngleDeg +
            _calibrationResult.holdMaxAngleDeg) /
        2.0;
    _alignmentProfile = _alignmentProfile.copyWith(
      sessionTargetHoldCenter: center,
      sessionHoldMin: _calibrationResult.holdMinAngleDeg,
      sessionHoldMax: _calibrationResult.holdMaxAngleDeg,
    );
  }

  void _syncTargetDurationFromRatio() {
    final double? average = _currentAverageMaximumSeconds();
    final double? ratio = _currentTargetRatio();
    if (average == null || ratio == null) return;
    _isSyncingTarget = true;
    _targetController.text = (average * ratio).toStringAsFixed(2);
    _isSyncingTarget = false;
  }

  void _syncRatioFromTargetDuration() {
    if (_isSyncingTarget) return;
    final double? average = _currentAverageMaximumSeconds();
    final double? target = _currentTargetHoldSeconds();
    if (average == null || average <= 0 || target == null) return;
    _isSyncingRatio = true;
    _ratioController.text = ((target / average) * 100.0).toStringAsFixed(1);
    _isSyncingRatio = false;
  }

  Future<void> _openBenchmarkThresholdReview() async {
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
          _calibrationResult,
        ),
        calibrationResult: _calibrationResult,
        title: 'Final Hold Settings',
        subtitle:
            'Make any last hold-setting adjustments here before formal recording.',
        applyLabel: 'Apply Final Hold Settings',
      ),
    );

    if (updatedSettings != null && mounted) {
      setState(() {
        _calibrationResult = _calibrationResult.copyWith(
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
        _setupResult = _setupResult.copyWith(
          fusionAxis: _calibrationResult.fusionAxis,
          invertFusionSign: _calibrationResult.invertFusionSign,
        );
        _syncAlignmentThresholdsWithCalibration();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Final benchmark thresholds updated.')),
      );
    }
  }

  bool _applyFinalAdjustments({bool showFeedback = true}) {
    try {
      final double averageMaximumSeconds = parsePositiveDouble(
        _averageController.text,
      );
      final double targetHoldSeconds = parsePositiveDouble(
        _targetController.text,
      );
      final double targetRatio =
          _currentTargetRatio() ?? (targetHoldSeconds / averageMaximumSeconds);
      final int amplitude = parseIntInRange(
        _amplitudeController.text,
        min: 1,
        max: 255,
      );
      final double pitchHz = parsePositiveDouble(_pitchController.text);

      setState(() {
        _setupResult = _setupResult.copyWith(
          averageMaximumHoldSeconds: averageMaximumSeconds,
          targetHoldRatio: targetRatio,
          targetHoldSeconds: targetHoldSeconds,
          hapticAmplitude: amplitude,
          hapticPitchHz: pitchHz,
          hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(pitchHz),
          fusionAxis: _calibrationResult.fusionAxis,
          invertFusionSign: _calibrationResult.invertFusionSign,
        );
        _syncAlignmentThresholdsWithCalibration();
      });

      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Final confirmation settings updated.')),
        );
      }
      return true;
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return false;
    }
  }

  void _goToRecorder() {
    if (!_applyFinalAdjustments(showFeedback: false)) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RecorderPage(
          userInfo: widget.userInfo,
          setupResult: _setupResult,
          calibrationResult: _calibrationResult,
          calibrationProfile: _calibrationProfile,
          alignmentProfile: _alignmentProfile,
        ),
      ),
    );
  }

  Future<void> _goBackToPage2Baseline() async {
    final bool shouldLeave =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) {
            return AlertDialog(
              title: const Text('Return to Page 2?'),
              content: const Text(
                'This will reopen the baseline maximum-hold page so you can review or reset the threshold setup. You can come forward again after confirming Page 2.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Open Page 2'),
                ),
              ],
            );
          },
        ) ??
        false;
    if (!shouldLeave || !mounted) return;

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
    return GuidedPageScaffold(
      appBarTitle: 'Final Confirmation',
      stepLabel: 'Step 5 of 6',
      title: 'Confirm The Full Recording Setup',
      subtitle:
          'Review the shifted session thresholds, maximum-hold results, and vibration-triggering setup one final time before formal data collection.',
      userInfo: widget.userInfo,
      children: [
        SectionPanel(
          title: 'Pre-Session Alignment Summary',
          subtitle:
              'These are the session-specific thresholds produced by the quick alignment check. Recorder will use these values unless you adjust them here.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profile used: ${_alignmentProfile.calibrationProfileIdUsed}',
              ),
              const SizedBox(height: 6),
              Text(
                'Alignment passed: ${_alignmentProfile.alignmentPassed ? 'Yes' : 'No'}',
              ),
              const SizedBox(height: 6),
              Text(
                'Current rest center: ${_alignmentProfile.currentRestCenter.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Current short-hold center: ${_alignmentProfile.currentAnchorHoldCenter?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Current rest-to-hold delta: ${_alignmentProfile.currentRestToHoldDelta?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Session hold range: ${_alignmentProfile.sessionHoldMin?.toStringAsFixed(2) ?? '--'}° to ${_alignmentProfile.sessionHoldMax?.toStringAsFixed(2) ?? '--'}°',
              ),
              const SizedBox(height: 6),
              Text('Threshold source: ${_alignmentProfile.thresholdSource}'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Page 3 Full Calibration Thresholds',
          subtitle:
              'These settings most directly affect hold dropout and vibration triggering. You can still adjust them here before entering Page 4.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hold angle range: ${_calibrationResult.holdMinAngleDeg.toStringAsFixed(1)}° to ${_calibrationResult.holdMaxAngleDeg.toStringAsFixed(1)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Dropout buffer / exit padding: ${_calibrationResult.dropoutGraceMs} ms / ${_calibrationResult.holdExitPaddingDeg.toStringAsFixed(2)}°',
              ),
              const SizedBox(height: 6),
              Text(
                'Variance / exit variance: ${_calibrationResult.holdVarianceThresholdDeg.toStringAsFixed(2)}° / ${_calibrationResult.holdExitVarianceMultiplier.toStringAsFixed(2)}x',
              ),
              const SizedBox(height: 6),
              Text(
                'Entry / re-entry velocity: ${_calibrationResult.holdEntryVelocityThresholdDegS.toStringAsFixed(1)}°/s / ${_calibrationResult.holdReentryVelocityThresholdDegS.toStringAsFixed(1)}°/s',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _calibrationResult.fusionAxis,
                decoration: const InputDecoration(labelText: 'Fusion axis'),
                items: const [
                  DropdownMenuItem(value: 'X', child: Text('X')),
                  DropdownMenuItem(value: 'Y', child: Text('Y')),
                  DropdownMenuItem(value: 'Z', child: Text('Z')),
                ],
                onChanged: (String? value) {
                  if (value == null) return;
                  setState(() {
                    _calibrationResult = _calibrationResult.copyWith(
                      fusionAxis: value,
                    );
                    _setupResult = _setupResult.copyWith(fusionAxis: value);
                  });
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invert sign'),
                value: _calibrationResult.invertFusionSign,
                onChanged: (bool value) {
                  setState(() {
                    _calibrationResult = _calibrationResult.copyWith(
                      invertFusionSign: value,
                    );
                    _setupResult = _setupResult.copyWith(
                      invertFusionSign: value,
                    );
                  });
                },
              ),
              OutlinedButton.icon(
                onPressed: _openBenchmarkThresholdReview,
                icon: const Icon(Icons.tune),
                label: const Text('Adjust Hold Settings'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Page 2 Baseline Maximum Hold',
          subtitle:
              'You can still override the computed maximum duration and target values for this session before Page 4 starts.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _goBackToPage2Baseline,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Open Page 2 / Review Or Reset Setup'),
              ),
              const SizedBox(height: 12),
              ..._setupResult.trials.asMap().entries.map(
                (MapEntry<int, MaximumHoldTrialResult> entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Trial ${entry.key + 1}: ${formatSeconds(entry.value.durationSeconds)}',
                  ),
                ),
              ),
              const Divider(height: 24),
              TextField(
                controller: _averageController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  _syncTargetDurationFromRatio();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Average maximum duration (seconds)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ratioController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingRatio) return;
                  _syncTargetDurationFromRatio();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Target ratio (%)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _targetController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_isSyncingTarget) return;
                  _syncRatioFromTargetDuration();
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Target duration (seconds)',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionPanel(
          title: 'Haptic / Vibration Triggering Setup',
          subtitle:
              'These final values are what Page 4 will use for haptic vibration and tone timing.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _amplitudeController,
                keyboardType: TextInputType.number,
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
                decoration: const InputDecoration(
                  labelText: 'Haptic / tone pitch (Hz)',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _applyFinalAdjustments,
                child: const Text('Apply Final Adjustments'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _goToRecorder,
                child: const Text('Confirm and Open Page 4 Recorder'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
