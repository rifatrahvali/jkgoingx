/// Formats durations according to JKGoingX display rules.
String formatDuration(Duration duration) {
  if (duration <= Duration.zero) {
    return '0 dk';
  }
  if (duration < const Duration(minutes: 1)) {
    return '1 dk’dan az';
  }
  final totalMinutes = duration.inMinutes;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) {
    return '$minutes dk';
  }
  if (minutes == 0) {
    return '$hours sa';
  }
  return '$hours sa $minutes dk';
}

/// Formats the feedback banner shown right after stopping a session.
String formatAddedAndTotal({
  required Duration added,
  required Duration total,
}) {
  return '${formatDuration(added)} eklendi · Toplam ${formatDuration(total)}';
}
