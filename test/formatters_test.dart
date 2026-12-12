import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/domain/duration_formatter.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/ui/formatters/date_time_formatter.dart';

void main() {
  test('Elapsed sessions show seconds without wrapping at midnight', () {
    expect(formatElapsed(const Duration(seconds: -1)), '00:00');
    expect(formatElapsed(const Duration(seconds: 7)), '00:07');
    expect(formatElapsed(const Duration(seconds: 3599)), '59:59');
    expect(formatElapsed(const Duration(hours: 1)), '1:00:00');
    expect(formatElapsed(const Duration(hours: 27, seconds: 3)), '27:00:03');
  });
  test(
    'Duration boundaries preserve cumulative hours and truncate seconds',
    () {
      for (final entry in {
        -1: '0 dk',
        0: '0 dk',
        1: '1 dk’dan az',
        59: '1 dk’dan az',
        60: '1 dk',
        3599: '59 dk',
        3600: '1 sa',
        90060: '25 sa 1 dk',
      }.entries) {
        expect(formatDuration(Duration(seconds: entry.key)), entry.value);
      }
      expect(
        formatAddedAndTotal(
          added: const Duration(seconds: 35),
          total: const Duration(seconds: 70),
        ),
        '1 dk’dan az eklendi · Toplam 1 dk',
      );
    },
  );

  test('Local dates accept leap days and reject calendar overflow', () {
    for (final raw in [' 29.02.2024 ', '29/2/2024', '2024-02-29']) {
      expect(parseLocalDate(raw), DateTime(2024, 2, 29));
    }
    for (final raw in ['', '2025-02-29', '31.04.2026', '01/13/2025']) {
      expect(parseLocalDate(raw), isNull);
    }
  });

  test('Time inputs round-trip through UTC without dropping seconds', () {
    final local = DateTime(2026, 1, 5, 9, 3, 7);
    expect(formatDateOnly(local), '05.01.2026');
    expect(formatTimeOnly(local), '09:03');
    expect(formatTimeForInput(local), '09:03:07');
    expect(formatTimeForInput(DateTime(2026, 1, 5, 9, 3)), '09:03');
    expect(parseLocalTime('9:03'), (hour: 9, minute: 3, second: 0));
    final utc = combineLocalDateTimeToUtc(local, parseLocalTime(' 09:03:07 ')!);
    expect(utc, local.toUtc());
    for (final raw in ['', '24:00', '10:60', '10:00:60', '9:3']) {
      expect(parseLocalTime(raw), isNull);
    }
  });

  final start = DateTime(2026, 12, 31, 23, 59, 35);
  final tomorrow = DateTime(2027, 1, 1, 0, 1).toUtc();
  WorkSession session(DateTime? end) => WorkSession(
    id: 's',
    taskId: 't',
    startedAtUtc: start.toUtc(),
    endedAtUtc: end?.toUtc(),
  );

  test('Same-minute sessions show seconds and use their own end date', () {
    final short = session(start.add(const Duration(seconds: 10)));
    expect(formatSessionTimeRange(short), '23:59:35 – 23:59:45');
    expect(formatSessionDateLabel(short, tomorrow), '31.12.2026');
  });

  test('Running and finished sessions span local midnight', () {
    for (final end in [null, tomorrow]) {
      expect(
        formatSessionDateLabel(session(end), tomorrow),
        '31.12.2026 – 01.01.2027',
      );
    }
    expect(formatSessionTimeRange(session(null)), '23:59 – Devam ediyor');
    expect(formatSessionTimeRange(session(tomorrow)), '23:59 – 00:01');
  });
}
