import 'models.dart';

/// Application service contract for tasks, topics, and work sessions.
abstract interface class TimeTrackingService {
  Stream<List<Topic>> watchTopics();

  /// Emits all tasks (both active and completed) with their topic and accumulated durations.
  Stream<List<TaskSummary>> watchAllTasks();

  Stream<TaskSummary?> watchTask(String taskId);

  /// Emits sessions for [taskId], ordered newest first.
  Stream<List<WorkSession>> watchTaskSessions(String taskId);

  Future<Topic> createTopic(String name);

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
  /// if another task is already running.
  Future<WorkSession> startTask(String taskId);

  /// Stops the currently running session.
  Future<StopSessionResult> stopActiveSession();

  /// Atomically stops the currently running session and starts [newTaskId]
  /// using the exact same UTC timestamp.
  Future<WorkSession> switchActiveTask(String newTaskId);

  /// Updates [sessionId] start/end UTC timestamps after validating range and overlaps.
  /// If the session was running, setting [endedAtUtc] stops it.
  Future<void> updateSession({
    required String sessionId,
    required DateTime startedAtUtc,
    required DateTime endedAtUtc,
  });

  Future<void> deleteSession(String sessionId);

  /// Marks [taskId] as completed. If [taskId] has an active session, stops it atomically.
  Future<void> completeTask(String taskId);

  Future<void> reopenTask(String taskId);

  /// Permanently deletes [taskId] and all of its sessions in a single transaction.
  Future<void> deleteTask(String taskId);

  Future<void> dispose();
}
