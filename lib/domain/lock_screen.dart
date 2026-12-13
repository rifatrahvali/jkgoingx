import 'models.dart';

/// Commands recorded on the iOS lock screen (Live Activity, lock-screen
/// widget, Control Center control) while the Flutter app may be suspended
/// or terminated. The widget extension cannot write to the Drift database,
/// so it appends commands to the App Group queue; the app drains them in
/// chronological order and persists them with their recorded timestamps.
enum PendingLockCommandType { start, stop }

/// One queued lock-screen action. [timestampUtcMs] is the wall-clock time
/// at which the user tapped, captured in the widget extension; the app must
/// apply the command with this timestamp, never with `clock.now()`.
class PendingLockCommand {
  const PendingLockCommand({
    required this.commandId,
    required this.type,
    required this.timestampUtcMs,
    this.taskId,
    this.sessionId,
  });

  final String commandId;
  final PendingLockCommandType type;
  final int timestampUtcMs;

  /// Task to start (for `start`) or the task owning the stopped session
  /// (for `stop`, when known).
  final String? taskId;

  /// Session to stop (for `stop`) or the pre-generated session id to create
  /// (for `start`, so the optimistic lock-screen state matches the stored
  /// session exactly after the queue drains).
  final String? sessionId;

  DateTime get timestampUtc =>
      DateTime.fromMillisecondsSinceEpoch(timestampUtcMs, isUtc: true);

  /// Parses one entry of the native `fetchPendingCommands` reply. Returns
  /// null for malformed entries so a single bad queue row cannot block the
  /// rest of the queue.
  static PendingLockCommand? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final commandId = raw['commandId'];
    final type = raw['type'];
    final timestamp = raw['timestampUtcMs'];
    if (commandId is! String || commandId.isEmpty) return null;
    if (timestamp is! num) return null;
    final PendingLockCommandType parsedType;
    if (type == 'start') {
      parsedType = PendingLockCommandType.start;
    } else if (type == 'stop') {
      parsedType = PendingLockCommandType.stop;
    } else {
      return null;
    }
    String? stringField(String key) {
      final value = raw[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    return PendingLockCommand(
      commandId: commandId,
      type: parsedType,
      timestampUtcMs: timestamp.toInt(),
      taskId: stringField('taskId'),
      sessionId: stringField('sessionId'),
    );
  }

  /// The command id of a raw queue entry, when present, even if the entry
  /// is otherwise malformed. Used to acknowledge poison entries.
  static String? rawCommandId(Object? raw) {
    if (raw is! Map) return null;
    final commandId = raw['commandId'];
    return commandId is String && commandId.isNotEmpty ? commandId : null;
  }

  Map<String, Object?> toMap() => {
    'commandId': commandId,
    'type': type.name,
    'timestampUtcMs': timestampUtcMs,
    if (taskId != null) 'taskId': taskId,
    if (sessionId != null) 'sessionId': sessionId,
  };

  @override
  bool operator ==(Object other) =>
      other is PendingLockCommand &&
      other.commandId == commandId &&
      other.type == type &&
      other.timestampUtcMs == timestampUtcMs &&
      other.taskId == taskId &&
      other.sessionId == sessionId;

  @override
  int get hashCode =>
      Object.hash(commandId, type, timestampUtcMs, taskId, sessionId);

  @override
  String toString() =>
      'PendingLockCommand($commandId, $type, task: $taskId, '
      'session: $sessionId, at: $timestampUtcMs)';
}

/// A command that could not be applied and was skipped so the queue keeps
/// moving (deleted/completed task, overlapping timestamp, clock skew, or a
/// session longer than 24 hours recorded from the lock screen, where no
/// confirmation UI exists).
class SkippedLockCommand {
  const SkippedLockCommand({
    required this.command,
    required this.code,
    required this.message,
  });

  final PendingLockCommand command;
  final TimeTrackingErrorCode code;
  final String message;
}

/// Outcome of draining (part of) the lock-screen command queue.
class LockCommandProcessingResult {
  const LockCommandProcessingResult({
    this.applied = const [],
    this.skipped = const [],
  });

  final List<PendingLockCommand> applied;
  final List<SkippedLockCommand> skipped;

  List<String> get appliedCommandIds =>
      applied.map((command) => command.commandId).toList();

  /// Commands that must be removed from the native queue: everything that
  /// was applied, plus skipped commands whose failure is final. A
  /// `storageFailure` skip may be transient, so its command stays queued
  /// for the next drain instead of being silently dropped.
  List<String> get acknowledgeableCommandIds => [
    ...appliedCommandIds,
    for (final skip in skipped)
      if (skip.code != TimeTrackingErrorCode.storageFailure)
        skip.command.commandId,
  ];
}

/// One open (not completed) task as mirrored into the App Group snapshot.
class LockScreenOpenTask {
  const LockScreenOpenTask({
    required this.id,
    required this.name,
    required this.previousMs,
    this.lastActivityAtUtc,
  });

  final String id;
  final String name;

  /// Finished duration before any running session, in milliseconds.
  final int previousMs;
  final DateTime? lastActivityAtUtc;

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'previousMs': previousMs,
  };
}

/// The running session mirrored to iOS.
class LockScreenActive {
  const LockScreenActive({
    required this.sessionId,
    required this.taskId,
    required this.name,
    required this.startedAtUtcMs,
    required this.previousMs,
  });

  final String sessionId;
  final String taskId;
  final String name;
  final int startedAtUtcMs;

  /// Finished duration before this session, in milliseconds.
  final int previousMs;

  Map<String, Object?> toMap() => {
    'sessionId': sessionId,
    'taskId': taskId,
    'name': name,
    'startedAtUtcMs': startedAtUtcMs,
    'previousMs': previousMs,
  };
}

/// The just-stopped session shown on the stopped Live Activity with
/// Continue/Close actions.
class LockScreenStopped {
  const LockScreenStopped({
    required this.sessionId,
    required this.taskId,
    required this.name,
    required this.startedAtUtcMs,
    required this.stoppedAtUtcMs,

    /// Total finished duration including the stopped session.
    required this.previousMs,
  });

  final String sessionId;
  final String taskId;
  final String name;
  final int startedAtUtcMs;
  final int stoppedAtUtcMs;
  final int previousMs;

  Map<String, Object?> toMap() => {
    'sessionId': sessionId,
    'taskId': taskId,
    'name': name,
    'startedAtUtcMs': startedAtUtcMs,
    'stoppedAtUtcMs': stoppedAtUtcMs,
    'previousMs': previousMs,
  };
}

/// Snapshot of what the iOS widgets need: the running session (if any), the
/// just-stopped session (if the timer was stopped during this process run),
/// and the open tasks ordered most-recently-active first so the first entry
/// is the default ("Son görev") start target.
class LockScreenSnapshot {
  const LockScreenSnapshot({
    this.active,
    this.stopped,
    this.openTasks = const [],
  });

  final LockScreenActive? active;
  final LockScreenStopped? stopped;
  final List<LockScreenOpenTask> openTasks;

  bool get isRunning => active != null;

  /// The task a parameterless lock-screen Start action should begin: the
  /// most recently active open task.
  LockScreenOpenTask? get lastOpenTask =>
      openTasks.isEmpty ? null : openTasks.first;

  /// Builds a snapshot from committed task summaries. When [previous] had a
  /// running session that is no longer running, a stopped entry is derived
  /// from that task's last activity so the Live Activity can show its
  /// frozen "Durduruldu" state instead of disappearing.
  factory LockScreenSnapshot.fromTasks(
    List<TaskSummary> tasks, {
    LockScreenSnapshot? previous,
  }) {
    final running = tasks.where((task) => task.isRunning).firstOrNull;

    DateTime lastActivityOf(TaskSummary summary) {
      final known =
          summary.lastActivityAtUtc ??
          summary.activeSession?.startedAtUtc ??
          summary.task.createdAtUtc;
      return known;
    }

    final open =
        tasks
            .where((task) => !task.task.isCompleted)
            .map(
              (task) => (
                summary: task,
                ref: LockScreenOpenTask(
                  id: task.task.id,
                  name: task.task.name,
                  previousMs: task.completedDuration.inMilliseconds,
                  lastActivityAtUtc: lastActivityOf(task),
                ),
              ),
            )
            .toList()
          ..sort((a, b) {
            final byActivity = b.ref.lastActivityAtUtc!.compareTo(
              a.ref.lastActivityAtUtc!,
            );
            if (byActivity != 0) return byActivity;
            final byCreated = b.summary.task.createdAtUtc.compareTo(
              a.summary.task.createdAtUtc,
            );
            if (byCreated != 0) return byCreated;
            return a.ref.id.compareTo(b.ref.id);
          });

    LockScreenActive? active;
    if (running != null && running.activeSession != null) {
      active = LockScreenActive(
        sessionId: running.activeSession!.id,
        taskId: running.task.id,
        name: running.task.name,
        startedAtUtcMs:
            running.activeSession!.startedAtUtc.millisecondsSinceEpoch,
        previousMs: running.completedDuration.inMilliseconds,
      );
    }

    LockScreenStopped? stopped;
    final previousActive = previous?.active;
    if (active == null && previousActive != null) {
      final stoppedTask = tasks
          .where((task) => task.task.id == previousActive.taskId)
          .firstOrNull;
      if (stoppedTask != null) {
        stopped = LockScreenStopped(
          sessionId: previousActive.sessionId,
          taskId: previousActive.taskId,
          name: stoppedTask.task.name,
          startedAtUtcMs: previousActive.startedAtUtcMs,
          stoppedAtUtcMs: lastActivityOf(stoppedTask).millisecondsSinceEpoch,
          previousMs: stoppedTask.completedDuration.inMilliseconds,
        );
      }
    }

    return LockScreenSnapshot(
      active: active,
      stopped: stopped,
      openTasks: open.map((entry) => entry.ref).toList(),
    );
  }

  /// Payload for the `jkgoingx/timer` method channel. The flat
  /// `id`/`name`/`start`/`previous` keys mirror [active] for backwards
  /// compatibility with earlier native handlers.
  Map<String, Object?> toPayload() => {
    'version': 2,
    'isRunning': isRunning,
    'id': active?.sessionId,
    'taskId': active?.taskId,
    'name': active?.name,
    'start': active?.startedAtUtcMs,
    'previous': active?.previousMs,
    'active': active?.toMap(),
    'stopped': stopped?.toMap(),
    'openTasks': openTasks.map((task) => task.toMap()).toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is LockScreenSnapshot &&
      _activeEquals(other.active) &&
      _stoppedEquals(other.stopped) &&
      _openEquals(other.openTasks);

  bool _activeEquals(LockScreenActive? other) {
    if (active == null || other == null) return active == null && other == null;
    return active!.sessionId == other.sessionId &&
        active!.taskId == other.taskId &&
        active!.name == other.name &&
        active!.startedAtUtcMs == other.startedAtUtcMs &&
        active!.previousMs == other.previousMs;
  }

  bool _stoppedEquals(LockScreenStopped? other) {
    if (stopped == null || other == null) {
      return stopped == null && other == null;
    }
    return stopped!.sessionId == other.sessionId &&
        stopped!.taskId == other.taskId &&
        stopped!.name == other.name &&
        stopped!.startedAtUtcMs == other.startedAtUtcMs &&
        stopped!.stoppedAtUtcMs == other.stoppedAtUtcMs &&
        stopped!.previousMs == other.previousMs;
  }

  bool _openEquals(List<LockScreenOpenTask> other) {
    if (openTasks.length != other.length) return false;
    for (var i = 0; i < openTasks.length; i++) {
      final a = openTasks[i];
      final b = other[i];
      if (a.id != b.id || a.name != b.name || a.previousMs != b.previousMs) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    active?.sessionId,
    stopped?.sessionId,
    Object.hashAll(openTasks.map((task) => task.id)),
  );
}
