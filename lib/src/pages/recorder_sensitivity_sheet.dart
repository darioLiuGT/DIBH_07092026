import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

class RecorderSensitivitySheet extends StatefulWidget {
  final RecorderSensitivitySettings initialSettings;
  final HoldCalibrationResult calibrationResult;
  final String title;
  final String subtitle;
  final String applyLabel;

  const RecorderSensitivitySheet({
    super.key,
    required this.initialSettings,
    required this.calibrationResult,
    this.title = 'Adjust Hold Settings',
    this.subtitle =
        'Use the simple controls below to decide how tightly the app should detect your breath hold. Advanced settings are optional.',
    this.applyLabel = 'Apply',
  });

  @override
  State<RecorderSensitivitySheet> createState() =>
      _RecorderSensitivitySheetState();
}

class _RecorderSensitivitySheetState extends State<RecorderSensitivitySheet> {
  late final RecorderSensitivitySettings _calibrationDefaults;
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late final TextEditingController _entryPaddingController;
  late final TextEditingController _exitPaddingController;
  late final TextEditingController _varianceController;
  late final TextEditingController _exitVarianceController;
  late final TextEditingController _entryVelocityController;
  late final TextEditingController _reentryVelocityController;
  late final TextEditingController _holdStableController;
  late final TextEditingController _reentryStableController;
  late final TextEditingController _dropoutGraceController;
  late SimpleHoldLevel _holdRangeLevel;
  late SimpleHoldLevel _motionSensitivityLevel;
  late AlertDelayLevel _alertDelayLevel;
  HoldSensitivityPreset? _selectedPreset;
  bool _advancedExpanded = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _calibrationDefaults = RecorderSensitivitySettings.fromCalibration(
      widget.calibrationResult,
    );
    _minController = TextEditingController();
    _maxController = TextEditingController();
    _entryPaddingController = TextEditingController();
    _exitPaddingController = TextEditingController();
    _varianceController = TextEditingController();
    _exitVarianceController = TextEditingController();
    _entryVelocityController = TextEditingController();
    _reentryVelocityController = TextEditingController();
    _holdStableController = TextEditingController();
    _reentryStableController = TextEditingController();
    _dropoutGraceController = TextEditingController();
    _syncControllersFromSettings(widget.initialSettings);
    _syncSimpleSelections(widget.initialSettings);
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    _entryPaddingController.dispose();
    _exitPaddingController.dispose();
    _varianceController.dispose();
    _exitVarianceController.dispose();
    _entryVelocityController.dispose();
    _reentryVelocityController.dispose();
    _holdStableController.dispose();
    _reentryStableController.dispose();
    _dropoutGraceController.dispose();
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

  void _syncControllersFromSettings(RecorderSensitivitySettings settings) {
    _minController.text = settings.holdMinAngleDeg.toStringAsFixed(2);
    _maxController.text = settings.holdMaxAngleDeg.toStringAsFixed(2);
    _entryPaddingController.text = settings.holdEntryPaddingDeg.toStringAsFixed(
      2,
    );
    _exitPaddingController.text = settings.holdExitPaddingDeg.toStringAsFixed(
      2,
    );
    _varianceController.text = settings.holdVarianceThresholdDeg
        .toStringAsFixed(2);
    _exitVarianceController.text = settings.holdExitVarianceMultiplier
        .toStringAsFixed(2);
    _entryVelocityController.text = settings.holdEntryVelocityThresholdDegS
        .toStringAsFixed(1);
    _reentryVelocityController.text = settings.holdReentryVelocityThresholdDegS
        .toStringAsFixed(1);
    _holdStableController.text = settings.holdStableRequiredMs.toString();
    _reentryStableController.text = settings.holdReentryStableRequiredMs
        .toString();
    _dropoutGraceController.text = settings.dropoutGraceMs.toString();
  }

  SimpleHoldLevel _nearestHoldLevel(
    double value,
    double Function(SimpleHoldLevel level) selector,
  ) {
    SimpleHoldLevel best = SimpleHoldLevel.balanced;
    double smallestDelta = double.infinity;
    for (final SimpleHoldLevel level in SimpleHoldLevel.values) {
      final double delta = (selector(level) - value).abs();
      if (delta < smallestDelta) {
        smallestDelta = delta;
        best = level;
      }
    }
    return best;
  }

  AlertDelayLevel _nearestAlertDelayLevel(int value) {
    AlertDelayLevel best = AlertDelayLevel.normal;
    int smallestDelta = 1 << 30;
    for (final AlertDelayLevel level in AlertDelayLevel.values) {
      final int delta = (level.dropoutGraceMs - value).abs();
      if (delta < smallestDelta) {
        smallestDelta = delta;
        best = level;
      }
    }
    return best;
  }

  HoldSensitivityPreset? _matchingPreset({
    required SimpleHoldLevel holdRange,
    required SimpleHoldLevel motionSensitivity,
    required AlertDelayLevel alertDelay,
  }) {
    for (final HoldSensitivityPreset preset in HoldSensitivityPreset.values) {
      if (preset.holdRange == holdRange &&
          preset.motionSensitivity == motionSensitivity &&
          preset.alertDelay == alertDelay) {
        return preset;
      }
    }
    return null;
  }

  void _syncSimpleSelections(RecorderSensitivitySettings settings) {
    final double calibratedHalfWidth =
        _calibrationDefaults.holdBandHalfWidthDeg;
    final double currentHalfWidth = settings.holdBandHalfWidthDeg;
    final double rangeRatio = calibratedHalfWidth <= 0
        ? 1.0
        : currentHalfWidth / calibratedHalfWidth;
    final double calibratedVariance =
        _calibrationDefaults.holdVarianceThresholdDeg;
    final double varianceRatio = calibratedVariance <= 0
        ? 1.0
        : sqrt(settings.holdVarianceThresholdDeg / calibratedVariance);

    _holdRangeLevel = _nearestHoldLevel(
      rangeRatio,
      (SimpleHoldLevel level) => level.rangeMultiplier,
    );
    _motionSensitivityLevel = _nearestHoldLevel(
      varianceRatio,
      (SimpleHoldLevel level) => level.stabilityMultiplier,
    );
    _alertDelayLevel = _nearestAlertDelayLevel(settings.dropoutGraceMs);
    _selectedPreset = _matchingPreset(
      holdRange: _holdRangeLevel,
      motionSensitivity: _motionSensitivityLevel,
      alertDelay: _alertDelayLevel,
    );
  }

  void _applySimpleControls({
    required SimpleHoldLevel holdRange,
    required SimpleHoldLevel motionSensitivity,
    required AlertDelayLevel alertDelay,
  }) {
    final double calibratedCenter = _calibrationDefaults.holdCenterDeg;
    final double effectiveHalfWidth =
        _calibrationDefaults.holdBandHalfWidthDeg * holdRange.rangeMultiplier;
    final double effectiveVarianceThreshold =
        _calibrationDefaults.holdVarianceThresholdDeg *
        motionSensitivity.stabilityMultiplier *
        motionSensitivity.stabilityMultiplier;

    _minController.text = (calibratedCenter - effectiveHalfWidth)
        .toStringAsFixed(2);
    _maxController.text = (calibratedCenter + effectiveHalfWidth)
        .toStringAsFixed(2);
    _varianceController.text = effectiveVarianceThreshold.toStringAsFixed(2);
    _dropoutGraceController.text = alertDelay.dropoutGraceMs.toString();

    setState(() {
      _holdRangeLevel = holdRange;
      _motionSensitivityLevel = motionSensitivity;
      _alertDelayLevel = alertDelay;
      _selectedPreset = _matchingPreset(
        holdRange: holdRange,
        motionSensitivity: motionSensitivity,
        alertDelay: alertDelay,
      );
      _errorText = null;
    });
  }

  void _resetToCalibrationDefaults() {
    _syncControllersFromSettings(_calibrationDefaults);
    setState(() {
      _syncSimpleSelections(_calibrationDefaults);
      _advancedExpanded = false;
      _errorText = null;
    });
  }

  void _apply() {
    try {
      final double holdMin = _parseFiniteDouble(
        _minController.text,
        'Hold minimum angle',
      );
      final double holdMax = _parseFiniteDouble(
        _maxController.text,
        'Hold maximum angle',
      );
      if (holdMax <= holdMin) {
        throw const FormatException(
          'Hold maximum angle must be greater than hold minimum angle.',
        );
      }

      final RecorderSensitivitySettings nextSettings =
          RecorderSensitivitySettings(
            holdMinAngleDeg: holdMin,
            holdMaxAngleDeg: holdMax,
            holdEntryPaddingDeg: _parsePositiveDouble(
              _entryPaddingController.text,
              'Entry padding',
            ),
            holdExitPaddingDeg: _parsePositiveDouble(
              _exitPaddingController.text,
              'Dropout / micromovement buffer',
            ),
            holdVarianceThresholdDeg: _parsePositiveDouble(
              _varianceController.text,
              'Variance threshold',
            ),
            holdExitVarianceMultiplier: _parsePositiveDouble(
              _exitVarianceController.text,
              'Dropout variance multiplier',
            ),
            holdEntryVelocityThresholdDegS: _parsePositiveDouble(
              _entryVelocityController.text,
              'Entry velocity threshold',
            ),
            holdReentryVelocityThresholdDegS: _parsePositiveDouble(
              _reentryVelocityController.text,
              'Re-entry velocity threshold',
            ),
            holdStableRequiredMs: _parseNonNegativeInt(
              _holdStableController.text,
              'Hold confirm time',
            ),
            holdReentryStableRequiredMs: _parseNonNegativeInt(
              _reentryStableController.text,
              'Re-entry confirm time',
            ),
            dropoutGraceMs: _parseNonNegativeInt(
              _dropoutGraceController.text,
              'Dropout grace time',
            ),
          );
      Navigator.of(context).pop(nextSettings);
    } on FormatException catch (error) {
      setState(() => _errorText = error.message);
    }
  }

  Widget _buildChoiceChips<T>({
    required List<T> options,
    required T selected,
    required String Function(T value) labelFor,
    required ValueChanged<T> onSelected,
  }) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: options.map((T option) {
        return ChoiceChip(
          label: Text(labelFor(option)),
          selected: selected == option,
          onSelected: (_) => onSelected(option),
        );
      }).toList(),
    );
  }

  Widget _buildPrimaryControl({
    required String title,
    required String description,
    required Widget selector,
  }) {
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
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(color: Colors.black54, height: 1.35),
          ),
          const SizedBox(height: 14),
          selector,
        ],
      ),
    );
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
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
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
            Text(
              widget.subtitle,
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 18),
            _buildPrimaryControl(
              title: 'Preset',
              description:
                  'Choose a ready-made starting point. You can still fine-tune the three main controls below.',
              selector: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: HoldSensitivityPreset.values.map((preset) {
                      return ChoiceChip(
                        label: Text(preset.label),
                        selected: _selectedPreset == preset,
                        onSelected: (_) => _applySimpleControls(
                          holdRange: preset.holdRange,
                          motionSensitivity: preset.motionSensitivity,
                          alertDelay: preset.alertDelay,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _selectedPreset == null
                        ? 'Current setup: custom mix'
                        : 'Current setup: ${_selectedPreset!.label}',
                    style: const TextStyle(
                      color: Colors.black54,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _buildPrimaryControl(
              title: 'Hold Range',
              description:
                  'Controls how closely you need to stay near your target breath-hold position.',
              selector: _buildChoiceChips<SimpleHoldLevel>(
                options: SimpleHoldLevel.values,
                selected: _holdRangeLevel,
                labelFor: (SimpleHoldLevel level) => level.label,
                onSelected: (SimpleHoldLevel level) => _applySimpleControls(
                  holdRange: level,
                  motionSensitivity: _motionSensitivityLevel,
                  alertDelay: _alertDelayLevel,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildPrimaryControl(
              title: 'Motion Sensitivity',
              description:
                  'Controls how much movement is allowed during the hold.',
              selector: _buildChoiceChips<SimpleHoldLevel>(
                options: SimpleHoldLevel.values,
                selected: _motionSensitivityLevel,
                labelFor: (SimpleHoldLevel level) => level.label,
                onSelected: (SimpleHoldLevel level) => _applySimpleControls(
                  holdRange: _holdRangeLevel,
                  motionSensitivity: level,
                  alertDelay: _alertDelayLevel,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildPrimaryControl(
              title: 'Alert Delay',
              description:
                  'Controls how quickly the app warns you after you move out of range.',
              selector: _buildChoiceChips<AlertDelayLevel>(
                options: AlertDelayLevel.values,
                selected: _alertDelayLevel,
                labelFor: (AlertDelayLevel level) => level.label,
                onSelected: (AlertDelayLevel level) => _applySimpleControls(
                  holdRange: _holdRangeLevel,
                  motionSensitivity: _motionSensitivityLevel,
                  alertDelay: level,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFD9E3F0)),
              ),
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  initiallyExpanded: _advancedExpanded,
                  onExpansionChanged: (bool expanded) {
                    setState(() => _advancedExpanded = expanded);
                  },
                  title: const Text(
                    'Advanced Settings',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Optional technical controls for research or troubleshooting.',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    SheetNumberField(
                      controller: _minController,
                      label: 'Hold minimum angle (deg)',
                      signed: true,
                    ),
                    SheetNumberField(
                      controller: _maxController,
                      label: 'Hold maximum angle (deg)',
                      signed: true,
                    ),
                    SheetNumberField(
                      controller: _entryPaddingController,
                      label: 'Hold entry padding (deg)',
                      helper: 'Extra range allowed when entering hold.',
                    ),
                    SheetNumberField(
                      controller: _exitPaddingController,
                      label: 'Hold exit padding (deg)',
                      helper:
                          'Extra range allowed before hold is considered lost.',
                    ),
                    SheetNumberField(
                      controller: _varianceController,
                      label: 'Hold variance threshold (deg)',
                      helper: 'Raw variance threshold used by motion checks.',
                    ),
                    SheetNumberField(
                      controller: _exitVarianceController,
                      label: 'Hold exit variance multiplier',
                    ),
                    SheetNumberField(
                      controller: _entryVelocityController,
                      label: 'Hold entry velocity (deg/s)',
                    ),
                    SheetNumberField(
                      controller: _reentryVelocityController,
                      label: 'Hold re-entry velocity (deg/s)',
                    ),
                    SheetNumberField(
                      controller: _holdStableController,
                      label: 'Hold confirm time (ms)',
                    ),
                    SheetNumberField(
                      controller: _reentryStableController,
                      label: 'Hold re-entry confirm time (ms)',
                    ),
                    SheetNumberField(
                      controller: _dropoutGraceController,
                      label: 'Hold dropout grace time (ms)',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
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
                    'Current applied values',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Hold window: ${_minController.text}° to ${_maxController.text}°',
                  ),
                  Text(
                    'Motion allowance: variance up to ${_varianceController.text}°',
                  ),
                  Text('Alert starts after ${_dropoutGraceController.text} ms'),
                ],
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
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
                    onPressed: _resetToCalibrationDefaults,
                    child: const Text('Reset to Calibrated Defaults'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _apply,
                    child: Text(widget.applyLabel),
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
