import 'dart:async';

import 'package:drift/drift.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/domain/clock.dart';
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
  DriftTimeTrackingService(
    this._db, {
    Clock? clock,
    Uuid? uuid,
  }) : _clock = clock ?? const SystemClock(),
       _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Clock _clock;
  final Uuid _uuid;

  Future<void> _writeTail = Future<void>.value();
  bool _isDisposed = false;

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
    return _buildTaskSummaryQuery().watch().map(_groupTaskRows);
  }

  @override
  Stream<TaskSummary?> watchTask(String taskId) {
    return _buildTaskSummaryQuery(taskId: taskId).watch().map((rows) {
      final grouped = _groupTaskRows(rows);
      return grouped.isEmpty ? null : grouped.first;
    });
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
      final trimmed = _requireNonEmptyName(
        name,
        'Konu adı boş bırakılamaz.',
      );
      final nowMs = _nowUtcMs();
      final id = _uuid.v4();
      await _db.into(_db.topics).insert(
        TopicsCompanion.insert(id: id, name: trimmed, createdAt: nowMs),
      );
      return Topic(
        id: id,
        name: trimmed,
        createdAtUtc: _fromUtcMs(nowMs),
      );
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
      await _db.into(_db.tasks).insert(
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
    return _runInWriteTransaction(() async {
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

      final nowMs = _nowUtcMs();
      final id = _uuid.v4();
      await _db.into(_db.sessions).insert(
        SessionsCompanion.insert(
          id: id,
          taskId: taskId,
          startedAt: nowMs,
        ),
      );
      return WorkSession(
        id: id,
        taskId: taskId,
        startedAtUtc: _fromUtcMs(nowMs),
        endedAtUtc: null,
      );
    });
  }

  @override
  Future<StopSessionResult> stopActiveSession() {
    return _runInWriteTransaction(() async {
      final active = await _requireSingleActiveSessionRow(
        noActiveMessage: 'Durdurulacak etkin bir oturum bulunamadı.',
      );
      final nowMs = _nowUtcMs();
      _ensureNoClockSkew(startedAtMs: active.startedAt, endedAtMs: nowMs);

      await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
          .write(SessionsCompanion(endedAt: Value(nowMs)));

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
        endedAtUtc: _fromUtcMs(nowMs),
      );
      return StopSessionResult(
        stoppedSession: stoppedSession,
        addedDuration: Duration(milliseconds: nowMs - active.startedAt),
        newTaskTotal: Duration(milliseconds: totalMs),
      );
    });
  }

  @override
  Future<WorkSession> switchActiveTask(String newTaskId) {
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

      await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
          .write(SessionsCompanion(endedAt: Value(switchMs)));

      final newSessionId = _uuid.v4();
      await _db.into(_db.sessions).insert(
        SessionsCompanion.insert(
          id: newSessionId,
          taskId: newTaskId,
          startedAt: switchMs,
        ),
      );

      return WorkSession(
        id: newSessionId,
        taskId: newTaskId,
        startedAtUtc: _fromUtcMs(switchMs),
        endedAtUtc: null,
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
                      (s.endedAt.isNull() | s.endedAt.isBiggerThanValue(startMs)),
                )
                ..limit(1))
              .get();
      if (overlapping.isNotEmpty) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.sessionOverlap,
          'Seçilen zaman aralığı başka bir oturumla çakışıyor.',
        );
      }

      await (_db.update(_db.sessions)..where((s) => s.id.equals(sessionId)))
          .write(
            SessionsCompanion(
              startedAt: Value(startMs),
              endedAt: Value(endMs),
            ),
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
  Future<void> completeTask(String taskId) {
    return _runInWriteTransaction(() async {
      final task = await _requireTaskRow(taskId);
      if (task.completedAt != null) {
        throw const TimeTrackingException(
          TimeTrackingErrorCode.taskAlreadyCompleted,
          'Bu görev zaten tamamlanmış.',
        );
      }

      final nowMs = _nowUtcMs();
      final activeTaskSessions =
          await (_db.select(_db.sessions)..where(
                (s) => s.taskId.equals(taskId) & s.endedAt.isNull(),
              ))
              .get();

      for (final active in activeTaskSessions) {
        _ensureNoClockSkew(startedAtMs: active.startedAt, endedAtMs: nowMs);
        await (_db.update(_db.sessions)..where((s) => s.id.equals(active.id)))
            .write(SessionsCompanion(endedAt: Value(nowMs)));
      }

      await (_db.update(_db.tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(completedAt: Value(nowMs)),
      );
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
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    try {
      await _writeTail;
    } finally {
      await _db.close();
    }
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    if (_isDisposed) {
      return Future<T>.error(
        const TimeTrackingException(
          TimeTrackingErrorCode.storageFailure,
          'Veritabanı bağlantısı kapatıldı.',
        ),
      );
    }

    final completer = Completer<T>();
    _writeTail = _writeTail.then((_) async {
      if (_isDisposed) {
        completer.completeError(
          const TimeTrackingException(
            TimeTrackingErrorCode.storageFailure,
            'Veritabanı bağlantısı kapatıldı.',
          ),
        );
        return;
      }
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
      } catch (_) {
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

  void _ensureNoClockSkew({
    required int startedAtMs,
    required int endedAtMs,
  }) {
    if (endedAtMs < startedAtMs) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.clockSkewDetected,
        'Cihaz saati oturum başlangıcından daha geri görünüyor. Lütfen cihaz saatini kontrol edin veya oturumu düzenleyin.',
      );
    }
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
      final newTopicId = _uuid.v4();
      await _db.into(_db.topics).insert(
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

  JoinedSelectStatement _buildTaskSummaryQuery({String? taskId}) {
    final query = _db.select(_db.tasks).join([
      leftOuterJoin(
        _db.topics,
        _db.topics.id.equalsExp(_db.tasks.topicId),
      ),
      leftOuterJoin(
        _db.sessions,
        _db.sessions.taskId.equalsExp(_db.tasks.id),
      ),
    ]);
    if (taskId != null) {
      query.where(_db.tasks.id.equals(taskId));
    }
    query.orderBy([
      OrderingTerm.asc(_db.tasks.createdAt),
      OrderingTerm.asc(_db.tasks.id),
      OrderingTerm.desc(_db.sessions.startedAt),
      OrderingTerm.desc(_db.sessions.id),
    ]);
    return query;
  }

  List<TaskSummary> _groupTaskRows(List<TypedResult> rows) {
    final accumulators = <String, _TaskAccumulator>{};
    for (final row in rows) {
      final taskRow = row.readTable(_db.tasks);
      final topicRow = row.readTableOrNull(_db.topics);
      final sessionRow = row.readTableOrNull(_db.sessions);

      final acc = accumulators.putIfAbsent(
        taskRow.id,
        () => _TaskAccumulator(
          task: _mapTask(taskRow),
          topic: topicRow == null ? null : _mapTopic(topicRow),
        ),
      );
      if (sessionRow != null) {
        acc.addSession(_mapSession(sessionRow));
      }
    }

    final summaries = [for (final acc in accumulators.values) acc.build()];
    summaries.sort(_compareTaskSummaries);
    return summaries;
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

  TaskItem _mapTask(TaskRow row) {
    return TaskItem(
      id: row.id,
      name: row.name,
      topicId: row.topicId,
      createdAtUtc: _fromUtcMs(row.createdAt),
      completedAtUtc: row.completedAt == null
          ? null
          : _fromUtcMs(row.completedAt!),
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

final class _TaskAccumulator {
  _TaskAccumulator({required this.task, required this.topic});

  final TaskItem task;
  final Topic? topic;
  final Set<String> _seenSessionIds = <String>{};
  int _completedMs = 0;
  WorkSession? _activeSession;

  void addSession(WorkSession session) {
    if (!_seenSessionIds.add(session.id)) {
      return;
    }
    if (session.endedAtUtc == null) {
      _activeSession = session;
      return;
    }
    final diffMs =
        session.endedAtUtc!.millisecondsSinceEpoch -
        session.startedAtUtc.millisecondsSinceEpoch;
    if (diffMs > 0) {
      _completedMs += diffMs;
    }
  }

  TaskSummary build() {
    return TaskSummary(
      task: task,
      topic: topic,
      completedDuration: Duration(milliseconds: _completedMs),
      activeSession: _activeSession,
    );
  }
}
