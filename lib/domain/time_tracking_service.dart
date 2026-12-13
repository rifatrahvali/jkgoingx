import 'lock_screen.dart';
import 'models.dart';

/// Application service contract for tasks, topics, and work sessions.
abstract interface class TimeTrackingService {
  Stream<List<Topic>> watchTopics();

  /// Emits all tasks (both active and completed) with their topic and accumulated durations.
  Stream<List<TaskSummary>> watchAllTasks();

  Stream<TaskSummary?> watchTask(String taskId);

  /// Emits sessions for [taskId], ordered newest first.
  Stream<List<WorkSession>> watchTaskSessions(String taskId);

  /// Returns the existing topic when a topic with the same normalized name
  /// (trimmed, case-insensitive) already exists.
  Future<Topic> createTopic(String name);

  Future<void> renameTopic(String topicId, String newName);

  /// Deletes [topicId]; its tasks become topic-less. Fails with
  /// [TimeTrackingErrorCode.notFound] when the topic does not exist.
  Future<void> deleteTopic(String topicId);

  Future<TaskItem> createTask({
    required String name,
    String? topicId,
    String? newTopicName,
  });

  Future<void> renameTask(String taskId, String newName);

  Future<void> updateTaskTopic(
    String taskId, {
    String? topicId,
    String? newTopicName,
  });

  /// Starts a new active session for [taskId].
  /// Throws [TimeTrackingException] with [TimeTrackingErrorCode.activeSessionExists]
  /// if another task is already running, and with
  /// [TimeTrackingErrorCode.sessionOverlap] when the new start would overlap
  /// an already stored session (e.g. after the wall clock moved backwards).
  Future<WorkSession> startTask(String taskId);

  /// Stops the currently running session.
  ///
  /// When the running session is longer than 24 hours (a suspected forward
  /// clock jump) this throws
  /// [TimeTrackingErrorCode.longSessionRequiresConfirmation] unless
  /// [confirmLongSession] is true.
  Future<StopSessionResult> stopActiveSession({
    bool confirmLongSession = false,
  });

  /// Atomically stops the currently running session and starts [newTaskId]
  /// using the exact same UTC timestamp. See [stopActiveSession] for the
  /// long-session confirmation rule.
  Future<SwitchActiveTaskResult> switchActiveTask(
    String newTaskId, {
    bool confirmLongSession = false,
  });

  /// Updates [sessionId] start/end UTC timestamps after validating range and overlaps.
  /// If the session was running, setting [endedAtUtc] stops it.
  Future<void> updateSession({
    required String sessionId,
    required DateTime startedAtUtc,
    required DateTime endedAtUtc,
  });

  Future<void> deleteSession(String sessionId);

  /// Marks [taskId] as completed. If [taskId] has an active session, stops it atomically.
  Future<CompleteTaskResult> completeTask(
    String taskId, {
    bool confirmLongSession = false,
  });

  Future<void> reopenTask(String taskId);

  /// Permanently deletes [taskId] and all of its sessions in a single transaction.
  Future<void> deleteTask(String taskId);

  /// Applies commands recorded on the iOS lock screen while the app was
  /// suspended or terminated. Commands run strictly in chronological order
  /// of their recorded `timestampUtcMs` (never the current clock) through
  /// the same serial write queue as in-app operations. Invalid commands
  /// (deleted/completed task, overlapping timestamp, clock skew, >24h
  /// session without confirmation possible on the lock screen) are skipped
  /// and reported instead of blocking the queue.
  ///
  /// Callers draining the queue must apply pending commands *before*
  /// syncing a database-derived snapshot back to iOS, so a stale snapshot
  /// can never overwrite the lock-screen state.
  Future<LockCommandProcessingResult> applyPendingLockScreenCommands(
    List<PendingLockCommand> commands,
  );

  Future<void> dispose();
}
