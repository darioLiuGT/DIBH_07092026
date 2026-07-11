import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/calibration_timing_page.dart';
import 'package:dibh_demo/src/pages/predetermined_setup_page.dart';
import 'package:dibh_demo/src/pages/session_alignment_page.dart';
import 'package:dibh_demo/src/pages/user_registration_page.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

class DibhApp extends StatelessWidget {
  const DibhApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F766E),
      brightness: Brightness.light,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DIBH Recorder',
      theme: ThemeData(
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF6F8FC),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 18,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFD9E3F0)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFD9E3F0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            side: const BorderSide(color: Color(0xFFD0DBEA)),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      home: const AppBootstrapGate(),
    );
  }
}

class AppBootstrapGate extends StatefulWidget {
  const AppBootstrapGate({super.key});

  @override
  State<AppBootstrapGate> createState() => _AppBootstrapGateState();
}

class _AppBootstrapGateState extends State<AppBootstrapGate> {
  PersistedUserSession? _persistedUser;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAppEntryState());
  }

  Future<void> _loadAppEntryState() async {
    final PersistedUserSession? persistedUser =
        await CurrentUserStore.loadCurrentUser();
    if (persistedUser != null) {
      await ParticipantService.loadParticipantProfile(
        persistedUser.userInfo.participantId,
      );
    }
    if (!mounted) return;
    setState(() {
      _persistedUser = persistedUser;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_persistedUser == null) {
      return const UserRegistrationPage();
    }
    return MainAppShell(
      userInfo: _persistedUser!.userInfo,
      registeredAt: _persistedUser!.registeredAt,
    );
  }
}

const int defaultDailyPracticeGoal = 3;
const int defaultPracticePlanDays = 7;
const String baselineRequiredMessage =
    'Baseline maximum-hold assessment is required before training. Please complete your maximum-hold tests first.';

class AppDashboardSnapshot {
  final UserRegistration userInfo;
  final DateTime registeredAt;
  final ParticipantProfile? participantProfile;
  final DailyCalibrationProfile? calibrationProfile;
  final List<TrainingSessionSummary> sessionSummaries;
  final List<SessionAlignmentProfile> alignmentHistory;
  final List<DayTrainingRecord> dayTrainingRecords;

  const AppDashboardSnapshot({
    required this.userInfo,
    required this.registeredAt,
    required this.participantProfile,
    required this.calibrationProfile,
    required this.sessionSummaries,
    required this.alignmentHistory,
    required this.dayTrainingRecords,
  });

  String get todayKey => dayStamp(DateTime.now());

  DayTrainingRecord? get todayDayRecord =>
      dayTrainingRecords.cast<DayTrainingRecord?>().firstWhere(
        (DayTrainingRecord? record) => record?.calendarDate == todayKey,
        orElse: () => null,
      );

  int get studyDay {
    if (todayDayRecord != null) return todayDayRecord!.studyDayIndex;
    if (dayTrainingRecords.isEmpty) return 1;
    return dayTrainingRecords
            .map((DayTrainingRecord item) => item.studyDayIndex)
            .reduce(max) +
        1;
  }

  List<TrainingSessionSummary> sessionsForDay(String day) {
    final List<TrainingSessionSummary> sessions = sessionSummaries
        .where((item) => item.day == day)
        .toList();
    sessions.sort((a, b) => a.trainingIndex.compareTo(b.trainingIndex));
    return sessions;
  }

  List<TrainingSessionSummary> get todaySessions => sessionsForDay(todayKey);

  int get completedSessionsToday =>
      todayDayRecord?.trainCount ??
      todaySessions.where((item) => item.missionCompleted).length;

  int get nextSessionIndex =>
      min(completedSessionsToday + 1, defaultDailyPracticeGoal);

  SessionAlignmentProfile? get lastAlignment {
    if (alignmentHistory.isEmpty) return null;
    final List<SessionAlignmentProfile> sorted =
        List<SessionAlignmentProfile>.from(
          alignmentHistory,
        )..sort((a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp));
    return sorted.isEmpty ? null : sorted.last;
  }

  SessionAlignmentProfile? get todayLastAlignment {
    final List<SessionAlignmentProfile> matches = alignmentHistory
        .where(
          (item) =>
              item.day == todayKey && item.userId == userInfo.participantId,
        )
        .toList();
    if (matches.isEmpty) return null;
    matches.sort(
      (a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp),
    );
    return matches.last;
  }

  bool get dailyCalibrationReady =>
      calibrationProfile != null &&
      todayDayRecord?.activeDailyCalibrationProfileId ==
          calibrationProfile!.calibrationProfileId;
}

class MainAppShell extends StatefulWidget {
  const MainAppShell({
    super.key,
    required this.userInfo,
    required this.registeredAt,
    this.initialIndex = 0,
  });

  final UserRegistration userInfo;
  final DateTime registeredAt;
  final int initialIndex;

  @override
  State<MainAppShell> createState() => _MainAppShellState();
}

class _MainAppShellState extends State<MainAppShell> {
  int _selectedIndex = 0;
  bool _loading = true;
  ParticipantProfile? _participantProfile;
  DailyCalibrationProfile? _profile;
  List<TrainingSessionSummary> _summaries = <TrainingSessionSummary>[];
  List<SessionAlignmentProfile> _alignmentHistory = <SessionAlignmentProfile>[];
  List<DayTrainingRecord> _dayTrainingRecords = <DayTrainingRecord>[];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    unawaited(_reloadDashboardData());
  }

  Future<void> _reloadDashboardData() async {
    final ParticipantProfile? participantProfile =
        await ParticipantService.loadParticipantProfile(
          widget.userInfo.participantId,
        );
    final List<DayTrainingRecord> dayTrainingRecords =
        await DayTrainingService.loadRecordsForParticipant(
          widget.userInfo.participantId,
        );
    final DayTrainingRecord? todayRecord =
        await DayTrainingService.getTodayRecord(widget.userInfo.participantId);
    final DailyCalibrationProfile? profile = todayRecord == null
        ? null
        : await CalibrationService.getActiveDailyCalibration(
            widget.userInfo.participantId,
            todayRecord.studyDayIndex,
          );
    final List<TrainingSessionSummary> summaries =
        await TrainingSessionStore.loadForUser(widget.userInfo.participantId);
    final List<SessionAlignmentProfile> alignment =
        await CalibrationService.loadAlignmentHistory(
          widget.userInfo.participantId,
        );
    if (!mounted) return;
    setState(() {
      _participantProfile = participantProfile;
      _profile = profile;
      _summaries = summaries;
      _alignmentHistory = alignment;
      _dayTrainingRecords = dayTrainingRecords;
      _loading = false;
    });
  }

  AppDashboardSnapshot get _snapshot => AppDashboardSnapshot(
    userInfo: widget.userInfo,
    registeredAt: widget.registeredAt,
    participantProfile: _participantProfile,
    calibrationProfile: _profile,
    sessionSummaries: _summaries,
    alignmentHistory: _alignmentHistory,
    dayTrainingRecords: _dayTrainingRecords,
  );

  PredeterminedSetupResult? _buildParticipantSetupResult() {
    if (_participantProfile == null || !_participantProfile!.hasBaselineSetup) {
      return null;
    }
    return buildSetupResultFromParticipantProfile(_participantProfile!);
  }

  bool get _baselineCompleted => _participantProfile?.hasBaselineSetup == true;

  Future<void> _openBaselineAssessment() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PredeterminedSetupPage(userInfo: widget.userInfo),
      ),
    );
    await _reloadDashboardData();
  }

  Future<bool> _showBaselineRequiredDialog() async {
    final bool? continueBaseline = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Baseline Required'),
          content: const Text(baselineRequiredMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue Baseline'),
            ),
          ],
        );
      },
    );
    return continueBaseline ?? false;
  }

  Future<bool> _ensureBaselineCompleted() async {
    if (_baselineCompleted) return true;
    final bool continueBaseline = await _showBaselineRequiredDialog();
    if (continueBaseline && mounted) {
      await _openBaselineAssessment();
    }
    return false;
  }

  Future<void> _startNextSession() async {
    if (!await _ensureBaselineCompleted()) {
      return;
    }
    final PredeterminedSetupResult? setupResult =
        _buildParticipantSetupResult();
    if (setupResult == null) {
      return;
    }
    final DayTrainingRecord todayRecord =
        await DayTrainingService.getOrCreateTodayRecord(
          widget.userInfo.participantId,
        );
    final DailyCalibrationProfile? dailyCalibration =
        await CalibrationService.getActiveDailyCalibration(
          widget.userInfo.participantId,
          todayRecord.studyDayIndex,
        );
    if (!mounted) return;
    if (dailyCalibration == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => CalibrationTimingPage(
            userInfo: widget.userInfo,
            setupResult: setupResult,
          ),
        ),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => SessionAlignmentPage(
            userInfo: widget.userInfo,
            calibrationProfile: dailyCalibration,
          ),
        ),
      );
    }
    await _reloadDashboardData();
  }

  Future<void> _recalibrate() async {
    if (!await _ensureBaselineCompleted()) {
      return;
    }
    if (!mounted) return;
    final PredeterminedSetupResult? setupResult =
        _buildParticipantSetupResult();
    if (setupResult == null) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CalibrationTimingPage(
          userInfo: widget.userInfo,
          setupResult: setupResult,
        ),
      ),
    );
    await _reloadDashboardData();
  }

  Future<void> _reassessBaseline() async {
    await _openBaselineAssessment();
  }

  Future<void> _switchUser() async {
    await CurrentUserStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AppBootstrapGate(),
      ),
      (Route<dynamic> route) => false,
    );
  }

  Future<void> _exportData() async {
    final int summaryCount = _summaries.length;
    final String latestPath = _summaries.isEmpty
        ? 'No sessions saved yet.'
        : _summaries.last.csvPath;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Export Data'),
          content: Text(
            'Session summaries saved: $summaryCount\n\n'
            'Raw session CSV files are stored in the Android public Downloads folder.\n\n'
            'Latest CSV:\n$latestPath',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _openTodayLog() {
    setState(() => _selectedIndex = 2);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final AppDashboardSnapshot snapshot = _snapshot;
    final List<Widget> screens = <Widget>[
      TodayScreen(
        snapshot: snapshot,
        onStartNextSession: _startNextSession,
        onViewTodayLog: _openTodayLog,
      ),
      TrainScreen(snapshot: snapshot, onStartNextSession: _startNextSession),
      ProgressScreen(snapshot: snapshot),
      SettingsScreen(
        snapshot: snapshot,
        onRecalibrate: _recalibrate,
        onReassessBaseline: _reassessBaseline,
        onExportData: _exportData,
        onSwitchUser: _switchUser,
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) {
          if (index == 1 && !_baselineCompleted) {
            unawaited(_ensureBaselineCompleted());
            return;
          }
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center),
            label: 'Train',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

enum TodaySessionVisualStatus { completed, pending, needsAlignment, incomplete }

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.snapshot,
    required this.onStartNextSession,
    required this.onViewTodayLog,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onStartNextSession;
  final VoidCallback onViewTodayLog;

  (TodaySessionVisualStatus, String) _statusForSlot(int index) {
    final TrainingSessionSummary? summary = snapshot.todaySessions
        .where((item) => item.trainingIndex == index)
        .cast<TrainingSessionSummary?>()
        .firstWhere((item) => item != null, orElse: () => null);
    if (summary != null) {
      return summary.missionCompleted
          ? (TodaySessionVisualStatus.completed, 'Completed')
          : (TodaySessionVisualStatus.incomplete, 'Incomplete');
    }
    if (index == snapshot.nextSessionIndex && !snapshot.dailyCalibrationReady) {
      return (TodaySessionVisualStatus.needsAlignment, 'Needs alignment');
    }
    return (TodaySessionVisualStatus.pending, 'Not started');
  }

  Color _statusColor(TodaySessionVisualStatus status) {
    switch (status) {
      case TodaySessionVisualStatus.completed:
        return const Color(0xFF15803D);
      case TodaySessionVisualStatus.pending:
        return const Color(0xFF6B7280);
      case TodaySessionVisualStatus.needsAlignment:
        return const Color(0xFFB45309);
      case TodaySessionVisualStatus.incomplete:
        return const Color(0xFFB42318);
    }
  }

  IconData _statusIcon(TodaySessionVisualStatus status) {
    switch (status) {
      case TodaySessionVisualStatus.completed:
        return Icons.check_circle;
      case TodaySessionVisualStatus.pending:
        return Icons.radio_button_unchecked;
      case TodaySessionVisualStatus.needsAlignment:
        return Icons.warning_amber_rounded;
      case TodaySessionVisualStatus.incomplete:
        return Icons.cancel;
    }
  }

  @override
  Widget build(BuildContext context) {
    final SessionAlignmentProfile? lastAlignment = snapshot.lastAlignment;
    final bool baselineCompleted =
        snapshot.participantProfile?.hasBaselineSetup == true;

    return Scaffold(
      appBar: AppBar(title: const Text('Today')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F766E), Color(0xFF1D4ED8)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.userInfo.name,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'User ID: ${snapshot.userInfo.participantId}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        InfoBadge(
                          icon: Icons.calendar_today_outlined,
                          text:
                              'Day ${snapshot.studyDay} of $defaultPracticePlanDays',
                        ),
                        InfoBadge(
                          icon: Icons.flag_outlined,
                          text: '$defaultDailyPracticeGoal practice sessions',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: '7-Day DIBH Practice Plan',
                subtitle:
                    'Keep today’s practice focused. You can reuse the saved profile and only run quick alignment before each session.',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Completed today',
                            value:
                                '${snapshot.completedSessionsToday} / $defaultDailyPracticeGoal',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricTile(
                            label: 'Next session',
                            value: 'Session ${snapshot.nextSessionIndex}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Daily calibration',
                            value: !baselineCompleted
                                ? 'Baseline first'
                                : snapshot.dailyCalibrationReady
                                ? 'Ready'
                                : 'Needs check',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricTile(
                            label: 'Last alignment',
                            value: lastAlignment == null
                                ? 'No record'
                                : (lastAlignment.alignmentPassed
                                      ? 'Passed'
                                      : 'Retry needed'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: onStartNextSession,
                      icon: const Icon(Icons.play_circle_outline),
                      label: Text(
                        baselineCompleted
                            ? 'Start Next Session'
                            : 'Complete Baseline First',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: onViewTodayLog,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View Today’s Log'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'Today’s Session Progress',
                subtitle:
                    'Each training slot keeps the session status, hold duration, RMS, and failure count together.',
                child: Column(
                  children: List<Widget>.generate(defaultDailyPracticeGoal, (
                    int index,
                  ) {
                    final int sessionIndex = index + 1;
                    final TrainingSessionSummary? summary = snapshot
                        .todaySessions
                        .where((item) => item.trainingIndex == sessionIndex)
                        .cast<TrainingSessionSummary?>()
                        .firstWhere((item) => item != null, orElse: () => null);
                    final (
                      TodaySessionVisualStatus visualStatus,
                      String label,
                    ) = _statusForSlot(
                      sessionIndex,
                    );
                    final Color color = _statusColor(visualStatus);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFD9E3F0)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _statusIcon(visualStatus),
                            color: color,
                            size: 26,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Session $sessionIndex',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  summary == null
                                      ? 'Duration -- • RMS -- • Failures --'
                                      : 'Duration ${summary.bestHoldDurationSec.toStringAsFixed(2)} s • RMS ${summary.holdRmsDeg.toStringAsFixed(2)}° • Failures ${summary.failureCount}',
                                  style: const TextStyle(color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TrainScreen extends StatelessWidget {
  const TrainScreen({
    super.key,
    required this.snapshot,
    required this.onStartNextSession,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onStartNextSession;

  @override
  Widget build(BuildContext context) {
    final bool hasProfile =
        snapshot.participantProfile?.hasBaselineSetup == true;
    final SessionAlignmentProfile? todayAlignment = snapshot.todayLastAlignment;

    return Scaffold(
      appBar: AppBar(title: const Text('Train')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionPanel(
                title: 'Training Mode',
                subtitle:
                    'Start the next DIBH session with the reusable profile, then run only the quick placement check needed for this session.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.calibrationProfile != null
                          ? 'Active profile: ${snapshot.calibrationProfile!.calibrationProfileId}'
                          : (hasProfile
                                ? 'No daily calibration profile for today yet.'
                                : 'Baseline maximum-hold assessment is still required.'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hasProfile
                          ? 'Target hold: ${snapshot.participantProfile!.targetHoldSec.toStringAsFixed(2)} s'
                          : 'Complete the 3 maximum-hold attempts first before calibration or training.',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      todayAlignment == null
                          ? 'No alignment check has been run today yet.'
                          : 'Last alignment today: ${todayAlignment.alignmentPassed ? 'passed' : todayAlignment.alignmentFailureReason}',
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: onStartNextSession,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start Next Session'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'What Happens Next',
                subtitle:
                    'The app will reuse the saved profile and only ask for full recalibration when the placement check keeps failing.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('1. Run the quick pre-session alignment check.'),
                    SizedBox(height: 8),
                    Text(
                      '2. If alignment passes, continue into the session-specific confirmation step.',
                    ),
                    SizedBox(height: 8),
                    Text(
                      '3. If alignment fails, reposition the phone and retry.',
                    ),
                    SizedBox(height: 8),
                    Text(
                      '4. If alignment keeps failing, the app will require full recalibration.',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum ProgressViewTab { logs, consecutiveTrend, perSessionTrend }

enum PerSessionTrendMetric { duration, variance, rms }

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, required this.snapshot});

  final AppDashboardSnapshot snapshot;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  late Future<List<TrainingSessionRecord>> _recordsFuture;
  ProgressViewTab _selectedTab = ProgressViewTab.logs;
  PerSessionTrendMetric _selectedMetric = PerSessionTrendMetric.duration;

  @override
  void initState() {
    super.initState();
    _recordsFuture = _loadRecords();
  }

  @override
  void didUpdateWidget(covariant ProgressScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.userInfo.participantId !=
            widget.snapshot.userInfo.participantId ||
        oldWidget.snapshot.sessionSummaries.length !=
            widget.snapshot.sessionSummaries.length) {
      _recordsFuture = _loadRecords();
    }
  }

  Future<List<TrainingSessionRecord>> _loadRecords() {
    return TrainingLogService.loadSessionsForUser(
      widget.snapshot.userInfo.participantId,
      registeredAt: widget.snapshot.registeredAt,
    );
  }

  Future<void> _refreshRecords() async {
    setState(() {
      _recordsFuture = _loadRecords();
    });
    await _recordsFuture;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Progress'),
        actions: [
          IconButton(
            onPressed: _refreshRecords,
            tooltip: 'Refresh progress',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Container(
          color: const Color(0xFFF4F7FB),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Track your DIBH practice across sessions and days',
                      style: TextStyle(fontSize: 15, color: Colors.black54),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<ProgressViewTab>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.logs,
                          label: Text('Logs'),
                          icon: Icon(Icons.grid_view_rounded),
                        ),
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.consecutiveTrend,
                          label: Text('Consecutive Trend'),
                          icon: Icon(Icons.show_chart_rounded),
                        ),
                        ButtonSegment<ProgressViewTab>(
                          value: ProgressViewTab.perSessionTrend,
                          label: Text('Per-Session Trend'),
                          icon: Icon(Icons.bar_chart_rounded),
                        ),
                      ],
                      selected: <ProgressViewTab>{_selectedTab},
                      onSelectionChanged: (Set<ProgressViewTab> selection) {
                        setState(() => _selectedTab = selection.first);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: FutureBuilder<List<TrainingSessionRecord>>(
                  future: _recordsFuture,
                  builder:
                      (
                        BuildContext context,
                        AsyncSnapshot<List<TrainingSessionRecord>>
                        asyncSnapshot,
                      ) {
                        if (asyncSnapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        if (asyncSnapshot.hasError) {
                          return ListView(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            children: [
                              SectionPanel(
                                title: 'Unable to Load Progress',
                                subtitle:
                                    'Please try refreshing the training log dashboard.',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${asyncSnapshot.error}',
                                      style: const TextStyle(
                                        color: Color(0xFFB42318),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                      onPressed: _refreshRecords,
                                      icon: const Icon(Icons.refresh),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }

                        final List<TrainingSessionRecord> records =
                            asyncSnapshot.data ?? <TrainingSessionRecord>[];
                        final List<TrainingSessionRecord> completedRecords =
                            getSortedCompletedSessions(records);

                        return RefreshIndicator(
                          onRefresh: _refreshRecords,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            children: switch (_selectedTab) {
                              ProgressViewTab.logs => _buildLogsTab(
                                completedRecords,
                              ),
                              ProgressViewTab.consecutiveTrend =>
                                _buildConsecutiveTrendTab(completedRecords),
                              ProgressViewTab.perSessionTrend =>
                                _buildPerSessionTrendTab(completedRecords),
                            },
                          ),
                        );
                      },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLogsTab(List<TrainingSessionRecord> records) {
    return <Widget>[
      _ProgressTodaySummaryCard(snapshot: widget.snapshot),
      const SizedBox(height: 18),
      SectionPanel(
        title: 'Daily Session Logs',
        subtitle:
            'Review each study day as a Day × Session matrix with hold duration, RMS, and failure count.',
        child: records.isEmpty
            ? const Text(
                'No training sessions yet. Complete your first session to see progress.',
              )
            : _DaySessionMatrix(records: records),
      ),
    ];
  }

  List<Widget> _buildConsecutiveTrendTab(List<TrainingSessionRecord> records) {
    if (records.length < 2) {
      return <Widget>[
        SectionPanel(
          title: 'Consecutive Session Trend',
          subtitle:
              'Compare each completed session with the one immediately before it.',
          child: const Text(
            'Not enough completed sessions to calculate consecutive trends.',
          ),
        ),
      ];
    }

    final List<SessionDeltaPoint> deltaPoints = buildConsecutiveSessionTrend(
      records,
    );
    final double? averageDuration = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.durationPctChange)
          .whereType<double>()
          .toList(),
    );
    final double? averageVariance = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.variancePctChange)
          .whereType<double>()
          .toList(),
    );
    final double? averageRms = mean(
      deltaPoints
          .map((SessionDeltaPoint point) => point.rmsPctChange)
          .whereType<double>()
          .toList(),
    );

    return <Widget>[
      SectionPanel(
        title: 'Consecutive Session Trend',
        subtitle:
            'Positive duration change is favorable, while negative variance and RMS change is favorable.',
        child: Column(
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average Duration % Change',
                    value: _formatPercent(averageDuration),
                    subtitle: 'Higher is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average Variance % Change',
                    value: _formatPercent(averageVariance),
                    subtitle: 'Lower is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Average RMS % Change',
                    value: _formatPercent(averageRms),
                    subtitle: 'Lower is better',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: MetricTile(
                    label: 'Transitions Included',
                    value: '${deltaPoints.length}',
                    subtitle: 'Completed session-to-session steps',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'Duration % Change',
        subtitle:
            'How hold duration changes from one completed session to the next.',
        points: deltaPoints,
        metricLabel: 'Duration',
        lineColor: const Color(0xFF0F766E),
        isPositiveImprovement: true,
        valueForPoint: (SessionDeltaPoint point) => point.durationPctChange,
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'Variance % Change',
        subtitle:
            'Negative variance change indicates steadier hold performance.',
        points: deltaPoints,
        metricLabel: 'Variance',
        lineColor: const Color(0xFFB45309),
        isPositiveImprovement: false,
        valueForPoint: (SessionDeltaPoint point) => point.variancePctChange,
      ),
      const SizedBox(height: 18),
      _TrendLineChartCard(
        title: 'RMS % Change',
        subtitle: 'Negative RMS change indicates smoother hold performance.',
        points: deltaPoints,
        metricLabel: 'RMS',
        lineColor: const Color(0xFF2563EB),
        isPositiveImprovement: false,
        valueForPoint: (SessionDeltaPoint point) => point.rmsPctChange,
      ),
    ];
  }

  List<Widget> _buildPerSessionTrendTab(List<TrainingSessionRecord> records) {
    final List<SessionAggregatePoint> aggregatePoints =
        buildPerSessionIndexTrend(records);
    if (aggregatePoints.isEmpty) {
      return <Widget>[
        SectionPanel(
          title: 'Per-Session Trend',
          subtitle:
              'Aggregate Session 1, Session 2, and Session 3 across study days.',
          child: const Text(
            'Not enough data yet. Complete more sessions to view per-session trends.',
          ),
        ),
      ];
    }

    return <Widget>[
      SectionPanel(
        title: 'Per-Session Trend',
        subtitle:
            'Compare the mean and spread of each session index across study days.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<PerSessionTrendMetric>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.duration,
                  label: Text('Duration'),
                ),
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.variance,
                  label: Text('Variance'),
                ),
                ButtonSegment<PerSessionTrendMetric>(
                  value: PerSessionTrendMetric.rms,
                  label: Text('RMS'),
                ),
              ],
              selected: <PerSessionTrendMetric>{_selectedMetric},
              onSelectionChanged: (Set<PerSessionTrendMetric> selection) {
                setState(() => _selectedMetric = selection.first);
              },
            ),
            const SizedBox(height: 16),
            _PerSessionBarChart(
              points: aggregatePoints,
              metric: _selectedMetric,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _AggregateStatsTable(points: aggregatePoints, metric: _selectedMetric),
    ];
  }
}

String _formatPercent(double? value) {
  if (value == null || !value.isFinite) return 'N/A';
  final String sign = value > 0 ? '+' : '';
  return '$sign${value.toStringAsFixed(1)}%';
}

String _formatMetricValue(double? value, String unit) {
  if (value == null || !value.isFinite) return 'N/A';
  return '${value.toStringAsFixed(2)}$unit';
}

class _ProgressTodaySummaryCard extends StatelessWidget {
  const _ProgressTodaySummaryCard({required this.snapshot});

  final AppDashboardSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final SessionAlignmentProfile? todayAlignment = snapshot.todayLastAlignment;
    return SectionPanel(
      title: 'Today Summary',
      subtitle:
          'A quick snapshot of today’s training plan, calibration state, and next step.',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Current study day',
                  value: 'Day ${snapshot.studyDay}',
                  subtitle: 'of $defaultPracticePlanDays',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricTile(
                  label: 'Sessions completed today',
                  value:
                      '${snapshot.completedSessionsToday} / $defaultDailyPracticeGoal',
                  subtitle: 'Next Session ${snapshot.nextSessionIndex}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Target hold duration',
                  value: snapshot.participantProfile == null
                      ? '--'
                      : '${snapshot.participantProfile!.targetHoldSec.toStringAsFixed(2)} s',
                  subtitle: 'Baseline target',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricTile(
                  label: 'Daily calibration',
                  value: snapshot.dailyCalibrationReady ? 'Ready' : 'Pending',
                  subtitle: todayAlignment == null
                      ? 'No alignment record yet'
                      : (todayAlignment.alignmentPassed
                            ? 'Last alignment passed'
                            : todayAlignment.alignmentFailureReason),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DaySessionMatrix extends StatelessWidget {
  const _DaySessionMatrix({required this.records});

  final List<TrainingSessionRecord> records;

  @override
  Widget build(BuildContext context) {
    final Map<int, Map<int, TrainingSessionRecord>> byDay =
        <int, Map<int, TrainingSessionRecord>>{};
    int maxSessionIndex = defaultDailyPracticeGoal;
    for (final TrainingSessionRecord record in records) {
      maxSessionIndex = max(maxSessionIndex, record.trainingIndex);
      byDay.putIfAbsent(
        record.studyDayIndex,
        () => <int, TrainingSessionRecord>{},
      );
      byDay[record.studyDayIndex]![record.trainingIndex] = record;
    }
    final List<int> dayIndices = byDay.keys.toList()..sort();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: <int, TableColumnWidth>{
          0: const FixedColumnWidth(108),
          for (int index = 1; index <= maxSessionIndex; index += 1)
            index: const FixedColumnWidth(132),
        },
        children: [
          TableRow(
            children: [
              _MatrixHeaderCell(label: 'Day'),
              for (int index = 1; index <= maxSessionIndex; index += 1)
                _MatrixHeaderCell(label: 'Session $index'),
            ],
          ),
          for (final int dayIndex in dayIndices)
            TableRow(
              children: [
                _MatrixDayCell(label: 'Day $dayIndex'),
                for (
                  int sessionIndex = 1;
                  sessionIndex <= maxSessionIndex;
                  sessionIndex += 1
                )
                  _MatrixValueCell(record: byDay[dayIndex]?[sessionIndex]),
              ],
            ),
        ],
      ),
    );
  }
}

class _MatrixHeaderCell extends StatelessWidget {
  const _MatrixHeaderCell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE7EEF7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class _MatrixDayCell extends StatelessWidget {
  const _MatrixDayCell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class _MatrixValueCell extends StatelessWidget {
  const _MatrixValueCell({required this.record});

  final TrainingSessionRecord? record;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: record == null ? const Color(0xFFF8FAFC) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD9E3F0)),
      ),
      child: record == null
          ? const Text(
              '--',
              style: TextStyle(
                color: Colors.black45,
                fontWeight: FontWeight.w600,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${record!.durationSec!.toStringAsFixed(0)}s',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'RMS ${record!.rms?.toStringAsFixed(2) ?? '--'}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 2),
                Text(
                  'Fail ${record!.failureCount ?? '--'}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
    );
  }
}

class _TrendLineChartCard extends StatelessWidget {
  const _TrendLineChartCard({
    required this.title,
    required this.subtitle,
    required this.points,
    required this.metricLabel,
    required this.lineColor,
    required this.isPositiveImprovement,
    required this.valueForPoint,
  });

  final String title;
  final String subtitle;
  final List<SessionDeltaPoint> points;
  final String metricLabel;
  final Color lineColor;
  final bool isPositiveImprovement;
  final double? Function(SessionDeltaPoint point) valueForPoint;

  @override
  Widget build(BuildContext context) {
    final List<double> validValues = points
        .map(valueForPoint)
        .whereType<double>()
        .toList();
    if (validValues.isEmpty) {
      return SectionPanel(
        title: title,
        subtitle: subtitle,
        child: Text('No valid $metricLabel % changes are available yet.'),
      );
    }

    final double minValue = validValues.reduce(min);
    final double maxValue = validValues.reduce(max);
    final double maxAbs = max(maxValue.abs(), minValue.abs());
    final double padding = max(8.0, maxAbs * 0.2);
    final double chartMinY = min(minValue - padding, -padding);
    final double chartMaxY = max(maxValue + padding, padding);
    final int labelStep = max(1, (points.length / 6).ceil());
    final List<FlSpot> spots = List<FlSpot>.generate(points.length, (
      int index,
    ) {
      final double? value = valueForPoint(points[index]);
      return value == null ? FlSpot.nullSpot : FlSpot(index.toDouble(), value);
    });

    return SectionPanel(
      title: title,
      subtitle: subtitle,
      child: SizedBox(
        height: 260,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (points.length - 1).toDouble(),
            minY: chartMinY,
            maxY: chartMaxY,
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: max(10, (chartMaxY - chartMinY) / 4),
              getDrawingHorizontalLine: (double value) => FlLine(
                color: value == 0
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFFE2E8F0),
                strokeWidth: value == 0 ? 1.3 : 1,
                dashArray: value == 0 ? [6, 4] : null,
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 48,
                  getTitlesWidget: (double value, TitleMeta meta) {
                    return Text(
                      '${value.toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 42,
                  getTitlesWidget: (double value, TitleMeta meta) {
                    final int index = value.round();
                    if (index < 0 || index >= points.length) {
                      return const SizedBox.shrink();
                    }
                    if (index % labelStep != 0 && index != points.length - 1) {
                      return const SizedBox.shrink();
                    }
                    final Widget label = Text(
                      points[index].label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    );
                    return SideTitleWidget(
                      meta: meta,
                      space: 8,
                      child: points.length > 6
                          ? Transform.rotate(angle: -0.45, child: label)
                          : label,
                    );
                  },
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineTouchData: LineTouchData(
              handleBuiltInTouches: true,
              touchTooltipData: LineTouchTooltipData(
                getTooltipItems: (List<LineBarSpot> touchedSpots) {
                  return touchedSpots.map((LineBarSpot touchedSpot) {
                    final int index = touchedSpot.x.round();
                    final String label = points[index].label;
                    final String value = _formatPercent(touchedSpot.y);
                    return LineTooltipItem(
                      '$label\n$metricLabel $value',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  }).toList();
                },
              ),
            ),
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                HorizontalLine(
                  y: 0,
                  color: const Color(0xFF64748B),
                  strokeWidth: 1.2,
                  dashArray: [6, 4],
                ),
              ],
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: false,
                barWidth: 3,
                color: lineColor,
                dotData: FlDotData(
                  show: true,
                  getDotPainter:
                      (
                        FlSpot spot,
                        double percent,
                        LineChartBarData barData,
                        int index,
                      ) {
                        final bool improved = isPositiveImprovement
                            ? spot.y >= 0
                            : spot.y <= 0;
                        return FlDotCirclePainter(
                          radius: 4.5,
                          color: improved
                              ? const Color(0xFF15803D)
                              : const Color(0xFFB42318),
                          strokeWidth: 1.5,
                          strokeColor: Colors.white,
                        );
                      },
                ),
                belowBarData: BarAreaData(show: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PerSessionBarChart extends StatelessWidget {
  const _PerSessionBarChart({required this.points, required this.metric});

  final List<SessionAggregatePoint> points;
  final PerSessionTrendMetric metric;

  double? _value(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.meanDuration,
      PerSessionTrendMetric.variance => point.meanVariance,
      PerSessionTrendMetric.rms => point.meanRms,
    };
  }

  Color get _barColor => switch (metric) {
    PerSessionTrendMetric.duration => const Color(0xFF0F766E),
    PerSessionTrendMetric.variance => const Color(0xFFB45309),
    PerSessionTrendMetric.rms => const Color(0xFF2563EB),
  };

  String get _metricUnit => switch (metric) {
    PerSessionTrendMetric.duration => ' s',
    PerSessionTrendMetric.variance => '°',
    PerSessionTrendMetric.rms => '°',
  };

  String get _metricName => switch (metric) {
    PerSessionTrendMetric.duration => 'Mean duration',
    PerSessionTrendMetric.variance => 'Mean variance',
    PerSessionTrendMetric.rms => 'Mean RMS',
  };

  @override
  Widget build(BuildContext context) {
    final List<double> validValues = points
        .map(_value)
        .whereType<double>()
        .toList();
    if (validValues.isEmpty) {
      return const Text(
        'Not enough data yet. Complete more sessions to view per-session trends.',
      );
    }
    final double maxY = validValues.reduce(max);
    final double chartMaxY = max(1.0, maxY * 1.25);

    return SizedBox(
      height: 280,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          minY: 0,
          maxY: chartMaxY,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: max(1.0, chartMaxY / 4),
            getDrawingHorizontalLine: (double value) =>
                FlLine(color: const Color(0xFFE2E8F0), strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                getTitlesWidget: (double value, TitleMeta meta) {
                  return Text(
                    value.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (double value, TitleMeta meta) {
                  return SideTitleWidget(
                    meta: meta,
                    space: 10,
                    child: Text(
                      'Session ${value.toInt()}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem:
                  (
                    BarChartGroupData group,
                    int groupIndex,
                    BarChartRodData rod,
                    int rodIndex,
                  ) {
                    final SessionAggregatePoint point = points[groupIndex];
                    return BarTooltipItem(
                      'Session ${point.trainingIndex}\n$_metricName ${rod.toY.toStringAsFixed(2)}$_metricUnit\nn=${point.count}',
                      const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
            ),
          ),
          barGroups: points.map((SessionAggregatePoint point) {
            final double barValue = _value(point) ?? 0;
            return BarChartGroupData(
              x: point.trainingIndex,
              barRods: [
                BarChartRodData(
                  toY: barValue,
                  color: _value(point) == null
                      ? const Color(0xFFCBD5E1)
                      : _barColor,
                  width: 28,
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _AggregateStatsTable extends StatelessWidget {
  const _AggregateStatsTable({required this.points, required this.metric});

  final List<SessionAggregatePoint> points;
  final PerSessionTrendMetric metric;

  String get _metricTitle => switch (metric) {
    PerSessionTrendMetric.duration => 'Duration',
    PerSessionTrendMetric.variance => 'Variance',
    PerSessionTrendMetric.rms => 'RMS',
  };

  double? _meanValue(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.meanDuration,
      PerSessionTrendMetric.variance => point.meanVariance,
      PerSessionTrendMetric.rms => point.meanRms,
    };
  }

  double? _sdValue(SessionAggregatePoint point) {
    return switch (metric) {
      PerSessionTrendMetric.duration => point.sdDuration,
      PerSessionTrendMetric.variance => point.sdVariance,
      PerSessionTrendMetric.rms => point.sdRms,
    };
  }

  String get _unit => switch (metric) {
    PerSessionTrendMetric.duration => ' s',
    PerSessionTrendMetric.variance => '°',
    PerSessionTrendMetric.rms => '°',
  };

  @override
  Widget build(BuildContext context) {
    return SectionPanel(
      title: 'Aggregate Stats Table',
      subtitle:
          'Mean and sample SD for $_metricTitle, grouped by session index across study days.',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Session')),
            DataColumn(label: Text('Mean')),
            DataColumn(label: Text('SD')),
            DataColumn(label: Text('n')),
          ],
          rows: points.map((SessionAggregatePoint point) {
            return DataRow(
              cells: [
                DataCell(Text('Session ${point.trainingIndex}')),
                DataCell(Text(_formatMetricValue(_meanValue(point), _unit))),
                DataCell(Text(_formatMetricValue(_sdValue(point), _unit))),
                DataCell(Text('${point.count}')),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.snapshot,
    required this.onRecalibrate,
    required this.onReassessBaseline,
    required this.onExportData,
    required this.onSwitchUser,
  });

  final AppDashboardSnapshot snapshot;
  final VoidCallback onRecalibrate;
  final VoidCallback onReassessBaseline;
  final VoidCallback onExportData;
  final VoidCallback onSwitchUser;

  @override
  Widget build(BuildContext context) {
    final ParticipantProfile? participant = snapshot.participantProfile;
    final DailyCalibrationProfile? profile = snapshot.calibrationProfile;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionPanel(
                title: 'User Profile',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('User: ${snapshot.userInfo.name}'),
                    const SizedBox(height: 6),
                    Text('Participant ID: ${snapshot.userInfo.participantId}'),
                    const SizedBox(height: 6),
                    Text(
                      'Current target hold: ${participant?.targetHoldSec.toStringAsFixed(2) ?? '--'} s',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Baseline maximum hold mean: ${participant?.baselineMaxHoldMeanSec.toStringAsFixed(2) ?? '--'} s',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Active calibration profile: ${profile?.calibrationProfileId ?? 'None'}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionPanel(
                title: 'Calibration Controls',
                subtitle:
                    'Use these controls only when you need to refresh the reusable model or baseline target.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.tonal(
                      onPressed: onRecalibrate,
                      child: const Text('Recalibrate'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onReassessBaseline,
                      child: const Text('Open Page 2 / Reassess Baseline'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onExportData,
                      child: const Text('Export Data'),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: onSwitchUser,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFB42318),
                      ),
                      child: const Text('Switch User'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
