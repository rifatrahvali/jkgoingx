import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/domain/lock_screen.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/domain/time_tracking_service.dart';
import 'package:uuid/uuid.dart';

/// Drift/SQLite-backed implementation of [TimeTrackingService].
///
/// All mutating operations execute sequentially through an internal async write
/// queue and validate current database state inside a Drift transaction so
/// concurrent taps/clicks cannot produce duplicate active sessions or partial
/// state.
class DriftTimeTrackingService implements TimeTrackingService {
  DriftTimeTrackingService(this._db, {Clock? clock, Uuid? uuid})
    : _clock = clock ?? const SystemClock(),
      _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Clock _clock;
  final Uuid _uuid;

  Future<void> _writeTail = Future<void>.value();
  bool _acceptingWrites = true;
  Future<void>? _disposeFuture;

  /// A running session longer than this is treated as a suspected forward
  /// clock jump and requires explicit user confirmation before it is stored.
  static const Duration _longSessionThreshold = Duration(hours: 24);

  @override
  Stream<List<Topic>> watchTopics() {
    final query = _db.select(_db.topics)
      ..orderBy([
        (t) => OrderingTerm.asc(t.createdAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch().map((rows) => rows.map(_mapTopic).toList());
  }

  @override
  Stream<List<TaskSummary>> watchAllTasks() {
    return _watchTaskSummaries();
  }

  @override
  Stream<TaskSummary?> watchTask(String taskId) {
    return _watchTaskSummaries(taskId)
        .map((summaries) => summaries.isEmpty ? null : summaries.first);
  }

  /// Task summaries with totals aggregated in SQL (`SUM` over finished
  /// sessions) instead of loading the whole session history into Dart on
  /// every emission. Session rows remain the single source of truth; the
  /// active session is picked by a scalar subquery (latest starter).
  Stream<List<TaskSummary>> _watchTaskSummaries([String? taskId]) {
    final sql =
        '''
SELECT
  t.id AS task_id,
  t.name AS task_name,
  t.topic_id AS task_topic_id,
  t.created_at AS task_created_at,
  t.completed_at AS task_completed_at,
  tp.id AS topic_id,
  tp.name AS topic_name,
  tp.created_at AS topic_created_at,
  COALESCE(SUM(CASE
    WHEN s.ended_at IS NOT NULL AND s.ended_at >= s.started_at
    THEN s.ended_at - s.started_at ELSE 0 END), 0) AS completed_ms,
  COALESCE(SUM(CASE
    WHEN s.ended_at IS NOT NULL AND s.ended_at < s.started_at
    THEN 1 ELSE 0 END), 0) AS invalid_count,
  COUNT(CASE WHEN s.ended_at IS NULL THEN 1 END) AS active_count,
  MAX(s.ended_at) AS max_ended_at,
  (SELECT a.id FROM sessions a
    WHERE a.task_id = t.id AND a.ended_at IS NULL
    ORDER BY a.started_at DESC, a.id DESC LIMIT 1) AS active_id,
  (SELECT a.started_at FROM sessions a
    WHERE a.task_id = t.id AND a.ended_at IS NULL
    ORDER BY a.started_at DESC, a.id DESC LIMIT 1) AS active_started_at
FROM tasks t
LEFT JOIN topics tp ON tp.id = t.topic_id
LEFT JOIN sessions s ON s.task_id = t.id
${taskId == null ? '' : 'WHERE t.id = ?'}
GROUP BY t.id, tp.id
ORDER BY t.created_at ASC, t.id ASC
''';
    return _db
        .customSelect(
          sql,
          variables: [if (taskId != null) Variable<String>(taskId)],
          readsFrom: {_db.tasks, _db.topics, _db.sessions},
        )
        .watch()
        .map(_mapSummaryRows);
  }

  List<TaskSummary> _mapSummaryRows(List<QueryRow> rows) {
    final nowMs = _nowUtcMs();
    int readInt(QueryRow row, String column) => row.read<int>(column);
    final summaries = rows.map((row) {
      final taskId = row.read<String>('task_id');
      final topicId = row.readNullable<String>('topic_id');
      final activeId = row.readNullable<String>('active_id');
      final activeCount = readInt(row, 'active_count');
      var invalid = readInt(row, 'invalid_count');
      if (activeCount > 1) {
        invalid += activeCount - 1;
      }
      final maxEnded = row.readNullable<int>('max_ended_at');
      if (maxEnded != null && maxEnded > nowMs) {
        invalid++;
      }
      final completedAt = row.readNullable<int>('task_completed_at');
      final activeStartedAt = row.readNullable<int>('active_started_at');
      var lastActivityMs = readInt(row, 'task_created_at');
      if (maxEnded != null && maxEnded > lastActivityMs) {
        lastActivityMs = maxEnded;
      }
      if (activeStartedAt != null && activeStartedAt > lastActivityMs) {
        lastActivityMs = activeStartedAt;
      }
      return TaskSummary(
        task: TaskItem(
          id: taskId,
          name: row.read<String>('task_name'),
          topicId: row.readNullable<String>('task_topic_id'),
          createdAtUtc: _fromUtcMs(readInt(row, 'task_created_at')),
          completedAtUtc: completedAt == null ? null : _fromUtcMs(completedAt),
        ),
        topic: topicId == null
            ? null
            : Topic(
                id: topicId,
                name: row.read<String>('topic_name'),
                createdAtUtc: _fromUtcMs(readInt(row, 'topic_created_at')),
              ),
        completedDuration: Duration(milliseconds: readInt(row, 'completed_ms')),
        activeSession: activeId == null
            ? null
            : WorkSession(
                id: activeId,
                taskId: taskId,
                startedAtUtc: _fromUtcMs(readInt(row, 'active_started_at')),
                endedAtUtc: null,
              ),
        invalidSessionCount: invalid,
        lastActivityAtUtc: _fromUtcMs(lastActivityMs),
      );
    }).toList();
    summaries.sort(_compareTaskSummaries);
    return summaries;
  }

  @override
  Stream<List<WorkSession>> watchTaskSessions(String taskId) {
    final query = _db.select(_db.sessions)
      ..where((s) => s.taskId.equals(taskId))
      ..orderBy([
        (s) => OrderingTerm.desc(s.startedAt),
        (s) => OrderingTerm.desc(s.id),
      ]);
    return query.watch().map((rows) => rows.map(_mapSession).toList());
  }

  @override
  Future<Topic> createTopic(String name) {
    return _runInWriteTransaction(() async {
      final trimmed = _requireNonEmptyName(name, 'Konu adı boş bırakılamaz.');
      final existing = await _findTopicByNormalizedName(trimmed);
      if (existing != null) {
        return _mapTopic(existing);
      }
      final nowMs = _nowUtcMs();
      final id = _uuid.v4();
      await _db
          .into(_db.topics)
          .insert(
            TopicsCompanion.insert(id: id, name: trimmed, createdAt: nowMs),
          );
      return Topic(id: id, name: trimmed, createdAtUtc: _fromUtcMs(nowMs));
    });
  }

  @override
  Future<void> renameTopic(String topicId, String newName) {
    return _runInWriteTransaction(() async {
      final trimmed = _requireNonEmptyName(
        newName,
        'Konu adı boş bırakılamaz.',
      );
      final topic = await _requireTopicRow(topicId);
      if (_normalizeTopicName(topic.name) == _normalizeTopicName(trimmed)) {
        return;
      }
      final clash = await _findTopicByNormalizedName(trimmed);
      if (clash != null && clash.id != topicId) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.duplicateTopicName,
          'Bu ada sahip başka bir konu zaten var.',
        );
      }
      final updated =
          await (_db.update(_db.topics)..where((t) => t.id.equals(topicId)))
              .write(TopicsCompanion(name: Value(trimmed)));
      if (updated == 0) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Konu bulunamadı.',
        );
      }
    });
  }

  @override
  Future<void> deleteTopic(String topicId) {
    return _runInWriteTransaction(() async {
      await _requireTopicRow(topicId);
      // Explicitly detach tasks instead of relying on FK SET NULL alone
      // (foreign keys are not guaranteed on every platform/backend).
      await (_db.update(_db.tasks)..where((t) => t.topicId.equals(topicId)))
          .write(const TasksCompanion(topicId: Value(null)));
      final deleted = await (_db.delete(
        _db.topics,
      )..where((t) => t.id.equals(topicId))).go();
      if (deleted == 0) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Konu bulunamadı.',
        );
      }
    });
  }

  @override
  Future<TaskItem> createTask({
    required String name,
    String? topicId,
    String? newTopicName,
  }) {
    return _runInWriteTransaction(() async {
      final trimmedName = _requireNonEmptyName(
        name,
        'Görev adı boş bırakılamaz.',
      );
      final nowMs = _nowUtcMs();
      final resolvedTopicId = await _resolveTopicIdInTransaction(
        topicId: topicId,
        newTopicName: newTopicName,
        nowMs: nowMs,
      );
      final id = _uuid.v4();
      await _db
          .into(_db.tasks)
          .insert(
            TasksCompanion.insert(
              id: id,
              name: trimmedName,
              topicId: Value(resolvedTopicId),
              createdAt: nowMs,
            ),
          );
      return TaskItem(
        id: id,
        name: trimmedName,
        topicId: resolvedTopicId,
        createdAtUtc: _fromUtcMs(nowMs),
        completedAtUtc: null,
      );
    });
  }

  @override
  Future<void> renameTask(String taskId, String newName) {
    return _runInWriteTransaction(() async {
      final trimmed = _requireNonEmptyName(
        newName,
        'Görev adı boş bırakılamaz.',
      );
      await _requireTaskRow(taskId);
      await (_db.update(_db.tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(name: Value(trimmed)),
      );
    });
  }

  @override
  Future<void> updateTaskTopic(
    String taskId, {
    String? topicId,
    String? newTopicName,
  }) {
    return _runInWriteTransaction(() async {
      await _requireTaskRow(taskId);
      final nowMs = _nowUtcMs();
      final resolvedTopicId = await _resolveTopicIdInTransaction(
        topicId: topicId,
        newTopicName: newTopicName,
        nowMs: nowMs,
      );
      await (_db.update(_db.tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(topicId: Value(resolvedTopicId)),
      );
    });
  }

  @override
  Future<WorkSession> startTask(String taskId) {
    return _runInWriteTransaction(() => _startTaskAtMs(taskId, _nowUtcMs()));
  }

  /// Inserts a new active session starting at [startMs]. Must be called
  /// inside a write transaction. Shared by [startTask] (clock time) and
  /// lock-screen command application (recorded timestamp).
  Future<WorkSession> _startTaskAtMs(
    String taskId,
    int startMs, {
    String? sessionId,
  }) async {
    final task = await _requireTaskRow(taskId);
    if (task.completedAt != null) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.taskAlreadyCompleted,
        'Tamamlanan bir görevde sayaç başlatılamaz. Önce görevi yeniden açın.',
      );
    }

    final activeSessions = await _fetchActiveSessionRows();
    if (activeSessions.isNotEmpty) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.activeSessionExists,
        'Zaten devam eden bir oturum var. Yeni görev başlatmadan önce mevcut oturumu durdurun veya geçiş yapın.',
      );
    }

    await _ensureStartDoesNotOverlapFinished(startMs);
    final id = sessionId ?? _uuid.v4();
    if (sessionId != null) {
      final existing = await (_db.select(
        _db.sessions,
      )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
      if (existing != null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.sessionOverlap,
          'Kilit ekranı komutundaki oturum kimliği zaten kayıtlı.',
        );
      }
    }
    await _db
        .into(_db.sessions)
        .insert(
          SessionsCompanion.insert(id: id, taskId: taskId, startedAt: startMs),
        );
    return WorkSession(
      id: id,
      taskId: taskId,
      startedAtUtc: _fromUtcMs(startMs),
      endedAtUtc: null,
    );
  }

  /// Ends the active session at [stopMs]. Must be called inside a write
  /// transaction. When [sessionId] is given, only that session may be
  /// stopped; a mismatch is rejected so a stale lock-screen command cannot
  /// stop an unrelated newer session.
  Future<StopSessionResult> _stopActiveAtMs(
    int stopMs, {
    String? sessionId,
    String? taskId,
    bool confirmLongSession = false,
  }) async {
    final SessionRow active;
    if (sessionId != null) {
      final row = await (_db.select(
        _db.sessions,
      )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
      if (row == null || row.endedAt != null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.noActiveSession,
          'Durdurulacak etkin bir oturum bulunamadı.',
        );
      }
      final activeSessions = await _fetchActiveSessionRows();
      if (activeSessions.length > 1) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.storageFailure,
          'Birden fazla etkin oturum algılandı. Kayıt bütünlüğü bozulmuş olabilir.',
        );
      }
      active = row;
    } else {
      active = await _requireSingleActiveSessionRow(
        noActiveMessage: 'Durdurulacak etkin bir oturum bulunamadı.',
      );
    }
    if (taskId != null && active.taskId != taskId) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.noActiveSession,
        'Komuttaki görev, etkin oturumla eşleşmiyor.',
      );
    }
    _ensureNoClockSkew(startedAtMs: active.startedAt, endedAtMs: stopMs);
    _ensureNotSuspiciouslyLong(
      startedAtMs: active.startedAt,
      endedAtMs: stopMs,
      confirmed: confirmLongSession,
    );

    await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
        .write(SessionsCompanion(endedAt: Value(stopMs)));

    final taskSessions = await (_db.select(
      _db.sessions,
    )..where((s) => s.taskId.equals(active.taskId))).get();

    var totalMs = 0;
    for (final session in taskSessions) {
      final endedAt = session.endedAt;
      if (endedAt != null) {
        final diff = endedAt - session.startedAt;
        if (diff > 0) {
          totalMs += diff;
        }
      }
    }

    final stoppedSession = WorkSession(
      id: active.id,
      taskId: active.taskId,
      startedAtUtc: _fromUtcMs(active.startedAt),
      endedAtUtc: _fromUtcMs(stopMs),
    );
    return StopSessionResult(
      stoppedSession: stoppedSession,
      addedDuration: Duration(milliseconds: stopMs - active.startedAt),
      newTaskTotal: Duration(milliseconds: totalMs),
    );
  }

  @override
  Future<StopSessionResult> stopActiveSession({
    bool confirmLongSession = false,
  }) {
    return _runInWriteTransaction(
      () =>
          _stopActiveAtMs(_nowUtcMs(), confirmLongSession: confirmLongSession),
    );
  }

  @override
  Future<LockCommandProcessingResult> applyPendingLockScreenCommands(
    List<PendingLockCommand> commands,
  ) async {
    if (commands.isEmpty) {
      return const LockCommandProcessingResult();
    }
    // Deduplicate by command id (first occurrence wins) and process in
    // chronological order of the recorded lock-screen timestamps, keeping
    // the original queue order for commands sharing one timestamp. Each
    // command runs in its own write-transaction through the same serial
    // queue as in-app writes, so a failed/invalid command is skipped and
    // logged without blocking the rest of the queue.
    final seen = <String>{};
    final indexed = <({int index, PendingLockCommand command})>[];
    for (var i = 0; i < commands.length; i++) {
      if (seen.add(commands[i].commandId)) {
        indexed.add((index: i, command: commands[i]));
      }
    }
    indexed.sort((a, b) {
      final byTime = a.command.timestampUtcMs.compareTo(
        b.command.timestampUtcMs,
      );
      return byTime != 0 ? byTime : a.index.compareTo(b.index);
    });

    final applied = <PendingLockCommand>[];
    final skipped = <SkippedLockCommand>[];
    for (final entry in indexed) {
      final command = entry.command;
      try {
        if (command.type == PendingLockCommandType.start) {
          final taskId = command.taskId;
          if (taskId == null) {
            throw const TimeTrackingException(
              TimeTrackingErrorCode.notFound,
              'Kilit ekranı başlatma komutunda görev belirtilmemiş.',
            );
          }
          await _runInWriteTransaction(
            () => _startTaskAtMs(
              taskId,
              command.timestampUtcMs,
              sessionId: command.sessionId,
            ),
          );
        } else {
          await _runInWriteTransaction(
            () => _stopActiveAtMs(
              command.timestampUtcMs,
              sessionId: command.sessionId,
              taskId: command.taskId,
            ),
          );
        }
        applied.add(command);
      } on TimeTrackingException catch (error) {
        debugPrint(
          'JKGoingX lock-screen command ${command.commandId} skipped: '
          '${error.code} ${error.message}',
        );
        skipped.add(
          SkippedLockCommand(
            command: command,
            code: error.code,
            message: error.message,
          ),
        );
      }
    }
    return LockCommandProcessingResult(applied: applied, skipped: skipped);
  }

  @override
  Future<SwitchActiveTaskResult> switchActiveTask(
    String newTaskId, {
    bool confirmLongSession = false,
  }) {
    return _runInWriteTransaction(() async {
      final newTask = await _requireTaskRow(
        newTaskId,
        notFoundMessage: 'Geçiş yapılacak görev bulunamadı.',
      );
      if (newTask.completedAt != null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.taskAlreadyCompleted,
          'Tamamlanan bir göreve geçiş yapılamaz. Önce görevi yeniden açın.',
        );
      }

      final active = await _requireSingleActiveSessionRow(
        noActiveMessage: 'Geçiş yapılacak etkin bir oturum bulunamadı.',
      );
      if (active.taskId == newTaskId) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.activeSessionExists,
          'Seçilen görev zaten çalışıyor.',
        );
      }

      final switchMs = _nowUtcMs();
      _ensureNoClockSkew(startedAtMs: active.startedAt, endedAtMs: switchMs);
      _ensureNotSuspiciouslyLong(
        startedAtMs: active.startedAt,
        endedAtMs: switchMs,
        confirmed: confirmLongSession,
      );
      await _ensureStartDoesNotOverlapFinished(
        switchMs,
        excludeSessionId: active.id,
      );

      await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
          .write(SessionsCompanion(endedAt: Value(switchMs)));

      final newSessionId = _uuid.v4();
      await _db
          .into(_db.sessions)
          .insert(
            SessionsCompanion.insert(
              id: newSessionId,
              taskId: newTaskId,
              startedAt: switchMs,
            ),
          );

      final stoppedSession = WorkSession(
        id: active.id,
        taskId: active.taskId,
        startedAtUtc: _fromUtcMs(active.startedAt),
        endedAtUtc: _fromUtcMs(switchMs),
      );
      final oldTaskSessions = await (_db.select(
        _db.sessions,
      )..where((s) => s.taskId.equals(active.taskId))).get();
      var oldTotalMs = 0;
      for (final session in oldTaskSessions) {
        final endedAt = session.endedAt;
        if (endedAt != null) {
          final diff = endedAt - session.startedAt;
          if (diff > 0) {
            oldTotalMs += diff;
          }
        }
      }

      return SwitchActiveTaskResult(
        newSession: WorkSession(
          id: newSessionId,
          taskId: newTaskId,
          startedAtUtc: _fromUtcMs(switchMs),
          endedAtUtc: null,
        ),
        stopped: StopSessionResult(
          stoppedSession: stoppedSession,
          addedDuration: Duration(milliseconds: switchMs - active.startedAt),
          newTaskTotal: Duration(milliseconds: oldTotalMs),
        ),
      );
    });
  }

  @override
  Future<void> updateSession({
    required String sessionId,
    required DateTime startedAtUtc,
    required DateTime endedAtUtc,
  }) {
    return _runInWriteTransaction(() async {
      final startUtc = startedAtUtc.toUtc();
      final endUtc = endedAtUtc.toUtc();
      final nowUtc = _clock.nowUtc().toUtc();

      if (endUtc.isBefore(startUtc)) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.invalidTimeRange,
          'Bitiş zamanı başlangıç zamanından önce olamaz. Lütfen saatleri kontrol edin.',
        );
      }

      final startMs = startUtc.millisecondsSinceEpoch;
      final endMs = endUtc.millisecondsSinceEpoch;
      if (!endUtc.isAfter(startUtc) || endMs <= startMs) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.invalidTimeRange,
          'Bitiş zamanı başlangıç zamanından sonra olmalıdır.',
        );
      }

      if (endUtc.isAfter(nowUtc)) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.endTimeInFuture,
          'Bitiş zamanı şimdiki zamandan ileri olamaz.',
        );
      }

      final existing = await (_db.select(
        _db.sessions,
      )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
      if (existing == null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Düzenlenecek oturum bulunamadı.',
        );
      }

      final overlapping =
          await (_db.select(_db.sessions)
                ..where(
                  (s) =>
                      s.id.equals(sessionId).not() &
                      s.startedAt.isSmallerThanValue(endMs) &
                      (s.endedAt.isNull() |
                          s.endedAt.isBiggerThanValue(startMs)),
                )
                ..limit(1))
              .get();
      if (overlapping.isNotEmpty) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.sessionOverlap,
          'Seçilen zaman aralığı başka bir oturumla çakışıyor.',
        );
      }

      await (_db.update(
        _db.sessions,
      )..where((s) => s.id.equals(sessionId))).write(
        SessionsCompanion(startedAt: Value(startMs), endedAt: Value(endMs)),
      );
    });
  }

  @override
  Future<void> deleteSession(String sessionId) {
    return _runInWriteTransaction(() async {
      final deleted = await (_db.delete(
        _db.sessions,
      )..where((s) => s.id.equals(sessionId))).go();
      if (deleted == 0) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Silinecek oturum bulunamadı.',
        );
      }
    });
  }

  @override
  Future<CompleteTaskResult> completeTask(
    String taskId, {
    bool confirmLongSession = false,
  }) {
    return _runInWriteTransaction(() async {
      final task = await _requireTaskRow(taskId);
      if (task.completedAt != null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.taskAlreadyCompleted,
          'Bu görev zaten tamamlanmış.',
        );
      }

      final nowMs = _nowUtcMs();
      final activeTaskSessions = await (_db.select(
        _db.sessions,
      )..where((s) => s.taskId.equals(taskId) & s.endedAt.isNull())).get();

      StopSessionResult? stopped;
      for (final active in activeTaskSessions) {
        _ensureNoClockSkew(startedAtMs: active.startedAt, endedAtMs: nowMs);
        _ensureNotSuspiciouslyLong(
          startedAtMs: active.startedAt,
          endedAtMs: nowMs,
          confirmed: confirmLongSession,
        );
        await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
            .write(SessionsCompanion(endedAt: Value(nowMs)));
        stopped = StopSessionResult(
          stoppedSession: WorkSession(
            id: active.id,
            taskId: active.taskId,
            startedAtUtc: _fromUtcMs(active.startedAt),
            endedAtUtc: _fromUtcMs(nowMs),
          ),
          addedDuration: Duration(milliseconds: nowMs - active.startedAt),
          newTaskTotal: Duration.zero,
        );
      }

      await (_db.update(_db.tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(completedAt: Value(nowMs)),
      );

      if (stopped != null) {
        final allSessions = await (_db.select(
          _db.sessions,
        )..where((s) => s.taskId.equals(taskId))).get();
        var totalMs = 0;
        for (final session in allSessions) {
          final endedAt = session.endedAt;
          if (endedAt != null) {
            final diff = endedAt - session.startedAt;
            if (diff > 0) {
              totalMs += diff;
            }
          }
        }
        stopped = StopSessionResult(
          stoppedSession: stopped.stoppedSession,
          addedDuration: stopped.addedDuration,
          newTaskTotal: Duration(milliseconds: totalMs),
        );
      }

      return CompleteTaskResult(taskId: taskId, stopped: stopped);
    });
  }

  @override
  Future<void> reopenTask(String taskId) {
    return _runInWriteTransaction(() async {
      await _requireTaskRow(taskId);
      await (_db.update(_db.tasks)..where((t) => t.id.equals(taskId))).write(
        const TasksCompanion(completedAt: Value(null)),
      );
    });
  }

  @override
  Future<void> deleteTask(String taskId) {
    return _runInWriteTransaction(() async {
      await _requireTaskRow(
        taskId,
        notFoundMessage: 'Silinecek görev bulunamadı.',
      );
      // Delete sessions explicitly first: do not rely on FK cascade alone,
      // which may be inactive on some backends (e.g. Web) and would leave a
      // ghost active session blocking every future start.
      await (_db.delete(
        _db.sessions,
      )..where((s) => s.taskId.equals(taskId))).go();
      final deleted = await (_db.delete(
        _db.tasks,
      )..where((t) => t.id.equals(taskId))).go();
      if (deleted == 0) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Silinecek görev bulunamadı.',
        );
      }
    });
  }

  @override
  Future<void> dispose() {
    return _disposeFuture ??= _disposeInternal();
  }

  Future<void> _disposeInternal() async {
    // Stop accepting new writes, but drain everything already queued:
    // an operation the user already triggered must not be silently dropped.
    _acceptingWrites = false;
    try {
      await _writeTail;
    } finally {
      await _db.close();
    }
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    if (!_acceptingWrites) {
      return Future<T>.error(
        const TimeTrackingException(
          TimeTrackingErrorCode.storageFailure,
          'Veritabanı bağlantısı kapatıldı.',
        ),
      );
    }

    final completer = Completer<T>();
    _writeTail = _writeTail.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<T> _runInWriteTransaction<T>(Future<T> Function() action) {
    return _enqueueWrite(() async {
      try {
        return await _db.transaction(action);
      } on TimeTrackingException {
        rethrow;
      } catch (error, stackTrace) {
        // Keep the root cause diagnosable, while the user-facing message
        // stays generic and the transaction has already rolled back.
        debugPrint('JKGoingX storage error: $error\n$stackTrace');
        throw const TimeTrackingException(
          TimeTrackingErrorCode.storageFailure,
          'Kayıt sırasında bir depolama hatası oluştu. Değişiklikler geri alındı.',
        );
      }
    });
  }

  int _nowUtcMs() => _clock.nowUtc().toUtc().millisecondsSinceEpoch;

  DateTime _fromUtcMs(int utcMs) =>
      DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true);

  String _requireNonEmptyName(String raw, String message) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw TimeTrackingException(TimeTrackingErrorCode.emptyName, message);
    }
    return trimmed;
  }

  Future<TaskRow> _requireTaskRow(
    String taskId, {
    String notFoundMessage = 'Görev bulunamadı.',
  }) async {
    final task = await (_db.select(
      _db.tasks,
    )..where((t) => t.id.equals(taskId))).getSingleOrNull();
    if (task == null) {
      throw TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        notFoundMessage,
      );
    }
    return task;
  }

  Future<List<SessionRow>> _fetchActiveSessionRows() {
    return (_db.select(_db.sessions)..where((s) => s.endedAt.isNull())).get();
  }

  Future<SessionRow> _requireSingleActiveSessionRow({
    required String noActiveMessage,
  }) async {
    final activeSessions = await _fetchActiveSessionRows();
    if (activeSessions.isEmpty) {
      throw TimeTrackingException(
        TimeTrackingErrorCode.noActiveSession,
        noActiveMessage,
      );
    }
    if (activeSessions.length > 1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.storageFailure,
        'Birden fazla etkin oturum algılandı. Kayıt bütünlüğü bozulmuş olabilir.',
      );
    }
    return activeSessions.single;
  }

  void _ensureNoClockSkew({required int startedAtMs, required int endedAtMs}) {
    if (endedAtMs < startedAtMs) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.clockSkewDetected,
        'Cihaz saati oturum başlangıcından daha geri görünüyor. Lütfen cihaz saatini kontrol edin veya oturumu düzenleyin.',
      );
    }
  }

  void _ensureNotSuspiciouslyLong({
    required int startedAtMs,
    required int endedAtMs,
    required bool confirmed,
  }) {
    if (confirmed) return;
    final durationMs = endedAtMs - startedAtMs;
    if (durationMs > _longSessionThreshold.inMilliseconds) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.longSessionRequiresConfirmation,
        'Bu oturum 24 saatten uzun görünüyor. Cihaz saati ileri alınmış olabilir; yine de bu süreyi kaydetmek istiyor musunuz?',
      );
    }
  }

  /// A new session starting at [startMs] runs until stopped, so it would
  /// overlap any finished session that ends after [startMs] (this happens
  /// when the wall clock moved backwards into a previous interval).
  Future<void> _ensureStartDoesNotOverlapFinished(
    int startMs, {
    String? excludeSessionId,
  }) async {
    final query = _db.select(_db.sessions)
      ..where(
        (s) =>
            s.endedAt.isNotNull() &
            s.endedAt.isBiggerThanValue(startMs) &
            (excludeSessionId == null
                ? const Constant(true)
                : s.id.equals(excludeSessionId).not()),
      )
      ..limit(1);
    final overlapping = await query.get();
    if (overlapping.isNotEmpty) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.sessionOverlap,
        'Yeni oturum mevcut kayıtlarla çakışacağı için başlatılamadı. Cihaz saatini kontrol edin.',
      );
    }
  }

  Future<TopicRow> _requireTopicRow(String topicId) async {
    final topic = await (_db.select(
      _db.topics,
    )..where((t) => t.id.equals(topicId))).getSingleOrNull();
    if (topic == null) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Konu bulunamadı.',
      );
    }
    return topic;
  }

  String _normalizeTopicName(String name) {
    // Fold Turkish dotted/dotless I variants so 'ÇİZİM', 'ÇIZIM' and
    // 'çizim' all match (Dart lowercases 'İ' to 'i' + combining dot).
    return name.trim().toLowerCase().replaceAll('i̇', 'i').replaceAll('ı', 'i');
  }

  Future<TopicRow?> _findTopicByNormalizedName(String name) async {
    final normalized = _normalizeTopicName(name);
    final topics = await _db.select(_db.topics).get();
    for (final topic in topics) {
      if (_normalizeTopicName(topic.name) == normalized) {
        return topic;
      }
    }
    return null;
  }

  Future<String?> _resolveTopicIdInTransaction({
    String? topicId,
    String? newTopicName,
    required int nowMs,
  }) async {
    if (newTopicName != null) {
      final trimmedTopicName = _requireNonEmptyName(
        newTopicName,
        'Konu adı boş bırakılamaz.',
      );
      final existing = await _findTopicByNormalizedName(trimmedTopicName);
      if (existing != null) {
        return existing.id;
      }
      final newTopicId = _uuid.v4();
      await _db
          .into(_db.topics)
          .insert(
            TopicsCompanion.insert(
              id: newTopicId,
              name: trimmedTopicName,
              createdAt: nowMs,
            ),
          );
      return newTopicId;
    }

    if (topicId != null) {
      final existingTopic = await (_db.select(
        _db.topics,
      )..where((t) => t.id.equals(topicId))).getSingleOrNull();
      if (existingTopic == null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.notFound,
          'Seçilen konu bulunamadı.',
        );
      }
      return existingTopic.id;
    }

    return null;
  }

  int _compareTaskSummaries(TaskSummary a, TaskSummary b) {
    final aCompleted = a.task.completedAtUtc;
    final bCompleted = b.task.completedAtUtc;
    if (aCompleted == null && bCompleted != null) return -1;
    if (aCompleted != null && bCompleted == null) return 1;
    if (aCompleted != null && bCompleted != null) {
      final completedCmp = bCompleted.compareTo(aCompleted);
      if (completedCmp != 0) return completedCmp;
    }
    final createdCmp = a.task.createdAtUtc.compareTo(b.task.createdAtUtc);
    if (createdCmp != 0) return createdCmp;
    return a.task.id.compareTo(b.task.id);
  }

  Topic _mapTopic(TopicRow row) {
    return Topic(
      id: row.id,
      name: row.name,
      createdAtUtc: _fromUtcMs(row.createdAt),
    );
  }

  WorkSession _mapSession(SessionRow row) {
    return WorkSession(
      id: row.id,
      taskId: row.taskId,
      startedAtUtc: _fromUtcMs(row.startedAt),
      endedAtUtc: row.endedAt == null ? null : _fromUtcMs(row.endedAt!),
    );
  }
}
