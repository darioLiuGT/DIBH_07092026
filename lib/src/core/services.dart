import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/micro_breathing_core.dart';
import 'package:dibh_demo/src/core/models.dart';

class DibhDataPaths {
  const DibhDataPaths._();

  static Future<Directory> _ensureDirectory(Directory directory) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static Future<Directory> appDirectory() async {
    final Directory documents = await getApplicationDocumentsDirectory();
    return _ensureDirectory(Directory('${documents.path}/DIBH_Data'));
  }

  static Future<Directory> participantsDirectory() async {
    final Directory root = await appDirectory();
    return _ensureDirectory(Directory('${root.path}/participants'));
  }

  static Future<List<Directory>> listParticipantDirectories() async {
    final Directory directory = await participantsDirectory();
    return directory.listSync().whereType<Directory>().toList()
      ..sort((Directory a, Directory b) => a.path.compareTo(b.path));
  }

  static Future<Directory> participantDirectory(String participantId) async {
    final Directory root = await participantsDirectory();
    return _ensureDirectory(
      Directory('${root.path}/${safeFileToken(participantId)}'),
    );
  }

  static Future<File> participantProfileFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/profile.json');
  }

  static Future<File> currentUserFile() async {
    final Directory root = await appDirectory();
    return File('${root.path}/current_user_session.json');
  }

  static Future<File> dayRecordsFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/day_records.json');
  }

  static Future<Directory> calibrationsDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/calibrations'));
  }

  static Future<File> calibrationFile({
    required String participantId,
    required int studyDayIndex,
    required int version,
  }) async {
    final Directory directory = await calibrationsDirectory(participantId);
    return File(
      '${directory.path}/day_${studyDayIndex}_calibration_v$version.json',
    );
  }

  static Future<File> alignmentHistoryFile(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return File('${directory.path}/alignment_history.json');
  }

  static Future<Directory> baselineDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/baseline'));
  }

  static Future<File> baselineThresholdSettingsFile(
    String participantId,
  ) async {
    final Directory directory = await baselineDirectory(participantId);
    return File('${directory.path}/threshold_settings.json');
  }

  static Future<File> baselineAttemptFile({
    required String participantId,
    required int attemptIndex,
  }) async {
    final Directory directory = await baselineDirectory(participantId);
    return File('${directory.path}/attempt_$attemptIndex.json');
  }

  static Future<List<File>> listBaselineAttemptFiles(
    String participantId,
  ) async {
    final Directory directory = await baselineDirectory(participantId);
    return directory
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.contains('attempt_'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
  }

  static Future<Directory> sessionsDirectory(String participantId) async {
    final Directory directory = await participantDirectory(participantId);
    return _ensureDirectory(Directory('${directory.path}/sessions'));
  }

  static Future<Directory> sessionDayDirectory(
    String participantId,
    int studyDayIndex,
  ) async {
    final Directory sessions = await sessionsDirectory(participantId);
    return _ensureDirectory(Directory('${sessions.path}/day_$studyDayIndex'));
  }

  static Future<File> sessionSummaryFile({
    required String participantId,
    required int studyDayIndex,
    required int trainingIndex,
  }) async {
    final Directory directory = await sessionDayDirectory(
      participantId,
      studyDayIndex,
    );
    return File('${directory.path}/train_${trainingIndex}_summary.json');
  }
}

class ParticipantService {
  const ParticipantService._();

  static ParticipantProfile? _currentParticipantCache;

  static Future<ParticipantProfile?> getCurrentParticipant() async {
    if (_currentParticipantCache != null) {
      return _currentParticipantCache;
    }
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser == null) return null;
    final ParticipantProfile? profile = await loadParticipantProfile(
      currentUser.userInfo.participantId,
    );
    _currentParticipantCache = profile;
    return profile;
  }

  static Future<void> setCurrentParticipant(String participantId) async {
    final ParticipantProfile? profile = await loadParticipantProfile(
      participantId,
    );
    if (profile == null) return;
    _currentParticipantCache = profile;
    CalibrationService.clearCache();
    await CurrentUserStore.saveCurrentUser(
      PersistedUserSession(
        userInfo: UserRegistration(
          name: profile.displayName,
          participantId: profile.participantId,
        ),
        registeredAt: profile.studyStartDate,
      ),
    );
  }

  static Future<ParticipantProfile?> loadParticipantProfile(
    String participantId,
  ) async {
    if (_currentParticipantCache?.participantId == participantId) {
      return _currentParticipantCache;
    }
    final File file = await DibhDataPaths.participantProfileFile(participantId);
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    final ParticipantProfile profile = ParticipantProfile.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
    _currentParticipantCache = profile;
    return profile;
  }

  static Future<ParticipantProfile> createParticipantProfile(
    String participantId,
    String displayName,
  ) async {
    final ParticipantProfile? existing = await loadParticipantProfile(
      participantId,
    );
    final ParticipantProfile profile =
        existing?.copyWith(displayName: displayName) ??
        ParticipantProfile(
          participantId: participantId,
          displayName: displayName,
          createdAt: DateTime.now(),
          studyStartDate: DateTime.now(),
          baselineStatus: 'not_started',
          maxHoldAttemptsSec: const <double>[],
          maxHoldAttemptsCompleted: 0,
          baselineMaxHoldMeanSec: 0.0,
          targetHoldSec: 0.0,
          baselineCompletedAt: null,
          preferredHapticAmplitude: 180,
          preferredHapticPitchHz: 6.0,
          preferredFusionAxis: 'X',
          preferredInvertFusionSign: false,
          demographicSurvey: null,
        );
    await saveParticipantProfile(profile);
    return profile;
  }

  static Future<void> saveParticipantProfile(ParticipantProfile profile) async {
    final File file = await DibhDataPaths.participantProfileFile(
      profile.participantId,
    );
    await file.writeAsString(jsonEncode(profile.toJson()));
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser != null &&
        currentUser.userInfo.participantId == profile.participantId) {
      _currentParticipantCache = profile;
      await CurrentUserStore.saveCurrentUser(
        PersistedUserSession(
          userInfo: UserRegistration(
            name: profile.displayName,
            participantId: profile.participantId,
          ),
          registeredAt: profile.studyStartDate,
        ),
      );
    }
  }

  static void clearCache() {
    _currentParticipantCache = null;
  }
}

class DayTrainingService {
  const DayTrainingService._();

  static Future<List<DayTrainingRecord>> loadRecordsForParticipant(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.dayRecordsFile(participantId);
    if (!await file.exists()) return <DayTrainingRecord>[];
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return <DayTrainingRecord>[];
    final List<dynamic> decoded = jsonDecode(content) as List<dynamic>;
    final List<DayTrainingRecord> records = decoded
        .cast<Map<String, dynamic>>()
        .map(DayTrainingRecord.fromJson)
        .toList();
    records.sort((DayTrainingRecord a, DayTrainingRecord b) {
      final int dayCompare = a.studyDayIndex.compareTo(b.studyDayIndex);
      if (dayCompare != 0) return dayCompare;
      return a.calendarDate.compareTo(b.calendarDate);
    });
    return records;
  }

  static Future<void> _saveRecords(
    String participantId,
    List<DayTrainingRecord> records,
  ) async {
    final File file = await DibhDataPaths.dayRecordsFile(participantId);
    await file.writeAsString(
      jsonEncode(
        records.map((DayTrainingRecord item) => item.toJson()).toList(),
      ),
    );
  }

  static Future<DayTrainingRecord?> getTodayRecord(String participantId) async {
    final String today = dayStamp(DateTime.now());
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    return records.cast<DayTrainingRecord?>().firstWhere(
      (DayTrainingRecord? record) => record?.calendarDate == today,
      orElse: () => null,
    );
  }

  static Future<DayTrainingRecord?> getRecordForStudyDay(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    return records.cast<DayTrainingRecord?>().firstWhere(
      (DayTrainingRecord? record) => record?.studyDayIndex == studyDayIndex,
      orElse: () => null,
    );
  }

  static Future<DayTrainingRecord> getOrCreateTodayRecord(
    String participantId,
  ) async {
    final String today = dayStamp(DateTime.now());
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    final DayTrainingRecord? existing = records
        .cast<DayTrainingRecord?>()
        .firstWhere(
          (DayTrainingRecord? record) => record?.calendarDate == today,
          orElse: () => null,
        );
    if (existing != null) return existing;

    final ParticipantProfile? profile =
        await ParticipantService.loadParticipantProfile(participantId);
    final int nextStudyDayIndex = records.isEmpty
        ? 1
        : records
                  .map((DayTrainingRecord item) => item.studyDayIndex)
                  .reduce(max) +
              1;
    final DayTrainingRecord record = DayTrainingRecord(
      participantId: participantId,
      displayName: profile?.displayName ?? participantId,
      calendarDate: today,
      studyDayIndex: nextStudyDayIndex,
      activeDailyCalibrationProfileId: null,
      trainCount: 0,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    records.add(record);
    await _saveRecords(participantId, records);
    return record;
  }

  static Future<int> getStudyDayIndex(
    String participantId,
    String calendarDate,
  ) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      participantId,
    );
    final DayTrainingRecord? existing = records
        .cast<DayTrainingRecord?>()
        .firstWhere(
          (DayTrainingRecord? record) => record?.calendarDate == calendarDate,
          orElse: () => null,
        );
    if (existing != null) return existing.studyDayIndex;
    if (records.isEmpty) return 1;
    return records
            .map((DayTrainingRecord item) => item.studyDayIndex)
            .reduce(max) +
        1;
  }

  static Future<int> getNextTrainingIndex(
    String participantId,
    int studyDayIndex,
  ) async {
    final DayTrainingRecord? record = await getRecordForStudyDay(
      participantId,
      studyDayIndex,
    );
    return (record?.trainCount ?? 0) + 1;
  }

  static Future<void> saveDayRecord(DayTrainingRecord record) async {
    final List<DayTrainingRecord> records = await loadRecordsForParticipant(
      record.participantId,
    );
    final int index = records.indexWhere(
      (DayTrainingRecord item) =>
          item.studyDayIndex == record.studyDayIndex &&
          item.calendarDate == record.calendarDate,
    );
    if (index >= 0) {
      records[index] = record;
    } else {
      records.add(record);
    }
    await _saveRecords(record.participantId, records);
  }

  static Future<void> setActiveCalibrationProfileId({
    required String participantId,
    required int studyDayIndex,
    required String calibrationProfileId,
  }) async {
    final DayTrainingRecord record = await getOrCreateTodayRecord(
      participantId,
    );
    final DayTrainingRecord updated = record.copyWith(
      activeDailyCalibrationProfileId: calibrationProfileId,
      updatedAt: DateTime.now(),
    );
    await saveDayRecord(
      updated.studyDayIndex == studyDayIndex
          ? updated
          : updated.copyWith(studyDayIndex: studyDayIndex),
    );
  }

  static Future<void> registerCompletedTraining({
    required String participantId,
    required int studyDayIndex,
    required int trainingIndex,
  }) async {
    final DayTrainingRecord? existing = await getRecordForStudyDay(
      participantId,
      studyDayIndex,
    );
    if (existing == null) return;
    await saveDayRecord(
      existing.copyWith(
        trainCount: max(existing.trainCount, trainingIndex),
        updatedAt: DateTime.now(),
      ),
    );
  }
}

class CalibrationService {
  const CalibrationService._();

  static DailyCalibrationProfile? _cachedCalibration;
  static String? _currentCalibrationKey;

  static void clearCache() {
    _cachedCalibration = null;
    _currentCalibrationKey = null;
  }

  static Future<List<DailyCalibrationProfile>> listCalibrationsForParticipant(
    String participantId,
  ) async {
    final Directory directory = await DibhDataPaths.calibrationsDirectory(
      participantId,
    );
    final List<File> files =
        directory
            .listSync()
            .whereType<File>()
            .where((File file) => file.path.endsWith('.json'))
            .toList()
          ..sort((File a, File b) => a.path.compareTo(b.path));
    final List<DailyCalibrationProfile> profiles = <DailyCalibrationProfile>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      profiles.add(
        DailyCalibrationProfile.fromJson(
          jsonDecode(content) as Map<String, dynamic>,
        ),
      );
    }
    profiles.sort((DailyCalibrationProfile a, DailyCalibrationProfile b) {
      final int dayCompare = a.studyDayIndex.compareTo(b.studyDayIndex);
      if (dayCompare != 0) return dayCompare;
      final int versionCompare = a.version.compareTo(b.version);
      if (versionCompare != 0) return versionCompare;
      return a.createdAt.compareTo(b.createdAt);
    });
    return profiles;
  }

  static Future<int> nextCalibrationVersion(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<DailyCalibrationProfile> profiles =
        await listCalibrationsForParticipant(participantId);
    final List<DailyCalibrationProfile> matching = profiles
        .where(
          (DailyCalibrationProfile profile) =>
              profile.studyDayIndex == studyDayIndex,
        )
        .toList();
    if (matching.isEmpty) return 1;
    return matching
            .map((DailyCalibrationProfile item) => item.version)
            .reduce(max) +
        1;
  }

  static Future<DailyCalibrationProfile?> getDailyCalibration(
    String participantId,
    int studyDayIndex,
  ) async {
    final String cachePrefix = '$participantId:$studyDayIndex:';
    if (_cachedCalibration != null &&
        _currentCalibrationKey != null &&
        _currentCalibrationKey!.startsWith(cachePrefix)) {
      return _cachedCalibration;
    }
    final DayTrainingRecord? dayRecord =
        await DayTrainingService.getRecordForStudyDay(
          participantId,
          studyDayIndex,
        );
    final List<DailyCalibrationProfile> profiles =
        await listCalibrationsForParticipant(participantId);
    final List<DailyCalibrationProfile> matching = profiles
        .where(
          (DailyCalibrationProfile profile) =>
              profile.studyDayIndex == studyDayIndex,
        )
        .toList();
    if (matching.isEmpty) return null;

    DailyCalibrationProfile? selected;
    final String? activeId = dayRecord?.activeDailyCalibrationProfileId;
    if (activeId != null) {
      selected = matching.cast<DailyCalibrationProfile?>().firstWhere(
        (DailyCalibrationProfile? profile) =>
            profile?.calibrationProfileId == activeId,
        orElse: () => null,
      );
    }
    selected ??= matching.last;
    final String cacheKey =
        '$participantId:$studyDayIndex:${selected.calibrationProfileId}';
    _cachedCalibration = selected;
    _currentCalibrationKey = cacheKey;
    return selected;
  }

  static Future<DailyCalibrationProfile?> getActiveDailyCalibration(
    String participantId,
    int studyDayIndex,
  ) async {
    return getDailyCalibration(participantId, studyDayIndex);
  }

  static Future<DailyCalibrationProfile> saveDailyCalibration(
    DailyCalibrationProfile profile,
  ) async {
    final int version = profile.version > 0
        ? profile.version
        : await nextCalibrationVersion(
            profile.participantId,
            profile.studyDayIndex,
          );
    final DailyCalibrationProfile stored = profile.version == version
        ? profile
        : DailyCalibrationProfile.fromBase(
            base: profile,
            participantId: profile.participantId,
            displayName: profile.displayName,
            calendarDate: profile.calendarDate,
            studyDayIndex: profile.studyDayIndex,
            version: version,
          );
    final File file = await DibhDataPaths.calibrationFile(
      participantId: stored.participantId,
      studyDayIndex: stored.studyDayIndex,
      version: stored.version,
    );
    await file.writeAsString(jsonEncode(stored.toJson()));
    await DayTrainingService.setActiveCalibrationProfileId(
      participantId: stored.participantId,
      studyDayIndex: stored.studyDayIndex,
      calibrationProfileId: stored.calibrationProfileId,
    );
    _cachedCalibration = stored;
    _currentCalibrationKey =
        '${stored.participantId}:${stored.studyDayIndex}:${stored.calibrationProfileId}';
    return stored;
  }

  static Future<List<SessionAlignmentProfile>> loadAlignmentHistory(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.alignmentHistoryFile(participantId);
    if (!await file.exists()) return <SessionAlignmentProfile>[];
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return <SessionAlignmentProfile>[];
    final List<dynamic> decoded = jsonDecode(content) as List<dynamic>;
    return decoded
        .cast<Map<String, dynamic>>()
        .map(SessionAlignmentProfile.fromJson)
        .toList()
      ..sort((a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp));
  }

  static Future<void> appendAlignmentProfile(
    SessionAlignmentProfile profile,
  ) async {
    final File file = await DibhDataPaths.alignmentHistoryFile(profile.userId);
    final List<SessionAlignmentProfile> history = await loadAlignmentHistory(
      profile.userId,
    );
    history.add(profile);
    await file.writeAsString(
      jsonEncode(
        history.map((SessionAlignmentProfile item) => item.toJson()).toList(),
      ),
    );
  }
}

class CalibrationProfileStore {
  const CalibrationProfileStore._();

  static Future<FullCalibrationProfile?> loadProfile(String userId) async {
    final DayTrainingRecord? todayRecord =
        await DayTrainingService.getTodayRecord(userId);
    if (todayRecord == null) return null;
    return CalibrationService.getActiveDailyCalibration(
      userId,
      todayRecord.studyDayIndex,
    );
  }

  static Future<void> saveProfile(FullCalibrationProfile profile) async {
    if (profile is DailyCalibrationProfile) {
      await CalibrationService.saveDailyCalibration(profile);
      return;
    }

    final ParticipantProfile? participant =
        await ParticipantService.loadParticipantProfile(profile.userId);
    final DayTrainingRecord dayRecord =
        await DayTrainingService.getOrCreateTodayRecord(profile.userId);
    final DailyCalibrationProfile wrapped = DailyCalibrationProfile.fromBase(
      base: profile,
      participantId: profile.userId,
      displayName: participant?.displayName ?? profile.userId,
      calendarDate: dayRecord.calendarDate,
      studyDayIndex: dayRecord.studyDayIndex,
      version: await CalibrationService.nextCalibrationVersion(
        profile.userId,
        dayRecord.studyDayIndex,
      ),
    );
    await CalibrationService.saveDailyCalibration(wrapped);
  }

  static Future<List<SessionAlignmentProfile>> loadAlignmentHistory() async {
    final List<Directory> participants =
        await DibhDataPaths.listParticipantDirectories();
    final List<SessionAlignmentProfile> history = <SessionAlignmentProfile>[];
    for (final Directory directory in participants) {
      final String participantId = directory.path
          .split(Platform.pathSeparator)
          .last;
      history.addAll(
        await CalibrationService.loadAlignmentHistory(participantId),
      );
    }
    history.sort(
      (a, b) => a.alignmentTimestamp.compareTo(b.alignmentTimestamp),
    );
    return history;
  }

  static Future<void> appendAlignmentProfile(
    SessionAlignmentProfile profile,
  ) async {
    await CalibrationService.appendAlignmentProfile(profile);
  }

  static Future<int> nextTrainingIndex({
    required String userId,
    required String day,
  }) async {
    final int studyDayIndex = await DayTrainingService.getStudyDayIndex(
      userId,
      day,
    );
    return DayTrainingService.getNextTrainingIndex(userId, studyDayIndex);
  }
}

class BaselineDataService {
  const BaselineDataService._();

  static Future<BaselineThresholdSelection?> loadThresholdSelection(
    String participantId,
  ) async {
    final File file = await DibhDataPaths.baselineThresholdSettingsFile(
      participantId,
    );
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    return BaselineThresholdSelection.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
  }

  static Future<void> saveThresholdSelection(
    BaselineThresholdSelection selection,
  ) async {
    final File file = await DibhDataPaths.baselineThresholdSettingsFile(
      selection.participantId,
    );
    await file.writeAsString(jsonEncode(selection.toJson()));
  }

  static Future<List<BaselineAttemptRecord>> loadAttemptRecords(
    String participantId,
  ) async {
    final List<File> files = await DibhDataPaths.listBaselineAttemptFiles(
      participantId,
    );
    final List<BaselineAttemptRecord> records = <BaselineAttemptRecord>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      records.add(
        BaselineAttemptRecord.fromJson(
          jsonDecode(content) as Map<String, dynamic>,
        ),
      );
    }
    records.sort((a, b) => a.attemptIndex.compareTo(b.attemptIndex));
    return records;
  }

  static Future<void> saveAttemptRecord(BaselineAttemptRecord record) async {
    final File file = await DibhDataPaths.baselineAttemptFile(
      participantId: record.participantId,
      attemptIndex: record.attemptIndex,
    );
    await file.writeAsString(jsonEncode(record.toJson()));
    await saveThresholdSelection(record.thresholdSettingsUsed);
  }

  static Future<void> clearAttempts(String participantId) async {
    final List<File> files = await DibhDataPaths.listBaselineAttemptFiles(
      participantId,
    );
    for (final File file in files) {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }
}

class CurrentUserStore {
  const CurrentUserStore._();

  static Future<PersistedUserSession?> loadCurrentUser() async {
    final File file = await DibhDataPaths.currentUserFile();
    if (!await file.exists()) return null;
    final String content = await file.readAsString();
    if (content.trim().isEmpty) return null;
    return PersistedUserSession.fromJson(
      jsonDecode(content) as Map<String, dynamic>,
    );
  }

  static Future<void> saveCurrentUser(PersistedUserSession session) async {
    final File file = await DibhDataPaths.currentUserFile();
    await file.writeAsString(jsonEncode(session.toJson()));
  }

  static Future<void> clear() async {
    final File file = await DibhDataPaths.currentUserFile();
    if (await file.exists()) {
      await file.delete();
    }
    ParticipantService.clearCache();
    CalibrationService.clearCache();
  }
}

Future<void> persistCurrentUserSession({
  required UserRegistration userInfo,
  required DateTime fallbackRegisteredAt,
}) async {
  final ParticipantProfile? participant =
      await ParticipantService.loadParticipantProfile(userInfo.participantId);
  final PersistedUserSession? existing =
      await CurrentUserStore.loadCurrentUser();
  final DateTime registeredAt =
      participant?.studyStartDate ??
      ((existing != null &&
              existing.userInfo.participantId == userInfo.participantId)
          ? existing.registeredAt
          : fallbackRegisteredAt);
  await CurrentUserStore.saveCurrentUser(
    PersistedUserSession(
      userInfo: UserRegistration(
        name: participant?.displayName ?? userInfo.name,
        participantId: userInfo.participantId,
      ),
      registeredAt: registeredAt,
    ),
  );
}

class TrainingSessionStore {
  const TrainingSessionStore._();

  static Future<List<TrainingSessionSummary>> loadAll() async {
    final List<TrainingSessionSummary> summaries = <TrainingSessionSummary>[];
    final List<Directory> participants =
        await DibhDataPaths.listParticipantDirectories();
    for (final Directory directory in participants) {
      final String participantId = directory.path
          .split(Platform.pathSeparator)
          .last;
      summaries.addAll(await loadForUser(participantId));
    }
    summaries.sort((a, b) => a.completedAt.compareTo(b.completedAt));
    return summaries;
  }

  static Future<List<TrainingSessionSummary>> loadForUser(String userId) async {
    final Directory sessionsDirectory = await DibhDataPaths.sessionsDirectory(
      userId,
    );
    if (!await sessionsDirectory.exists()) {
      return <TrainingSessionSummary>[];
    }
    final List<File> files =
        sessionsDirectory
            .listSync(recursive: true)
            .whereType<File>()
            .where((File file) => file.path.endsWith('_summary.json'))
            .toList()
          ..sort((File a, File b) => a.path.compareTo(b.path));
    final List<TrainingSessionSummary> summaries = <TrainingSessionSummary>[];
    for (final File file in files) {
      final String content = await file.readAsString();
      if (content.trim().isEmpty) continue;
      final TrainingSessionSummary summary = TrainingSessionSummary.fromJson(
        jsonDecode(content) as Map<String, dynamic>,
      );
      summaries.add(
        summary.summaryJsonPath.isEmpty
            ? TrainingSessionSummary(
                userId: summary.userId,
                displayName: summary.displayName,
                sessionId: summary.sessionId,
                day: summary.day,
                studyDayIndex: summary.studyDayIndex,
                trainingIndex: summary.trainingIndex,
                completedAt: summary.completedAt,
                bestHoldDurationSec: summary.bestHoldDurationSec,
                holdRmsDeg: summary.holdRmsDeg,
                holdVarianceDeg: summary.holdVarianceDeg,
                failureCount: summary.failureCount,
                missionCompleted: summary.missionCompleted,
                alignmentPassed: summary.alignmentPassed,
                alignmentFailureReason: summary.alignmentFailureReason,
                calibrationProfileIdUsed: summary.calibrationProfileIdUsed,
                thresholdSource: summary.thresholdSource,
                fullRecalibrationTriggered: summary.fullRecalibrationTriggered,
                currentRestCenter: summary.currentRestCenter,
                currentAnchorHoldCenter: summary.currentAnchorHoldCenter,
                currentRestToHoldDelta: summary.currentRestToHoldDelta,
                sessionTargetHoldCenter: summary.sessionTargetHoldCenter,
                sessionHoldMin: summary.sessionHoldMin,
                sessionHoldMax: summary.sessionHoldMax,
                csvPath: summary.csvPath,
                summaryJsonPath: file.path,
                targetHoldSec: summary.targetHoldSec,
                baselineMaximumHoldSec: summary.baselineMaximumHoldSec,
                microBreathingWarningCount: summary.microBreathingWarningCount,
                microBreathingRedoRequired: summary.microBreathingRedoRequired,
                microBreathingEventTimesMs: summary.microBreathingEventTimesMs,
                microBreathingWindowSec: summary.microBreathingWindowSec,
                microBreathingRobustPeakToPeakValues:
                    summary.microBreathingRobustPeakToPeakValues,
                microBreathingInsideBandRatios:
                    summary.microBreathingInsideBandRatios,
                microBreathingValidTurningPointCounts:
                    summary.microBreathingValidTurningPointCounts,
                microBreathingValidPeakCounts:
                    summary.microBreathingValidPeakCounts,
                microBreathingValidTroughCounts:
                    summary.microBreathingValidTroughCounts,
                microBreathingDetectionEnabled:
                    summary.microBreathingDetectionEnabled,
                microBreathingDetectionMethod:
                    summary.microBreathingDetectionMethod,
                redoReason: summary.redoReason,
              )
            : summary,
      );
    }
    summaries.sort((a, b) => a.completedAt.compareTo(b.completedAt));
    return summaries;
  }

  static Future<TrainingSessionSummary> appendSummary(
    TrainingSessionSummary summary,
  ) async {
    final File file = await DibhDataPaths.sessionSummaryFile(
      participantId: summary.userId,
      studyDayIndex: summary.studyDayIndex,
      trainingIndex: summary.trainingIndex,
    );
    final TrainingSessionSummary stored = TrainingSessionSummary(
      userId: summary.userId,
      displayName: summary.displayName,
      sessionId: summary.sessionId,
      day: summary.day,
      studyDayIndex: summary.studyDayIndex,
      trainingIndex: summary.trainingIndex,
      completedAt: summary.completedAt,
      bestHoldDurationSec: summary.bestHoldDurationSec,
      holdRmsDeg: summary.holdRmsDeg,
      holdVarianceDeg: summary.holdVarianceDeg,
      failureCount: summary.failureCount,
      missionCompleted: summary.missionCompleted,
      alignmentPassed: summary.alignmentPassed,
      alignmentFailureReason: summary.alignmentFailureReason,
      calibrationProfileIdUsed: summary.calibrationProfileIdUsed,
      thresholdSource: summary.thresholdSource,
      fullRecalibrationTriggered: summary.fullRecalibrationTriggered,
      currentRestCenter: summary.currentRestCenter,
      currentAnchorHoldCenter: summary.currentAnchorHoldCenter,
      currentRestToHoldDelta: summary.currentRestToHoldDelta,
      sessionTargetHoldCenter: summary.sessionTargetHoldCenter,
      sessionHoldMin: summary.sessionHoldMin,
      sessionHoldMax: summary.sessionHoldMax,
      csvPath: summary.csvPath,
      summaryJsonPath: file.path,
      targetHoldSec: summary.targetHoldSec,
      baselineMaximumHoldSec: summary.baselineMaximumHoldSec,
      microBreathingWarningCount: summary.microBreathingWarningCount,
      microBreathingRedoRequired: summary.microBreathingRedoRequired,
      microBreathingEventTimesMs: summary.microBreathingEventTimesMs,
      microBreathingWindowSec: summary.microBreathingWindowSec,
      microBreathingRobustPeakToPeakValues:
          summary.microBreathingRobustPeakToPeakValues,
      microBreathingInsideBandRatios: summary.microBreathingInsideBandRatios,
      microBreathingValidTurningPointCounts:
          summary.microBreathingValidTurningPointCounts,
      microBreathingValidPeakCounts: summary.microBreathingValidPeakCounts,
      microBreathingValidTroughCounts: summary.microBreathingValidTroughCounts,
      microBreathingDetectionEnabled: summary.microBreathingDetectionEnabled,
      microBreathingDetectionMethod: summary.microBreathingDetectionMethod,
      redoReason: summary.redoReason,
    );
    await file.writeAsString(jsonEncode(stored.toJson()));
    await DayTrainingService.registerCompletedTraining(
      participantId: stored.userId,
      studyDayIndex: stored.studyDayIndex,
      trainingIndex: stored.trainingIndex,
    );
    return stored;
  }
}

class TrainingLogService {
  const TrainingLogService._();

  static Future<List<TrainingSessionRecord>>
  loadSessionsForCurrentUser() async {
    final PersistedUserSession? currentUser =
        await CurrentUserStore.loadCurrentUser();
    if (currentUser == null) return <TrainingSessionRecord>[];
    return loadSessionsForParticipant(currentUser.userInfo.participantId);
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForParticipant(
    String participantId,
  ) async {
    final ParticipantProfile? participant =
        await ParticipantService.loadParticipantProfile(participantId);
    final DateTime registeredAt = participant?.studyStartDate ?? DateTime.now();
    final List<TrainingSessionSummary> summaries =
        await TrainingSessionStore.loadForUser(participantId);
    return summaries
        .map(
          (TrainingSessionSummary summary) => TrainingSessionRecord.fromSummary(
            summary: summary,
            registeredAt: registeredAt,
            summaryJsonPath: summary.summaryJsonPath,
          ),
        )
        .toList();
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForUser(
    String userId, {
    DateTime? registeredAt,
  }) async {
    return loadSessionsForParticipant(userId);
  }

  static Future<List<TrainingSessionRecord>> loadSessionsForDay(
    String participantId,
    int studyDayIndex,
  ) async {
    final List<TrainingSessionRecord> sessions =
        await loadSessionsForParticipant(participantId);
    return sessions
        .where(
          (TrainingSessionRecord item) => item.studyDayIndex == studyDayIndex,
        )
        .toList()
      ..sort((a, b) => a.trainingIndex.compareTo(b.trainingIndex));
  }

  static Future<void> saveTrainingSession(
    TrainingSessionRecord record,
    List<String> rawSamples,
  ) async {
    final TrainingSessionSummary summary = TrainingSessionSummary(
      userId: record.participantId,
      displayName: record.displayName,
      sessionId: record.sessionId,
      day: dayStamp(record.calendarDate),
      studyDayIndex: record.studyDayIndex,
      trainingIndex: record.trainingIndex,
      completedAt: record.endTime ?? record.startTime ?? DateTime.now(),
      bestHoldDurationSec: record.durationSec ?? 0.0,
      holdRmsDeg: record.rms ?? 0.0,
      holdVarianceDeg: record.variance ?? 0.0,
      failureCount: record.failureCount ?? 0,
      missionCompleted: true,
      alignmentPassed: record.alignmentPassed,
      alignmentFailureReason: record.alignmentFailureReason,
      calibrationProfileIdUsed: record.calibrationProfileIdUsed,
      thresholdSource: 'reused_shifted_profile',
      fullRecalibrationTriggered: false,
      currentRestCenter: null,
      currentAnchorHoldCenter: null,
      currentRestToHoldDelta: null,
      sessionTargetHoldCenter: null,
      sessionHoldMin: null,
      sessionHoldMax: null,
      csvPath: record.rawCsvPath,
      summaryJsonPath: record.summaryJsonPath,
      targetHoldSec: 0.0,
      baselineMaximumHoldSec: 0.0,
      microBreathingWarningCount: record.microBreathingWarningCount,
      microBreathingRedoRequired: record.microBreathingRedoRequired,
      redoReason: record.redoReason,
    );
    await TrainingSessionStore.appendSummary(summary);
  }
}

FullCalibrationProfile buildFullCalibrationProfile({
  required UserRegistration userInfo,
  required PredeterminedSetupResult setupResult,
  required HoldCalibrationResult calibrationResult,
  required double fullCalibrationRestCenter,
}) {
  final double holdCenter = meanOf(
    calibrationResult.trials.map((trial) => trial.meanAngleDeg).toList(),
  );
  final double holdBandHalfWidth =
      (calibrationResult.holdMaxAngleDeg - calibrationResult.holdMinAngleDeg) /
      2.0;
  final List<double> holdRmsValues = calibrationResult.trials
      .map((trial) => trial.stdDevDeg)
      .toList();
  final double stabilityRmsThreshold = max(0.8, meanOf(holdRmsValues) * 1.2);
  final double stabilityVarianceThreshold = max(
    0.6,
    meanOf(holdRmsValues.map((value) => value * value).toList()) * 1.2,
  );
  final double restToHoldDelta = holdCenter - fullCalibrationRestCenter;
  final DateTime now = DateTime.now();

  return FullCalibrationProfile(
    userId: userInfo.participantId,
    calibrationProfileId:
        'cal_${safeFileToken(userInfo.participantId)}_${now.millisecondsSinceEpoch}',
    createdAt: now,
    baselineMaxHoldMeanSec: setupResult.averageMaximumHoldSeconds,
    targetHoldSec: setupResult.targetHoldSeconds,
    fullCalibrationRestCenter: fullCalibrationRestCenter,
    fullCalibrationHoldCenter: holdCenter,
    restToHoldDelta: restToHoldDelta,
    holdBandHalfWidth: holdBandHalfWidth,
    holdMinRelative:
        calibrationResult.holdMinAngleDeg - fullCalibrationRestCenter,
    holdMaxRelative:
        calibrationResult.holdMaxAngleDeg - fullCalibrationRestCenter,
    stabilityRmsThreshold: stabilityRmsThreshold,
    stabilityVarianceThreshold: stabilityVarianceThreshold,
    entryVelocityThreshold: calibrationResult.holdEntryVelocityThresholdDegS,
    exitVelocityThreshold: calibrationResult.holdReentryVelocityThresholdDegS,
    dropoutGraceMs: calibrationResult.dropoutGraceMs,
    samplingRateHz: 100.0,
    signalQualitySummary:
        'rest=${fullCalibrationRestCenter.toStringAsFixed(2)}°; hold=${holdCenter.toStringAsFixed(2)}°; '
        'delta=${restToHoldDelta.toStringAsFixed(2)}°; hold_rms=${meanOf(holdRmsValues).toStringAsFixed(2)}°',
    fusionAxis: calibrationResult.fusionAxis,
    invertFusionSign: calibrationResult.invertFusionSign,
    holdEntryPaddingDeg: calibrationResult.holdEntryPaddingDeg,
    holdExitPaddingDeg: calibrationResult.holdExitPaddingDeg,
    holdExitVarianceMultiplier: calibrationResult.holdExitVarianceMultiplier,
    holdStableRequiredMs: calibrationResult.holdStableRequiredMs,
    holdReentryStableRequiredMs: calibrationResult.holdReentryStableRequiredMs,
    preferredHapticAmplitude: setupResult.hapticAmplitude,
    preferredHapticPitchHz: setupResult.hapticPitchHz,
  );
}

PredeterminedSetupResult buildSetupResultFromProfile(
  FullCalibrationProfile profile,
) {
  final double ratio = profile.baselineMaxHoldMeanSec <= 0
      ? 0.70
      : (profile.targetHoldSec / profile.baselineMaxHoldMeanSec)
            .clamp(0.05, 1.5)
            .toDouble();
  return PredeterminedSetupResult(
    averageMaximumHoldSeconds: profile.baselineMaxHoldMeanSec,
    targetHoldRatio: ratio,
    targetHoldSeconds: profile.targetHoldSec,
    hapticAmplitude: profile.preferredHapticAmplitude,
    hapticPitchHz: profile.preferredHapticPitchHz,
    hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(
      profile.preferredHapticPitchHz,
    ),
    fusionAxis: profile.fusionAxis,
    invertFusionSign: profile.invertFusionSign,
    trials: const <MaximumHoldTrialResult>[],
  );
}

PredeterminedSetupResult buildSetupResultFromParticipantProfile(
  ParticipantProfile profile,
) {
  final double ratio = profile.baselineMaxHoldMeanSec <= 0
      ? 0.70
      : (profile.targetHoldSec / profile.baselineMaxHoldMeanSec)
            .clamp(0.05, 1.5)
            .toDouble();
  return PredeterminedSetupResult(
    averageMaximumHoldSeconds: profile.baselineMaxHoldMeanSec,
    targetHoldRatio: ratio,
    targetHoldSeconds: profile.targetHoldSec,
    hapticAmplitude: profile.preferredHapticAmplitude,
    hapticPitchHz: profile.preferredHapticPitchHz,
    hapticPulsePeriodMs: pulsePeriodMsFromPitchHz(
      profile.preferredHapticPitchHz,
    ),
    fusionAxis: profile.preferredFusionAxis,
    invertFusionSign: profile.preferredInvertFusionSign,
    trials: const <MaximumHoldTrialResult>[],
  );
}

SessionAlignmentProfile buildFullRecalibrationAlignmentProfile({
  required UserRegistration userInfo,
  required FullCalibrationProfile calibrationProfile,
  required int trainingIndex,
}) {
  final DateTime now = DateTime.now();
  final double sessionTargetHoldCenter =
      calibrationProfile.fullCalibrationHoldCenter;
  return SessionAlignmentProfile(
    userId: userInfo.participantId,
    sessionId: 'sess_${now.millisecondsSinceEpoch}',
    day: dayStamp(now),
    studyDayIndex: calibrationProfile is DailyCalibrationProfile
        ? calibrationProfile.studyDayIndex
        : 1,
    trainingIndex: trainingIndex,
    alignmentTimestamp: now,
    currentRestCenter: calibrationProfile.fullCalibrationRestCenter,
    currentAnchorHoldCenter: calibrationProfile.fullCalibrationHoldCenter,
    currentRestToHoldDelta: calibrationProfile.restToHoldDelta,
    deltaErrorAbs: 0.0,
    deltaErrorRatio: 1.0,
    alignmentPassed: true,
    alignmentFailureReason: '',
    sessionTargetHoldCenter: sessionTargetHoldCenter,
    sessionHoldMin:
        sessionTargetHoldCenter - calibrationProfile.holdBandHalfWidth,
    sessionHoldMax:
        sessionTargetHoldCenter + calibrationProfile.holdBandHalfWidth,
    calibrationProfileIdUsed: calibrationProfile.calibrationProfileId,
    fullRecalibrationTriggered: true,
    thresholdSource: 'full_recalibration',
  );
}

HoldCalibrationResult buildSessionCalibrationResult({
  required FullCalibrationProfile calibrationProfile,
  required SessionAlignmentProfile alignmentProfile,
  HoldCalibrationResult? calibrationTemplate,
}) {
  final HoldCalibrationResult template =
      calibrationTemplate ??
      buildCalibrationTemplateFromProfile(calibrationProfile);
  final double targetCenter =
      alignmentProfile.sessionTargetHoldCenter ??
      calibrationProfile.fullCalibrationHoldCenter;
  final double holdMin =
      alignmentProfile.sessionHoldMin ??
      (targetCenter - calibrationProfile.holdBandHalfWidth);
  final double holdMax =
      alignmentProfile.sessionHoldMax ??
      (targetCenter + calibrationProfile.holdBandHalfWidth);

  return template.copyWith(
    holdMinAngleDeg: holdMin,
    holdMaxAngleDeg: holdMax,
    holdEntryPaddingDeg: calibrationProfile.holdEntryPaddingDeg,
    holdExitPaddingDeg: calibrationProfile.holdExitPaddingDeg,
    holdVarianceThresholdDeg: calibrationProfile.stabilityRmsThreshold,
    holdExitVarianceMultiplier: calibrationProfile.holdExitVarianceMultiplier,
    holdEntryVelocityThresholdDegS: calibrationProfile.entryVelocityThreshold,
    holdReentryVelocityThresholdDegS: calibrationProfile.exitVelocityThreshold,
    holdStableRequiredMs: calibrationProfile.holdStableRequiredMs,
    holdReentryStableRequiredMs: calibrationProfile.holdReentryStableRequiredMs,
    dropoutGraceMs: calibrationProfile.dropoutGraceMs,
    fusionAxis: calibrationProfile.fusionAxis,
    invertFusionSign: calibrationProfile.invertFusionSign,
  );
}

HoldCalibrationResult buildCalibrationTemplateFromProfile(
  FullCalibrationProfile profile,
) {
  final double holdMin =
      profile.fullCalibrationHoldCenter - profile.holdBandHalfWidth;
  final double holdMax =
      profile.fullCalibrationHoldCenter + profile.holdBandHalfWidth;
  return HoldCalibrationResult(
    inhaleSeconds: 4,
    holdSeconds: 4,
    exhaleSeconds: 4,
    holdMinAngleDeg: holdMin,
    holdMaxAngleDeg: holdMax,
    holdEntryPaddingDeg: profile.holdEntryPaddingDeg,
    holdExitPaddingDeg: profile.holdExitPaddingDeg,
    holdVarianceThresholdDeg: profile.stabilityRmsThreshold,
    holdExitVarianceMultiplier: profile.holdExitVarianceMultiplier,
    holdEntryVelocityThresholdDegS: profile.entryVelocityThreshold,
    holdReentryVelocityThresholdDegS: profile.exitVelocityThreshold,
    holdStableRequiredMs: profile.holdStableRequiredMs,
    holdReentryStableRequiredMs: profile.holdReentryStableRequiredMs,
    dropoutGraceMs: profile.dropoutGraceMs,
    fusionAxis: profile.fusionAxis,
    invertFusionSign: profile.invertFusionSign,
    trials: const <TrialHoldStats>[],
  );
}
