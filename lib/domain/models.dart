/// A topic used to group related tasks.
class Topic {
  const Topic({
    required this.id,
    required this.name,
    required this.createdAtUtc,
  });

  final String id;
  final String name;
  final DateTime createdAtUtc;
}

/// A trackable task, optionally assigned to a [Topic].
class TaskItem {
  const TaskItem({
    required this.id,
    required this.name,
    required this.topicId,
    required this.createdAtUtc,
    required this.completedAtUtc,
  });

  final String id;
  final String name;
  final String? topicId;
  final DateTime createdAtUtc;
  final DateTime? completedAtUtc;

  bool get isCompleted => completedAtUtc != null;
}

/// A single contiguous work session for a [TaskItem].
class WorkSession {
  const WorkSession({
    required this.id,
    required this.taskId,
    required this.startedAtUtc,
    required this.endedAtUtc,
  });

  final String id;
  final String taskId;
  final DateTime startedAtUtc;
  final DateTime? endedAtUtc;

  bool get isRunning => endedAtUtc == null;

  /// Exact elapsed duration at [nowUtc].
  Duration durationAt(DateTime nowUtc) {
    final end = endedAtUtc ?? nowUtc;
    final diff = end.difference(startedAtUtc);
    return diff.isNegative ? Duration.zero : diff;
  }
}

/// Aggregated view of a task with its optional topic, finished duration, and active session.
class TaskSummary {
  const TaskSummary({
    required this.task,
    required this.topic,
    required this.completedDuration,
    required this.activeSession,
  });

  final TaskItem task;
  final Topic? topic;
  final Duration completedDuration;
  final WorkSession? activeSession;

  bool get isRunning => activeSession != null;

  Duration totalDurationAt(DateTime nowUtc) {
    final active = activeSession?.durationAt(nowUtc) ?? Duration.zero;
    return completedDuration + active;
  }
}

/// Result returned when an active session is stopped.
class StopSessionResult {
  const StopSessionResult({
    required this.stoppedSession,
    required this.addedDuration,
    required this.newTaskTotal,
  });

  final WorkSession stoppedSession;
  final Duration addedDuration;
  final Duration newTaskTotal;
}

/// Error codes for domain-level time tracking failures.
enum TimeTrackingErrorCode {
  emptyName,
  notFound,
  taskAlreadyCompleted,
  activeSessionExists,
  noActiveSession,
  invalidTimeRange,
  endTimeInFuture,
  sessionOverlap,
  clockSkewDetected,
  storageFailure,
}

/// Domain exception with a localized Turkish message for UI display.
class TimeTrackingException implements Exception {
  const TimeTrackingException(this.code, this.message);

  final TimeTrackingErrorCode code;
  final String message;

  @override
  String toString() => 'TimeTrackingException($code): $message';
}
