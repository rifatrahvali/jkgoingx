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
String formatAddedAndTotal({required Duration added, required Duration total}) {
  return '${formatDuration(added)} eklendi · Toplam ${formatDuration(total)}';
}

/// Live session time, matching JKGoing's MM:SS or H:MM:SS display.
String formatElapsed(Duration duration) {
  if (duration.isNegative) return '00:00';
  String pair(int value) => (value % 60).toString().padLeft(2, '0');
  final clock = '${pair(duration.inMinutes)}:${pair(duration.inSeconds)}';
  return duration.inHours == 0 ? clock : '${duration.inHours}:$clock';
}
