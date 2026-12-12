import '../../domain/models.dart';

/// Formats a local [DateTime] date as `GG.AA.YYYY`.
String formatDateOnly(DateTime localDateTime) {
  final day = _twoDigits(localDateTime.day);
  final month = _twoDigits(localDateTime.month);
  final year = localDateTime.year.toString().padLeft(4, '0');
  return '$day.$month.$year';
}

/// Formats a local [DateTime] time as `SS:DD` (or `SS:DD:SN` when [includeSeconds] is true).
String formatTimeOnly(DateTime localDateTime, {bool includeSeconds = false}) {
  final hour = _twoDigits(localDateTime.hour);
  final minute = _twoDigits(localDateTime.minute);
  if (!includeSeconds) {
    return '$hour:$minute';
  }
  final second = _twoDigits(localDateTime.second);
  return '$hour:$minute:$second';
}

/// Formats a local [DateTime] for session edit time input, preserving non-zero seconds.
String formatTimeForInput(DateTime localDateTime) {
  return formatTimeOnly(
    localDateTime,
    includeSeconds: localDateTime.second != 0,
  );
}

/// Formats the local date (or date range when crossing midnight) for [session].
String formatSessionDateLabel(WorkSession session, DateTime nowUtc) {
  final startLocal = session.startedAtUtc.toLocal();
  final endLocal = (session.endedAtUtc ?? nowUtc).toLocal();
  final startDate = formatDateOnly(startLocal);
  if (_isSameLocalDay(startLocal, endLocal)) {
    return startDate;
  }
  final endDate = formatDateOnly(endLocal);
  return '$startDate – $endDate';
}

/// Formats the local start and end time range for [session].
String formatSessionTimeRange(WorkSession session) {
  final startLocal = session.startedAtUtc.toLocal();
  final endUtc = session.endedAtUtc;
  if (endUtc == null) {
    return '${formatTimeOnly(startLocal)} – Devam ediyor';
  }
  final endLocal = endUtc.toLocal();
  final sameMinute = _isSameLocalDay(startLocal, endLocal) &&
      startLocal.hour == endLocal.hour &&
      startLocal.minute == endLocal.minute;
  final includeSeconds =
      sameMinute && (startLocal.second != 0 || endLocal.second != 0);
  return '${formatTimeOnly(startLocal, includeSeconds: includeSeconds)}'
      ' – ${formatTimeOnly(endLocal, includeSeconds: includeSeconds)}';
}

/// Parses `GG.AA.YYYY`, `GG/AA/YYYY`, or `YYYY-MM-DD` into a local calendar date.
DateTime? parseLocalDate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }

  int? year;
  int? month;
  int? day;

  final dotOrSlash = RegExp(r'^(\d{1,2})[./](\d{1,2})[./](\d{4})$');
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

  final dmMatch = dotOrSlash.firstMatch(trimmed);
  if (dmMatch != null) {
    day = int.tryParse(dmMatch.group(1)!);
    month = int.tryParse(dmMatch.group(2)!);
    year = int.tryParse(dmMatch.group(3)!);
  } else {
    final isoMatch = iso.firstMatch(trimmed);
    if (isoMatch != null) {
      year = int.tryParse(isoMatch.group(1)!);
      month = int.tryParse(isoMatch.group(2)!);
      day = int.tryParse(isoMatch.group(3)!);
    }
  }

  if (year == null || month == null || day == null) {
    return null;
  }
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }

  final candidate = DateTime(year, month, day);
  if (candidate.year != year ||
      candidate.month != month ||
      candidate.day != day) {
    return null;
  }
  return candidate;
}

/// Parses `SS:DD` or `SS:DD:SN` into hour/minute/second components.
({int hour, int minute, int second})? parseLocalTime(String raw) {
  final trimmed = raw.trim();
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(trimmed);
  if (match == null) {
    return null;
  }

  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  final second = match.group(3) == null ? 0 : int.tryParse(match.group(3)!);

  if (hour == null || minute == null || second == null) {
    return null;
  }
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59) {
    return null;
  }
  return (hour: hour, minute: minute, second: second);
}

/// Combines a local calendar [date] and [time] and converts to UTC.
DateTime combineLocalDateTimeToUtc(
  DateTime date,
  ({int hour, int minute, int second}) time,
) {
  return DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
    time.second,
  ).toUtc();
}

bool _isSameLocalDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
