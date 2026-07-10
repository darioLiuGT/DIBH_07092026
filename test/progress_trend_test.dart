import 'package:dibh_demo/dibh_demo.dart';
import 'package:flutter_test/flutter_test.dart';

TrainingSessionRecord _record({
  required String id,
  required int day,
  required int session,
  required double? duration,
  required double? rms,
  required double? variance,
  DateTime? start,
}) {
  final DateTime timestamp = start ?? DateTime(2026, 5, day, 9, session * 10);
  return TrainingSessionRecord(
    sessionId: id,
    participantId: 'user-1',
    displayName: 'User 1',
    calendarDate: DateTime(2026, 5, day),
    studyDayIndex: day,
    trainingIndex: session,
    startTime: timestamp,
    endTime: timestamp,
    durationSec: duration,
    rms: rms,
    variance: variance,
    failureCount: 0,
    alignmentPassed: true,
    alignmentFailureReason: '',
    calibrationProfileIdUsed: 'profile-1',
    rawCsvPath: '/tmp/$id.csv',
    summaryJsonPath: '/tmp/summary.json',
  );
}

void main() {
  test('safePctChange handles nulls and zero safely', () {
    expect(safePctChange(null, 10), isNull);
    expect(safePctChange(0, 10), isNull);
    expect(safePctChange(10, null), isNull);
    expect(safePctChange(10, 15), closeTo(50.0, 1e-9));
  });

  test('getSortedCompletedSessions filters invalid records and sorts them', () {
    final List<TrainingSessionRecord> sorted = getSortedCompletedSessions([
      _record(
        id: 'late',
        day: 2,
        session: 2,
        duration: 50,
        rms: 0.2,
        variance: 0.1,
      ),
      _record(
        id: 'invalid',
        day: 1,
        session: 1,
        duration: null,
        rms: 0.2,
        variance: 0.1,
      ),
      _record(
        id: 'early',
        day: 1,
        session: 3,
        duration: 45,
        rms: 0.3,
        variance: 0.2,
      ),
    ]);

    expect(sorted.map((TrainingSessionRecord record) => record.sessionId), [
      'early',
      'late',
    ]);
  });

  test('buildConsecutiveSessionTrend computes chronological deltas', () {
    final List<SessionDeltaPoint> trend = buildConsecutiveSessionTrend([
      _record(
        id: 'd1s1',
        day: 1,
        session: 1,
        duration: 40,
        rms: 1.0,
        variance: 2.0,
      ),
      _record(
        id: 'd1s2',
        day: 1,
        session: 2,
        duration: 60,
        rms: 0.8,
        variance: 1.5,
      ),
      _record(
        id: 'd2s1',
        day: 2,
        session: 1,
        duration: 54,
        rms: 1.2,
        variance: 1.2,
      ),
    ]);

    expect(trend, hasLength(2));
    expect(trend.first.label, 'D1-S2');
    expect(trend.first.durationPctChange, closeTo(50.0, 1e-9));
    expect(trend.first.rmsPctChange, closeTo(-20.0, 1e-9));
    expect(trend.first.variancePctChange, closeTo(-25.0, 1e-9));

    expect(trend.last.label, 'D2-S1');
    expect(trend.last.durationPctChange, closeTo(-10.0, 1e-9));
    expect(trend.last.rmsPctChange, closeTo(50.0, 1e-9));
    expect(trend.last.variancePctChange, closeTo(-20.0, 1e-9));
  });

  test('buildPerSessionIndexTrend aggregates by session index', () {
    final List<SessionAggregatePoint> aggregates = buildPerSessionIndexTrend([
      _record(
        id: 'd1s1',
        day: 1,
        session: 1,
        duration: 60,
        rms: 0.6,
        variance: 0.3,
      ),
      _record(
        id: 'd2s1',
        day: 2,
        session: 1,
        duration: 90,
        rms: 0.3,
        variance: 0.2,
      ),
      _record(
        id: 'd1s2',
        day: 1,
        session: 2,
        duration: 75,
        rms: 0.5,
        variance: 0.25,
      ),
    ]);

    expect(aggregates, hasLength(2));
    expect(aggregates.first.trainingIndex, 1);
    expect(aggregates.first.meanDuration, closeTo(75.0, 1e-9));
    expect(aggregates.first.sdDuration, closeTo(21.2132, 1e-3));
    expect(aggregates.first.meanRms, closeTo(0.45, 1e-9));
    expect(aggregates.first.sdRms, closeTo(0.2121, 1e-3));
    expect(aggregates.first.count, 2);

    expect(aggregates.last.trainingIndex, 2);
    expect(aggregates.last.meanDuration, closeTo(75.0, 1e-9));
    expect(aggregates.last.sdDuration, isNull);
    expect(aggregates.last.count, 1);
  });
}
