import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/app_shell.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/ui/app_palette.dart';

enum SurveySection { basic, medical, breathing }

class DemographicQuestionnairePage extends StatefulWidget {
  const DemographicQuestionnairePage({
    super.key,
    required this.userInfo,
    required this.registeredAt,
    this.returnToPrevious = false,
  });

  final UserRegistration userInfo;
  final DateTime registeredAt;
  final bool returnToPrevious;

  @override
  State<DemographicQuestionnairePage> createState() =>
      _DemographicQuestionnairePageState();
}

class _DemographicQuestionnairePageState
    extends State<DemographicQuestionnairePage> {
  static const List<String> _smokingOptions = <String>[
    'Never',
    'Former',
    'Occasionally',
    'Current',
    'Prefer not to say',
  ];

  static const List<String> _activityLevelOptions = <String>[
    'Low',
    'Medium',
    'High',
    'None',
  ];

  static const List<String> _practicedActivityOptions = <String>[
    'Walking or jogging',
    'Strength training',
    'Swimming',
    'Yoga',
    'Meditation or breathing exercises',
    'Singing',
    'Playing a wind instrument',
    'Other',
    'None',
  ];

  static const List<String> _breastSideOptions = <String>[
    'Left',
    'Right',
    'Both',
    'Not sure',
    'None',
  ];

  static const List<String> _treatmentProcessOptions = <String>[
    'Preparing for radiation simulation',
    'Completed radiation simulation',
    'Waiting to begin radiation treatment',
    'Currently receiving radiation treatment',
    'Completed radiation treatment',
    'None',
  ];

  static const List<String> _treatmentHistoryOptions = <String>[
    'No surgery',
    'Lumpectomy',
    'Mastectomy',
    'Breast reconstruction',
    'Lymph node surgery',
    'Other',
    'Not sure',
  ];

  static const List<String> _discomfortOptions = <String>[
    'Difficulty lying flat',
    'Difficulty raising my arms',
    'Shoulder pain',
    'Chest wall pain',
    'Back or neck pain',
    'Arm weakness or numbness',
    'Lymphedema',
    'Other',
    'None',
  ];

  static const List<String> _symptomOptions = <String>[
    'Chest pain',
    'Severe shortness of breath',
    'Dizziness or feeling faint',
    'Fever',
    'New or worsening cough',
    'New or worsening breathing symptoms',
    'None',
  ];

  static const List<String> _dibhExperienceOptions = <String>[
    'Never',
    'A few times',
    'During radiation simulation',
    'During radiation treatment',
    'Regularly',
    'Not sure',
  ];

  static const List<String> _clinicianInstructionOptions = <String>[
    'Yes',
    'No',
    'Not sure',
  ];

  static const List<String> _clinicianInstructionDetailOptions = <String>[
    'Take a deep breath and hold',
    'Breathe into the chest',
    'Breathe into the abdomen',
    'Follow a visual target',
    'Follow audio instructions',
    'Hold for a specific amount of time',
  ];

  static const List<String> _comfortableHoldEstimateOptions = <String>[
    'Less than 10 seconds',
    '10–19 seconds',
    '20–29 seconds',
    '30 seconds or longer',
    'Not sure',
  ];

  SurveySection _selectedSection = SurveySection.basic;
  bool _loading = true;
  bool _saving = false;
  bool _medicalUnlocked = false;
  bool _breathingUnlocked = false;
  ParticipantProfile? _profile;

  final TextEditingController _ageController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _activityOtherController =
      TextEditingController();
  final TextEditingController _treatmentHistoryOtherController =
      TextEditingController();
  final TextEditingController _breathingConditionController =
      TextEditingController();
  final TextEditingController _discomfortOtherController =
      TextEditingController();

  String? _smokingStatus;
  String? _weeklyActivityLevel;
  Set<String> _practicedActivities = <String>{};
  String? _affectedBreastSide;
  String? _treatmentProcess;
  Set<String> _treatmentHistory = <String>{};
  Set<String> _discomfortTriggers = <String>{};
  Set<String> _currentSymptoms = <String>{};
  String? _dibhExperience;
  String? _clinicianInstructionsStatus;
  Set<String> _clinicianInstructionDetails = <String>{};
  String? _comfortableHoldEstimate;
  double _breathHoldConfidence = 4;
  double _fatigueLevel = 1;
  double _painLevel = 1;
  double _shortnessOfBreathLevel = 1;
  double _stressLevel = 1;
  double _sleepQualityLevel = 3;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProfile());
  }

  @override
  void dispose() {
    _ageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _activityOtherController.dispose();
    _treatmentHistoryOtherController.dispose();
    _breathingConditionController.dispose();
    _discomfortOtherController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final ParticipantProfile profile =
        await ParticipantService.createParticipantProfile(
          widget.userInfo.participantId,
          widget.userInfo.name,
        );
    final ParticipantDemographicSurvey? survey = profile.demographicSurvey;
    if (survey != null) {
      _ageController.text = survey.age ?? '';
      _heightController.text = survey.heightCm ?? '';
      _weightController.text = survey.weightKg ?? '';
      _activityOtherController.text = survey.practicedActivitiesOther ?? '';
      _treatmentHistoryOtherController.text =
          survey.treatmentHistoryOther ?? '';
      _breathingConditionController.text =
          survey.breathingOrLungConditions ?? '';
      _discomfortOtherController.text = survey.discomfortTriggersOther ?? '';
      _smokingStatus = survey.smokingStatus;
      _weeklyActivityLevel = survey.weeklyActivityLevel;
      _practicedActivities = survey.practicedActivities.toSet();
      _affectedBreastSide = survey.affectedBreastSide;
      _treatmentProcess = survey.treatmentProcess;
      _treatmentHistory = survey.treatmentHistory.toSet();
      _discomfortTriggers = survey.discomfortTriggers.toSet();
      _currentSymptoms = survey.currentSymptoms.toSet();
      _dibhExperience = survey.dibhExperience;
      _clinicianInstructionsStatus = survey.clinicianInstructionsStatus;
      _clinicianInstructionDetails = survey.clinicianInstructionDetails.toSet();
      _comfortableHoldEstimate = survey.comfortableHoldEstimate;
      _breathHoldConfidence = (survey.breathHoldConfidence ?? 4).toDouble();
      _fatigueLevel = (survey.fatigueLevel ?? 1).toDouble();
      _painLevel = (survey.painLevel ?? 1).toDouble();
      _shortnessOfBreathLevel = (survey.shortnessOfBreathLevel ?? 1).toDouble();
      _stressLevel = (survey.stressLevel ?? 1).toDouble();
      _sleepQualityLevel = (survey.sleepQualityLevel ?? 3).toDouble();
    }
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _medicalUnlocked = survey != null || _isBasicComplete;
      _breathingUnlocked = survey != null;
      _loading = false;
    });
  }

  Future<void> _saveSurveyAndExit() async {
    if (_saving) return;
    setState(() => _saving = true);
    final ParticipantProfile baseProfile =
        _profile ??
        await ParticipantService.createParticipantProfile(
          widget.userInfo.participantId,
          widget.userInfo.name,
        );
    final ParticipantDemographicSurvey survey = ParticipantDemographicSurvey(
      completedAt: DateTime.now(),
      age: _normalized(_ageController.text),
      heightCm: _normalized(_heightController.text),
      weightKg: _normalized(_weightController.text),
      smokingStatus: _smokingStatus,
      weeklyActivityLevel: _weeklyActivityLevel,
      practicedActivities: _sortedValues(_practicedActivities),
      practicedActivitiesOther: _normalized(_activityOtherController.text),
      affectedBreastSide: _affectedBreastSide,
      treatmentProcess: _treatmentProcess,
      treatmentHistory: _sortedValues(_treatmentHistory),
      treatmentHistoryOther: _normalized(_treatmentHistoryOtherController.text),
      breathingOrLungConditions: _normalized(
        _breathingConditionController.text,
      ),
      discomfortTriggers: _sortedValues(_discomfortTriggers),
      discomfortTriggersOther: _normalized(_discomfortOtherController.text),
      currentSymptoms: _sortedValues(_currentSymptoms),
      dibhExperience: _dibhExperience,
      clinicianInstructionsStatus: _clinicianInstructionsStatus,
      clinicianInstructionDetails: _sortedValues(_clinicianInstructionDetails),
      comfortableHoldEstimate: _comfortableHoldEstimate,
      breathHoldConfidence: _breathHoldConfidence.round(),
      fatigueLevel: _fatigueLevel.round(),
      painLevel: _painLevel.round(),
      shortnessOfBreathLevel: _shortnessOfBreathLevel.round(),
      stressLevel: _stressLevel.round(),
      sleepQualityLevel: _sleepQualityLevel.round(),
    );

    final ParticipantProfile updated = baseProfile.copyWith(
      displayName: widget.userInfo.name,
      demographicSurvey: survey,
    );
    await ParticipantService.saveParticipantProfile(updated);
    await persistCurrentUserSession(
      userInfo: UserRegistration(
        name: updated.displayName,
        participantId: updated.participantId,
      ),
      fallbackRegisteredAt: widget.registeredAt,
    );
    if (!mounted) return;
    if (widget.returnToPrevious) {
      Navigator.of(context).pop(true);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: UserRegistration(
            name: updated.displayName,
            participantId: updated.participantId,
          ),
          registeredAt: widget.registeredAt,
        ),
      ),
    );
  }

  bool get _isBasicComplete {
    final bool otherActivityReady =
        !_practicedActivities.contains('Other') ||
        _normalized(_activityOtherController.text) != null;
    return _normalized(_ageController.text) != null &&
        _normalized(_heightController.text) != null &&
        _normalized(_weightController.text) != null &&
        _smokingStatus != null &&
        _weeklyActivityLevel != null &&
        _practicedActivities.isNotEmpty &&
        otherActivityReady;
  }

  Future<void> _showIncompleteBasicMessage() async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Please finish the Basic section before moving to Medical.',
        ),
      ),
    );
  }

  void _onSectionSelected(SurveySection section) {
    if (section == SurveySection.basic) {
      setState(() => _selectedSection = section);
      return;
    }
    if (section == SurveySection.medical) {
      if (!_isBasicComplete) {
        unawaited(_showIncompleteBasicMessage());
        return;
      }
      setState(() {
        _medicalUnlocked = true;
        _selectedSection = SurveySection.medical;
      });
      return;
    }
    if (!_medicalUnlocked) {
      unawaited(_showIncompleteBasicMessage());
      return;
    }
    if (!_breathingUnlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Use Continue to Breathing from the Medical section first.',
          ),
        ),
      );
      return;
    }
    setState(() => _selectedSection = section);
  }

  void _continueToMedical() {
    if (!_isBasicComplete) {
      unawaited(_showIncompleteBasicMessage());
      return;
    }
    setState(() {
      _medicalUnlocked = true;
      _selectedSection = SurveySection.medical;
    });
  }

  void _continueToBreathing() {
    setState(() {
      _medicalUnlocked = true;
      _breathingUnlocked = true;
      _selectedSection = SurveySection.breathing;
    });
  }

  String? _normalized(String value) {
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  List<String> _sortedValues(Set<String> values) {
    final List<String> sorted = values.toList()..sort();
    return sorted;
  }

  void _toggleMultiSelect(
    Set<String> current,
    String option, {
    bool exclusiveNone = true,
  }) {
    setState(() {
      if (current.contains(option)) {
        current.remove(option);
        return;
      }
      if (exclusiveNone && option == 'None') {
        current
          ..clear()
          ..add(option);
        return;
      }
      if (exclusiveNone && current.contains('None')) {
        current.remove('None');
      }
      current.add(option);
    });
  }

  String _dateLabel(DateTime date) {
    const List<String> months = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return 'Today, ${months[date.month - 1]} ${date.day}';
  }

  Widget _buildSectionSwitcher() {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: DibhPalette.surfaceStrong.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(0),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _SurveyTabButton(
              title: 'Basic',
              selected: _selectedSection == SurveySection.basic,
              onTap: () => _onSectionSelected(SurveySection.basic),
            ),
          ),
          Expanded(
            child: _SurveyTabButton(
              title: 'Medical',
              selected: _selectedSection == SurveySection.medical,
              onTap: () => _onSectionSelected(SurveySection.medical),
            ),
          ),
          Expanded(
            child: _SurveyTabButton(
              title: 'Breathing',
              selected: _selectedSection == SurveySection.breathing,
              enabled: _breathingUnlocked,
              onTap: () => _onSectionSelected(SurveySection.breathing),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    switch (_selectedSection) {
      case SurveySection.basic:
        return _buildBasicSection();
      case SurveySection.medical:
        return _buildMedicalSection();
      case SurveySection.breathing:
        return _buildBreathingSection();
    }
  }

  Widget _buildBasicSection() {
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: DibhPalette.surfaceSoft,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: DibhPalette.border),
          ),
          child: const Text(
            'Complete the Basic section first. Medical unlocks only after these required answers are filled in.',
            style: TextStyle(
              color: DibhPalette.textSecondary,
              height: 1.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SurveyQuestionCard(
          title: 'Basic profile',
          subtitle:
              'Start with a few simple details so the participant profile feels personal from the first session.',
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Age'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _heightController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Height (cm)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _weightController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Weight (kg)'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _ChoiceQuestionCard(
          title: 'Smoking status',
          subtitle: 'This is only stored for the current participant profile.',
          options: _smokingOptions,
          selectedValue: _smokingStatus,
          onChanged: (String value) {
            setState(() => _smokingStatus = value);
          },
        ),
        const SizedBox(height: 16),
        _ChoiceQuestionCard(
          title: 'Weekly activity level',
          subtitle: 'Choose the option that feels closest to usual activity.',
          options: _activityLevelOptions,
          selectedValue: _weeklyActivityLevel,
          onChanged: (String value) {
            setState(() => _weeklyActivityLevel = value);
          },
        ),
        const SizedBox(height: 16),
        _MultiChoiceQuestionCard(
          title: 'Which activities have you practiced regularly?',
          subtitle: 'Select all that apply.',
          options: _practicedActivityOptions,
          selectedValues: _practicedActivities,
          onToggle: (String value) =>
              _toggleMultiSelect(_practicedActivities, value),
          trailing: _practicedActivities.contains('Other')
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: TextField(
                    controller: _activityOtherController,
                    decoration: const InputDecoration(
                      labelText: 'Other activity',
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 18),
        _InlinePrimaryButton(
          label: 'Continue to Medical',
          onPressed: _isBasicComplete ? _continueToMedical : null,
        ),
      ],
    );
  }

  Widget _buildMedicalSection() {
    return Column(
      children: <Widget>[
        _ChoiceQuestionCard(
          title: 'Affected breast side',
          options: _breastSideOptions,
          selectedValue: _affectedBreastSide,
          onChanged: (String value) {
            setState(() => _affectedBreastSide = value);
          },
        ),
        const SizedBox(height: 16),
        _ChoiceQuestionCard(
          title: 'Treatment process',
          options: _treatmentProcessOptions,
          selectedValue: _treatmentProcess,
          onChanged: (String value) {
            setState(() => _treatmentProcess = value);
          },
        ),
        const SizedBox(height: 16),
        _MultiChoiceQuestionCard(
          title: 'Treatment history',
          subtitle: 'Select any prior treatments or surgeries that apply.',
          options: _treatmentHistoryOptions,
          selectedValues: _treatmentHistory,
          onToggle: (String value) =>
              _toggleMultiSelect(_treatmentHistory, value),
          trailing: _treatmentHistory.contains('Other')
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: TextField(
                    controller: _treatmentHistoryOtherController,
                    decoration: const InputDecoration(
                      labelText: 'Other treatment history',
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 16),
        _SurveyQuestionCard(
          title: 'Breathing or lung conditions',
          subtitle: 'Optional: add any notes you want available for this user.',
          child: TextField(
            controller: _breathingConditionController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Examples: asthma, COPD, seasonal symptoms',
            ),
          ),
        ),
        const SizedBox(height: 16),
        _MultiChoiceQuestionCard(
          title: 'Does any position make breathing uncomfortable?',
          options: _discomfortOptions,
          selectedValues: _discomfortTriggers,
          onToggle: (String value) =>
              _toggleMultiSelect(_discomfortTriggers, value),
          trailing: _discomfortTriggers.contains('Other')
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: TextField(
                    controller: _discomfortOtherController,
                    decoration: const InputDecoration(
                      labelText: 'Other discomfort trigger',
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 16),
        _MultiChoiceQuestionCard(
          title: 'Experiencing any of the following?',
          options: _symptomOptions,
          selectedValues: _currentSymptoms,
          onToggle: (String value) =>
              _toggleMultiSelect(_currentSymptoms, value),
        ),
        const SizedBox(height: 24),
        _SkipToMainButton(
          label: 'Skip to the Main Page',
          onPressed: _saving ? null : _saveSurveyAndExit,
        ),
        const SizedBox(height: 14),
        _InlinePrimaryButton(
          label: 'Continue to Breathing',
          onPressed: _continueToBreathing,
        ),
      ],
    );
  }

  Widget _buildBreathingSection() {
    return Column(
      children: <Widget>[
        _ChoiceQuestionCard(
          title: 'DIBH experience',
          options: _dibhExperienceOptions,
          selectedValue: _dibhExperience,
          onChanged: (String value) {
            setState(() => _dibhExperience = value);
          },
        ),
        const SizedBox(height: 16),
        _ChoiceQuestionCard(
          title: 'Have clinicians already given breathing instructions?',
          options: _clinicianInstructionOptions,
          selectedValue: _clinicianInstructionsStatus,
          onChanged: (String value) {
            setState(() => _clinicianInstructionsStatus = value);
          },
        ),
        if (_clinicianInstructionsStatus == 'Yes') ...<Widget>[
          const SizedBox(height: 16),
          _MultiChoiceQuestionCard(
            title: 'Which instructions were mentioned?',
            options: _clinicianInstructionDetailOptions,
            selectedValues: _clinicianInstructionDetails,
            onToggle: (String value) =>
                _toggleMultiSelect(_clinicianInstructionDetails, value),
            exclusiveNone: false,
          ),
        ],
        const SizedBox(height: 16),
        _ChoiceQuestionCard(
          title: 'Comfortable hold estimate',
          options: _comfortableHoldEstimateOptions,
          selectedValue: _comfortableHoldEstimate,
          onChanged: (String value) {
            setState(() => _comfortableHoldEstimate = value);
          },
        ),
        const SizedBox(height: 16),
        _SliderQuestionCard(
          title: 'Breath-hold confidence',
          subtitle: '1 = not confident at all, 7 = very confident',
          value: _breathHoldConfidence,
          min: 1,
          max: 7,
          divisions: 6,
          valueLabel: '${_breathHoldConfidence.round()} / 7',
          onChanged: (double value) {
            setState(() => _breathHoldConfidence = value);
          },
        ),
        const SizedBox(height: 16),
        _SurveyQuestionCard(
          title: 'Today’s readiness',
          subtitle:
              'A quick snapshot before practice. Higher is more intense except for sleep quality.',
          child: Column(
            children: <Widget>[
              _ScaleRow(
                label: 'Fatigue',
                value: _fatigueLevel,
                rightLabel: 'High',
                onChanged: (double value) {
                  setState(() => _fatigueLevel = value);
                },
              ),
              _ScaleRow(
                label: 'Pain or discomfort',
                value: _painLevel,
                rightLabel: 'High',
                onChanged: (double value) {
                  setState(() => _painLevel = value);
                },
              ),
              _ScaleRow(
                label: 'Shortness of breath',
                value: _shortnessOfBreathLevel,
                rightLabel: 'High',
                onChanged: (double value) {
                  setState(() => _shortnessOfBreathLevel = value);
                },
              ),
              _ScaleRow(
                label: 'Stress or anxiety',
                value: _stressLevel,
                rightLabel: 'High',
                onChanged: (double value) {
                  setState(() => _stressLevel = value);
                },
              ),
              _ScaleRow(
                label: 'Sleep quality',
                value: _sleepQualityLevel,
                rightLabel: 'Very good',
                leftLabel: 'Very poor',
                onChanged: (double value) {
                  setState(() => _sleepQualityLevel = value);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _InlinePrimaryButton(
          label: _saving
              ? 'Saving...'
              : (widget.returnToPrevious
                    ? 'Save Survey'
                    : 'Save and Enter Main Page'),
          onPressed: _saving ? null : _saveSurveyAndExit,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: DibhPalette.backgroundAlt,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0xFFFFFDFC),
                    Color(0xFFFDF4EA),
                    Color(0xFFFFFEFD),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            top: 180,
            child: IgnorePointer(
              child: Container(
                height: 420,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: <Color>[
                      DibhPalette.primary.withValues(alpha: 0.28),
                      DibhPalette.primaryMuted.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (widget.returnToPrevious)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        color: DibhPalette.primaryDeep,
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: DibhPalette.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                            children: <InlineSpan>[
                              TextSpan(
                                text:
                                    _profile?.displayName ??
                                    widget.userInfo.name,
                              ),
                              TextSpan(
                                text:
                                    ' (UserID: ${widget.userInfo.participantId})',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w500,
                                  color: DibhPalette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _dateLabel(DateTime.now()),
                        style: const TextStyle(
                          color: DibhPalette.textPrimary,
                          fontWeight: FontWeight.w500,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _buildSectionSwitcher(),
                  const SizedBox(height: 18),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: KeyedSubtree(
                      key: ValueKey<SurveySection>(_selectedSection),
                      child: _buildBody(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SurveyQuestionCard extends StatelessWidget {
  const _SurveyQuestionCard({
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: DibhPalette.surfaceSoft.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.92)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DibhPalette.primary.withValues(alpha: 0.10),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: DibhPalette.primaryDeep,
            ),
          ),
          if (subtitle != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: const TextStyle(
                color: DibhPalette.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _ChoiceQuestionCard extends StatelessWidget {
  const _ChoiceQuestionCard({
    required this.title,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<String> options;
  final String? selectedValue;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return _SurveyQuestionCard(
      title: title,
      subtitle: subtitle,
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: options.map((String option) {
          return ChoiceChip(
            label: Text(option),
            selected: selectedValue == option,
            onSelected: (_) => onChanged(option),
          );
        }).toList(),
      ),
    );
  }
}

class _MultiChoiceQuestionCard extends StatelessWidget {
  const _MultiChoiceQuestionCard({
    required this.title,
    required this.options,
    required this.selectedValues,
    required this.onToggle,
    this.subtitle,
    this.trailing,
    this.exclusiveNone = true,
  });

  final String title;
  final String? subtitle;
  final List<String> options;
  final Set<String> selectedValues;
  final ValueChanged<String> onToggle;
  final Widget? trailing;
  final bool exclusiveNone;

  @override
  Widget build(BuildContext context) {
    return _SurveyQuestionCard(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: options.map((String option) {
              return FilterChip(
                label: Text(option),
                selected: selectedValues.contains(option),
                onSelected: (_) => onToggle(option),
              );
            }).toList(),
          ),
          if (trailing case final Widget trailingWidget) trailingWidget,
        ],
      ),
    );
  }
}

class _SliderQuestionCard extends StatelessWidget {
  const _SliderQuestionCard({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return _SurveyQuestionCard(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            valueLabel,
            style: const TextStyle(
              color: DibhPalette.primaryDeep,
              fontWeight: FontWeight.w700,
            ),
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SurveyTabButton extends StatelessWidget {
  const _SurveyTabButton({
    required this.title,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String title;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? DibhPalette.primary : Colors.transparent,
        ),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: !enabled
                ? DibhPalette.textSecondary.withValues(alpha: 0.45)
                : selected
                ? Colors.black
                : DibhPalette.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _InlinePrimaryButton extends StatelessWidget {
  const _InlinePrimaryButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: DibhPalette.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

class _SkipToMainButton extends StatelessWidget {
  const _SkipToMainButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    return Center(
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedOpacity(
          opacity: enabled ? 1.0 : 0.55,
          duration: const Duration(milliseconds: 180),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(999),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  style: const TextStyle(
                    color: DibhPalette.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(width: 14),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: DibhPalette.primary, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: DibhPalette.primary,
                    size: 22,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScaleRow extends StatelessWidget {
  const _ScaleRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.leftLabel = 'None',
    this.rightLabel = 'High',
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final String leftLabel;
  final String rightLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: DibhPalette.textPrimary,
                  ),
                ),
              ),
              Text(
                value.round().toString(),
                style: const TextStyle(
                  color: DibhPalette.primaryDeep,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: value,
            min: 1,
            max: 5,
            divisions: 4,
            onChanged: onChanged,
          ),
          Row(
            children: <Widget>[
              Text(
                leftLabel,
                style: const TextStyle(
                  fontSize: 12,
                  color: DibhPalette.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                rightLabel,
                style: const TextStyle(
                  fontSize: 12,
                  color: DibhPalette.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
