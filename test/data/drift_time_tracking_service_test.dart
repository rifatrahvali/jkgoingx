import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/backup_exclusion.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/domain/time_tracking_service.dart';

final class FakeClock implements Clock {
  FakeClock(DateTime initialUtc) : _nowUtc = initialUtc.toUtc();

  DateTime _nowUtc;

  @override
  DateTime nowUtc() => _nowUtc;

  void advance(Duration delta) {
    _nowUtc = _nowUtc.add(delta);
  }

  void setNow(DateTime utcTime) {
    _nowUtc = utcTime.toUtc();
  }
}

final class FailingWriteInterceptor extends QueryInterceptor {
  bool failNextSessionInsert = false;
  bool failNextCommit = false;

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (failNextSessionInsert && statement.contains('"sessions"')) {
      failNextSessionInsert = false;
      throw StateError('Simulated disk write failure during session insert');
    }
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) {
    if (failNextCommit) {
      failNextCommit = false;
      throw StateError('Simulated commit failure');
    }
    return super.commitTransaction(inner);
  }
}

Matcher throwsTimeTrackingError(TimeTrackingErrorCode code) {
  return throwsA(
    isA<TimeTrackingException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.message, 'message', isNotEmpty),
  );
}

Duration topicTotalAt(
  List<TaskSummary> allTasks,
  String topicId,
  DateTime nowUtc,
) {
  var total = Duration.zero;
  for (final summary in allTasks) {
    if (summary.task.topicId == topicId) {
      total += summary.totalDurationAt(nowUtc);
    }
  }
  return total;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('DriftTimeTrackingService', () {
    late FakeClock clock;
    late AppDatabase db;
    late TimeTrackingService service;
    late FailingWriteInterceptor interceptor;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 6, 1, 9, 0));
      interceptor = FailingWriteInterceptor();
      db = AppDatabase(NativeDatabase.memory().interceptWith(interceptor));
      service = DriftTimeTrackingService(db, clock: clock);
    });

    tearDown(() async {
      await service.dispose();
    });

    group('topics and tasks management', () {
      test('rejects empty or whitespace-only names', () async {
        await expectLater(
          () => service.createTopic('   '),
          throwsTimeTrackingError(TimeTrackingErrorCode.emptyName),
        );
        await expectLater(
          () => service.createTask(name: ' \t '),
          throwsTimeTrackingError(TimeTrackingErrorCode.emptyName),
        );

        final task = await service.createTask(name: '  Eskiz defteri  ');
        expect(task.name, 'Eskiz defteri');

        await expectLater(
          () => service.renameTask(task.id, '   '),
          throwsTimeTrackingError(TimeTrackingErrorCode.emptyName),
        );

        // Creating a task with whitespace newTopicName must fail atomically.
        await expectLater(
          () => service.createTask(name: 'Yeni görev', newTopicName: '   '),
          throwsTimeTrackingError(TimeTrackingErrorCode.emptyName),
        );

        final tasks = await service.watchAllTasks().first;
        expect(tasks.map((e) => e.task.name), ['Eskiz defteri']);
      });

      test('creates task with existing topic or inline new topic', () async {
        final topic = await service.createTopic('Çizim');
        clock.advance(const Duration(minutes: 1));
        final task1 = await service.createTask(
          name: 'Eskiz defteri',
          topicId: topic.id,
        );
        clock.advance(const Duration(minutes: 1));
        final task2 = await service.createTask(
          name: 'Algoritma çalışması',
          newTopicName: 'Yazılım',
        );
        clock.advance(const Duration(minutes: 1));
        final task3 = await service.createTask(name: 'Serbest okuma');

        final topics = await service.watchTopics().first;
        expect(topics.map((t) => t.name), ['Çizim', 'Yazılım']);

        final summaries = await service.watchAllTasks().first;
        expect(summaries, hasLength(3));
        expect(summaries[0].task.id, task1.id);
        expect(summaries[0].topic?.name, 'Çizim');
        expect(summaries[1].task.id, task2.id);
        expect(summaries[1].topic?.name, 'Yazılım');
        expect(summaries[2].task.id, task3.id);
        expect(summaries[2].topic, isNull);
      });

      test('updates task name and topic, including clearing topic', () async {
        final t1 = await service.createTopic('Çizim');
        final task = await service.createTask(name: 'Eskiz');

        await service.renameTask(task.id, 'Eskiz defteri');
        await service.updateTaskTopic(task.id, topicId: t1.id);

        var summary = await service.watchTask(task.id).first;
        expect(summary?.task.name, 'Eskiz defteri');
        expect(summary?.topic?.id, t1.id);

        await service.updateTaskTopic(task.id, newTopicName: 'Tasarım');
        summary = await service.watchTask(task.id).first;
        expect(summary?.topic?.name, 'Tasarım');

        await service.updateTaskTopic(task.id);
        summary = await service.watchTask(task.id).first;
        expect(summary?.topic, isNull);
      });

      test('throws notFound for missing task or topic references', () async {
        await expectLater(
          () => service.createTask(name: 'Görev', topicId: 'missing-topic'),
          throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
        );
        await expectLater(
          () => service.renameTask('missing-task', 'Yeni ad'),
          throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
        );
        await expectLater(
          () => service.updateTaskTopic('missing-task'),
          throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
        );
      });
    });

    group('start, stop, and duration accumulation', () {
      test('tracks multiple sessions and preserves exact sums', () async {
        final task = await service.createTask(name: 'Eskiz defteri');

        final s1 = await service.startTask(task.id);
        expect(s1.isRunning, isTrue);
        expect(s1.startedAtUtc, DateTime.utc(2026, 6, 1, 9, 0));

        clock.advance(const Duration(minutes: 15));
        final stop1 = await service.stopActiveSession();
        expect(stop1.addedDuration, const Duration(minutes: 15));
        expect(stop1.newTaskTotal, const Duration(minutes: 15));
        expect(stop1.stoppedSession.isRunning, isFalse);

        clock.advance(const Duration(minutes: 5));
        await service.startTask(task.id);
        clock.advance(const Duration(minutes: 25));
        final stop2 = await service.stopActiveSession();
        expect(stop2.addedDuration, const Duration(minutes: 25));
        expect(stop2.newTaskTotal, const Duration(minutes: 40));

        final summary = await service.watchTask(task.id).first;
        expect(summary?.completedDuration, const Duration(minutes: 40));
        expect(summary?.activeSession, isNull);

        final sessions = await service.watchTaskSessions(task.id).first;
        expect(sessions, hasLength(2));
        expect(sessions.first.startedAtUtc, DateTime.utc(2026, 6, 1, 9, 20));
        expect(sessions.last.startedAtUtc, DateTime.utc(2026, 6, 1, 9, 0));
      });

      test(
        'accumulates sub-minute durations without premature rounding',
        () async {
          final task = await service.createTask(name: 'Hızlı tekrar');

          await service.startTask(task.id);
          clock.advance(const Duration(seconds: 20));
          await service.stopActiveSession();

          clock.advance(const Duration(seconds: 10));
          await service.startTask(task.id);
          clock.advance(const Duration(seconds: 45));
          final stop2 = await service.stopActiveSession();

          expect(stop2.newTaskTotal, const Duration(seconds: 65));
          final summary = await service.watchTask(task.id).first;
          expect(summary?.completedDuration, const Duration(seconds: 65));
        },
      );

      test('prevents double-start and concurrent start calls', () async {
        final task1 = await service.createTask(name: 'Görev 1');
        final task2 = await service.createTask(name: 'Görev 2');

        final futures = [
          service.startTask(task1.id),
          service.startTask(task1.id),
        ];

        var successes = 0;
        var activeExistsFailures = 0;
        for (final future in futures) {
          try {
            await future;
            successes++;
          } on TimeTrackingException catch (e) {
            if (e.code == TimeTrackingErrorCode.activeSessionExists) {
              activeExistsFailures++;
            }
          }
        }
        expect(successes, 1);
        expect(activeExistsFailures, 1);

        await expectLater(
          () => service.startTask(task2.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.activeSessionExists),
        );

        final sessions1 = await service.watchTaskSessions(task1.id).first;
        final sessions2 = await service.watchTaskSessions(task2.id).first;
        expect(sessions1, hasLength(1));
        expect(sessions2, isEmpty);

        // Concurrent double-stop must stop once and reject the second call.
        clock.advance(const Duration(minutes: 3));
        final stopFutures = [
          service.stopActiveSession(),
          service.stopActiveSession(),
        ];
        var stopSuccesses = 0;
        var noActiveFailures = 0;
        for (final future in stopFutures) {
          try {
            await future;
            stopSuccesses++;
          } on TimeTrackingException catch (e) {
            if (e.code == TimeTrackingErrorCode.noActiveSession) {
              noActiveFailures++;
            }
          }
        }
        expect(stopSuccesses, 1);
        expect(noActiveFailures, 1);
      });

      test(
        'persists active session and totals across database reopen',
        () async {
          final tempDir = Directory.systemTemp.createTempSync(
            'jkgoingx_reopen_',
          );
          addTearDown(() {
            if (tempDir.existsSync()) {
              tempDir.deleteSync(recursive: true);
            }
          });
          final dbFile = File.fromUri(tempDir.uri.resolve('test.sqlite'));

          final clock1 = FakeClock(DateTime.utc(2026, 6, 1, 10, 0));
          final db1 = AppDatabase(NativeDatabase(dbFile));
          final service1 = DriftTimeTrackingService(db1, clock: clock1);

          final task = await service1.createTask(name: 'Kalıcı görev');
          await service1.startTask(task.id);
          clock1.advance(const Duration(minutes: 15));
          await service1.stopActiveSession();

          clock1.advance(const Duration(minutes: 5));
          await service1.startTask(task.id);
          await service1.dispose();

          // Simulate reopening the app 25 minutes later.
          final clock2 = FakeClock(DateTime.utc(2026, 6, 1, 10, 45));
          final db2 = AppDatabase(NativeDatabase(dbFile));
          final service2 = DriftTimeTrackingService(db2, clock: clock2);
          addTearDown(service2.dispose);

          final summary = await service2.watchTask(task.id).first;
          expect(summary, isNotNull);
          expect(summary!.isRunning, isTrue);
          expect(summary.completedDuration, const Duration(minutes: 15));
          expect(
            summary.totalDurationAt(clock2.nowUtc()),
            const Duration(minutes: 40),
          );
        },
      );
    });

    group('switching tasks and atomic rollback', () {
      test('switches active task using a single UTC timestamp', () async {
        final taskA = await service.createTask(name: 'Eskiz defteri');
        final taskB = await service.createTask(name: 'Portre çalışması');

        await service.startTask(taskA.id);
        clock.advance(const Duration(minutes: 12));

        final switchTime = clock.nowUtc();
        final switchResult = await service.switchActiveTask(taskB.id);
        final newSession = switchResult.newSession;

        expect(newSession.taskId, taskB.id);
        expect(newSession.startedAtUtc, switchTime);
        expect(newSession.isRunning, isTrue);
        expect(switchResult.stopped.addedDuration, const Duration(minutes: 12));
        expect(switchResult.stopped.newTaskTotal, const Duration(minutes: 12));
        expect(switchResult.stopped.stoppedSession.taskId, taskA.id);

        final sessionsA = await service.watchTaskSessions(taskA.id).first;
        expect(sessionsA, hasLength(1));
        expect(sessionsA.single.endedAtUtc, switchTime);
        expect(sessionsA.single.endedAtUtc, newSession.startedAtUtc);

        final summaryA = await service.watchTask(taskA.id).first;
        final summaryB = await service.watchTask(taskB.id).first;
        expect(summaryA?.isRunning, isFalse);
        expect(summaryA?.completedDuration, const Duration(minutes: 12));
        expect(summaryB?.isRunning, isTrue);
      });

      test('rolls back switchActiveTask when storage insert fails', () async {
        final taskA = await service.createTask(name: 'Eskiz defteri');
        final taskB = await service.createTask(name: 'Portre çalışması');

        final activeBefore = await service.startTask(taskA.id);
        clock.advance(const Duration(minutes: 10));

        interceptor.failNextSessionInsert = true;

        await expectLater(
          () => service.switchActiveTask(taskB.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.storageFailure),
        );

        final sessionsA = await service.watchTaskSessions(taskA.id).first;
        final sessionsB = await service.watchTaskSessions(taskB.id).first;
        expect(sessionsA, hasLength(1));
        expect(sessionsA.single.id, activeBefore.id);
        expect(sessionsA.single.isRunning, isTrue);
        expect(sessionsB, isEmpty);
      });

      test('rolls back transaction when commit fails', () async {
        final task = await service.createTask(name: 'Görev');
        await service.startTask(task.id);
        clock.advance(const Duration(minutes: 5));

        interceptor.failNextCommit = true;

        await expectLater(
          () => service.stopActiveSession(),
          throwsTimeTrackingError(TimeTrackingErrorCode.storageFailure),
        );

        final summary = await service.watchTask(task.id).first;
        expect(summary?.isRunning, isTrue);
        expect(summary?.completedDuration, Duration.zero);
      });

      test(
        'rejects switching when no active session or target invalid',
        () async {
          final taskA = await service.createTask(name: 'Görev A');
          final taskB = await service.createTask(name: 'Görev B');
          await service.completeTask(taskB.id);

          await expectLater(
            () => service.switchActiveTask(taskA.id),
            throwsTimeTrackingError(TimeTrackingErrorCode.noActiveSession),
          );

          await service.startTask(taskA.id);

          await expectLater(
            () => service.switchActiveTask(taskB.id),
            throwsTimeTrackingError(TimeTrackingErrorCode.taskAlreadyCompleted),
          );
          await expectLater(
            () => service.switchActiveTask(taskA.id),
            throwsTimeTrackingError(TimeTrackingErrorCode.activeSessionExists),
          );
          await expectLater(
            () => service.switchActiveTask('missing'),
            throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
          );

          final summaryA = await service.watchTask(taskA.id).first;
          expect(summaryA?.isRunning, isTrue);
        },
      );
    });

    group('session editing, overlap validation, and clock skew', () {
      test(
        'edits finished session and allows boundary-touching intervals',
        () async {
          final topic = await service.createTopic('Çizim');
          final task1 = await service.createTask(
            name: 'Eskiz',
            topicId: topic.id,
          );
          final task2 = await service.createTask(
            name: 'Portre',
            topicId: topic.id,
          );

          // Task 1: [09:00, 09:25]
          final s1 = await service.startTask(task1.id);
          clock.advance(const Duration(minutes: 25));
          await service.stopActiveSession();

          // Task 2: [09:30, 09:40]
          clock.advance(const Duration(minutes: 5));
          await service.startTask(task2.id);
          clock.advance(const Duration(minutes: 10));
          await service.stopActiveSession();

          // Move Task 1 end right to Task 2 start (09:30) and start to 09:10 => 20 dk.
          await service.updateSession(
            sessionId: s1.id,
            startedAtUtc: DateTime.utc(2026, 6, 1, 9, 10),
            endedAtUtc: DateTime.utc(2026, 6, 1, 9, 30),
          );

          final summary1 = await service.watchTask(task1.id).first;
          expect(summary1?.completedDuration, const Duration(minutes: 20));

          final allTasks = await service.watchAllTasks().first;
          expect(
            topicTotalAt(allTasks, topic.id, clock.nowUtc()),
            const Duration(minutes: 30),
          );
        },
      );

      test('edits a running session and stops it', () async {
        final task1 = await service.createTask(name: 'Görev 1');
        final task2 = await service.createTask(name: 'Görev 2');

        final running = await service.startTask(task1.id);
        clock.advance(const Duration(hours: 3));

        // User forgot timer open and corrects it to 20 minutes.
        await service.updateSession(
          sessionId: running.id,
          startedAtUtc: DateTime.utc(2026, 6, 1, 9, 0),
          endedAtUtc: DateTime.utc(2026, 6, 1, 9, 20),
        );

        final summary1 = await service.watchTask(task1.id).first;
        expect(summary1?.isRunning, isFalse);
        expect(summary1?.completedDuration, const Duration(minutes: 20));

        // Another task can now be started since no active session remains.
        final s2 = await service.startTask(task2.id);
        expect(s2.isRunning, isTrue);
      });

      test(
        'rejects overlapping sessions across same and different tasks',
        () async {
          final task1 = await service.createTask(name: 'Görev 1');
          final task2 = await service.createTask(name: 'Görev 2');

          // s1: [09:00, 09:20] on task1
          final s1 = await service.startTask(task1.id);
          clock.advance(const Duration(minutes: 20));
          await service.stopActiveSession();

          // s2: [09:30, 09:45] on task2
          clock.advance(const Duration(minutes: 10));
          await service.startTask(task2.id);
          clock.advance(const Duration(minutes: 15));
          await service.stopActiveSession();

          // s3: running from 10:00 on task2
          clock.advance(const Duration(minutes: 15));
          await service.startTask(task2.id);
          clock.advance(const Duration(minutes: 20)); // now = 10:20

          // Overlaps finished session on another task (task2 [09:30, 09:45]).
          await expectLater(
            () => service.updateSession(
              sessionId: s1.id,
              startedAtUtc: DateTime.utc(2026, 6, 1, 9, 15),
              endedAtUtc: DateTime.utc(2026, 6, 1, 9, 31),
            ),
            throwsTimeTrackingError(TimeTrackingErrorCode.sessionOverlap),
          );

          // Overlaps currently running session on task2 ([10:00, ...]).
          await expectLater(
            () => service.updateSession(
              sessionId: s1.id,
              startedAtUtc: DateTime.utc(2026, 6, 1, 9, 50),
              endedAtUtc: DateTime.utc(2026, 6, 1, 10, 5),
            ),
            throwsTimeTrackingError(TimeTrackingErrorCode.sessionOverlap),
          );

          // Original s1 must remain unchanged.
          final sessions1 = await service.watchTaskSessions(task1.id).first;
          expect(sessions1.single.startedAtUtc, DateTime.utc(2026, 6, 1, 9, 0));
          expect(sessions1.single.endedAtUtc, DateTime.utc(2026, 6, 1, 9, 20));

          // Touching the start of running session (end == 10:00) is allowed.
          await service.updateSession(
            sessionId: s1.id,
            startedAtUtc: DateTime.utc(2026, 6, 1, 9, 45),
            endedAtUtc: DateTime.utc(2026, 6, 1, 10, 0),
          );
          final updatedS1 =
              (await service.watchTaskSessions(task1.id).first).single;
          expect(updatedS1.endedAtUtc, DateTime.utc(2026, 6, 1, 10, 0));
        },
      );

      test('rejects invalid time ranges and future end times', () async {
        final task = await service.createTask(name: 'Görev');
        final session = await service.startTask(task.id);
        clock.advance(const Duration(minutes: 30));
        await service.stopActiveSession();

        // end < start
        await expectLater(
          () => service.updateSession(
            sessionId: session.id,
            startedAtUtc: DateTime.utc(2026, 6, 1, 9, 20),
            endedAtUtc: DateTime.utc(2026, 6, 1, 9, 10),
          ),
          throwsTimeTrackingError(TimeTrackingErrorCode.invalidTimeRange),
        );

        // end == start
        await expectLater(
          () => service.updateSession(
            sessionId: session.id,
            startedAtUtc: DateTime.utc(2026, 6, 1, 9, 10),
            endedAtUtc: DateTime.utc(2026, 6, 1, 9, 10),
          ),
          throwsTimeTrackingError(TimeTrackingErrorCode.invalidTimeRange),
        );

        // end > now
        await expectLater(
          () => service.updateSession(
            sessionId: session.id,
            startedAtUtc: DateTime.utc(2026, 6, 1, 9, 0),
            endedAtUtc: clock.nowUtc().add(const Duration(minutes: 1)),
          ),
          throwsTimeTrackingError(TimeTrackingErrorCode.endTimeInFuture),
        );
      });

      test('detects clock skew when system clock moves backwards', () async {
        final task1 = await service.createTask(name: 'Görev 1');
        final task2 = await service.createTask(name: 'Görev 2');
        await service.startTask(task1.id);

        clock.setNow(DateTime.utc(2026, 6, 1, 8, 55));

        await expectLater(
          () => service.stopActiveSession(),
          throwsTimeTrackingError(TimeTrackingErrorCode.clockSkewDetected),
        );
        await expectLater(
          () => service.switchActiveTask(task2.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.clockSkewDetected),
        );
        await expectLater(
          () => service.completeTask(task1.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.clockSkewDetected),
        );

        // Active session and task state remain intact after rollback.
        final summary1 = await service.watchTask(task1.id).first;
        expect(summary1?.isRunning, isTrue);
        expect(summary1?.task.isCompleted, isFalse);
      });

      test('deletes session and updates totals', () async {
        final task = await service.createTask(name: 'Görev');
        final s1 = await service.startTask(task.id);
        clock.advance(const Duration(minutes: 15));
        await service.stopActiveSession();

        clock.advance(const Duration(minutes: 5));
        final s2 = await service.startTask(task.id);
        clock.advance(const Duration(minutes: 20));
        await service.stopActiveSession();

        await service.deleteSession(s1.id);

        final summary = await service.watchTask(task.id).first;
        expect(summary?.completedDuration, const Duration(minutes: 20));
        final sessions = await service.watchTaskSessions(task.id).first;
        expect(sessions.map((s) => s.id), [s2.id]);

        await expectLater(
          () => service.deleteSession('missing'),
          throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
        );
      });
    });

    group('completion, reopening, topic totals, and foreign key cascades', () {
      test('completeTask stops active session atomically and preserves topic totals', () async {
        final topic = await service.createTopic('Çizim');
        final task1 = await service.createTask(
          name: 'Eskiz',
          topicId: topic.id,
        );
        final task2 = await service.createTask(
          name: 'Portre',
          topicId: topic.id,
        );

        // Task 1: 15 dk finished + 25 dk running -> completed atomically (40 dk).
        await service.startTask(task1.id);
        clock.advance(const Duration(minutes: 15));
        await service.stopActiveSession();

        clock.advance(const Duration(minutes: 5));
        await service.startTask(task1.id);
        clock.advance(const Duration(minutes: 25));
        await service.completeTask(task1.id);

        var summary1 = await service.watchTask(task1.id).first;
        expect(summary1?.task.isCompleted, isTrue);
        expect(summary1?.isRunning, isFalse);
        expect(summary1?.completedDuration, const Duration(minutes: 40));

        // Task 1 is completed, cannot start directly.
        await expectLater(
          () => service.startTask(task1.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.taskAlreadyCompleted),
        );
        await expectLater(
          () => service.completeTask(task1.id),
          throwsTimeTrackingError(TimeTrackingErrorCode.taskAlreadyCompleted),
        );

        // Task 2: 10 dk finished, then completed later so it orders before task1.
        clock.advance(const Duration(minutes: 5));
        await service.startTask(task2.id);
        clock.advance(const Duration(minutes: 10));
        await service.stopActiveSession();
        clock.advance(const Duration(minutes: 1));
        await service.completeTask(task2.id);

        final allTasks = await service.watchAllTasks().first;
        expect(
          topicTotalAt(allTasks, topic.id, clock.nowUtc()),
          const Duration(minutes: 50),
        );
        final completedTasks = allTasks
            .where((t) => t.task.isCompleted)
            .toList();
        expect(completedTasks.map((t) => t.task.id), [task2.id, task1.id]);

        // Reopen task1 and verify history/totals remain and timer can start again.
        await service.reopenTask(task1.id);
        summary1 = await service.watchTask(task1.id).first;
        expect(summary1?.task.isCompleted, isFalse);
        expect(summary1?.completedDuration, const Duration(minutes: 40));

        final restarted = await service.startTask(task1.id);
        expect(restarted.isRunning, isTrue);
      });

      test(
        'deleteTask cascades sessions while keeping other tasks intact',
        () async {
          final topic = await service.createTopic('Müzik');
          final task1 = await service.createTask(
            name: 'Gitar',
            topicId: topic.id,
          );
          final task2 = await service.createTask(
            name: 'Piyano',
            topicId: topic.id,
          );

          await service.startTask(task1.id);
          clock.advance(const Duration(minutes: 15));
          await service.stopActiveSession();

          // Keep task1 running when deleting it to ensure active session is also removed.
          clock.advance(const Duration(minutes: 5));
          await service.startTask(task1.id);
          await service.deleteTask(task1.id);

          expect(await service.watchTask(task1.id).first, isNull);
          expect(await service.watchTaskSessions(task1.id).first, isEmpty);

          // Verify raw sessions table has 0 rows for task1 (ON DELETE CASCADE).
          final remainingSessionsForTask1 = await (db.select(
            db.sessions,
          )..where((s) => s.taskId.equals(task1.id))).get();
          expect(remainingSessionsForTask1, isEmpty);

          // Task 2 can now start normally because task1's active session cascaded.
          final s2 = await service.startTask(task2.id);
          expect(s2.isRunning, isTrue);
          clock.advance(const Duration(minutes: 10));
          await service.stopActiveSession();

          final allTasks = await service.watchAllTasks().first;
          expect(allTasks.map((t) => t.task.id), [task2.id]);
          expect(
            topicTotalAt(allTasks, topic.id, clock.nowUtc()),
            const Duration(minutes: 10),
          );

          await expectLater(
            () => service.deleteTask('missing'),
            throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
          );
        },
      );

      test(
        'deleting a topic sets task topicId to null (ON DELETE SET NULL)',
        () async {
          final topic = await service.createTopic('Geçici konu');
          final task = await service.createTask(
            name: 'Görev',
            topicId: topic.id,
          );

          await service.startTask(task.id);
          clock.advance(const Duration(minutes: 15));
          await service.stopActiveSession();

          await (db.delete(
            db.topics,
          )..where((t) => t.id.equals(topic.id))).go();

          final summary = await service.watchTask(task.id).first;
          expect(summary, isNotNull);
          expect(summary!.task.topicId, isNull);
          expect(summary.topic, isNull);
          expect(summary.completedDuration, const Duration(minutes: 15));
        },
      );

      test('rejects writes after dispose', () async {
        await service.dispose();
        await expectLater(
          () => service.createTopic('Sonrası'),
          throwsTimeTrackingError(TimeTrackingErrorCode.storageFailure),
        );
      });
    });

    group('integrity fixes', () {
      test('reuses same-named topic case-insensitively', () async {
        final topic = await service.createTopic('Çizim');
        final again = await service.createTopic('  çizim ');
        expect(again.id, topic.id);

        final task = await service.createTask(
          name: 'Eskiz',
          newTopicName: 'ÇİZİM',
        );
        expect(task.topicId, topic.id);
        expect(await service.watchTopics().first, hasLength(1));
      });

      test(
        'renameTopic rejects duplicate names and deleteTopic detaches tasks',
        () async {
          final topicA = await service.createTopic('Çizim');
          final topicB = await service.createTopic('Kodlama');
          final task = await service.createTask(
            name: 'Eskiz',
            topicId: topicA.id,
          );

          await service.renameTopic(topicA.id, '  Resim ');
          expect(
            (await service.watchTopics().first)
                .singleWhere((t) => t.id == topicA.id)
                .name,
            'Resim',
          );
          await expectLater(
            () => service.renameTopic(topicA.id, 'kodlama'),
            throwsTimeTrackingError(TimeTrackingErrorCode.duplicateTopicName),
          );
          await expectLater(
            () => service.renameTopic('missing', 'Yeni'),
            throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
          );

          await service.deleteTopic(topicA.id);
          final summary = await service.watchTask(task.id).first;
          expect(summary!.task.topicId, isNull);
          expect(summary.topic, isNull);
          await expectLater(
            () => service.deleteTopic(topicA.id),
            throwsTimeTrackingError(TimeTrackingErrorCode.notFound),
          );
          expect(topicB.id, isNotEmpty);
        },
      );

      test(
        'starting after clock rollback into a finished interval is rejected',
        () async {
          final task = await service.createTask(name: 'Eskiz');
          await service.startTask(task.id);
          clock.advance(const Duration(minutes: 30));
          await service.stopActiveSession();

          clock.setNow(DateTime.utc(2026, 6, 1, 9, 15));
          await expectLater(
            () => service.startTask(task.id),
            throwsTimeTrackingError(TimeTrackingErrorCode.sessionOverlap),
          );
        },
      );

      test(
        'session longer than 24h requires confirmation on stop and switch',
        () async {
          final taskA = await service.createTask(name: 'A');
          final taskB = await service.createTask(name: 'B');
          await service.startTask(taskA.id);
          clock.advance(const Duration(hours: 25));

          await expectLater(
            () => service.stopActiveSession(),
            throwsTimeTrackingError(
              TimeTrackingErrorCode.longSessionRequiresConfirmation,
            ),
          );
          final switched = await service.switchActiveTask(
            taskB.id,
            confirmLongSession: true,
          );
          expect(switched.stopped.addedDuration, const Duration(hours: 25));
          expect(switched.newSession.taskId, taskB.id);

          clock.advance(const Duration(hours: 25));
          await expectLater(
            () => service.switchActiveTask(taskA.id),
            throwsTimeTrackingError(
              TimeTrackingErrorCode.longSessionRequiresConfirmation,
            ),
          );
          final stopped = await service.stopActiveSession(
            confirmLongSession: true,
          );
          expect(stopped.addedDuration, const Duration(hours: 25));
        },
      );

      test(
        'stopping at the same instant stores a zero-duration session',
        () async {
          final task = await service.createTask(name: 'Anlık');
          await service.startTask(task.id);
          final stopped = await service.stopActiveSession();
          expect(stopped.addedDuration, Duration.zero);
          expect(stopped.newTaskTotal, Duration.zero);
          final sessions = await service.watchTaskSessions(task.id).first;
          expect(sessions, hasLength(1));
          expect(sessions.single.endedAtUtc, sessions.single.startedAtUtc);
        },
      );

      test('deletes a running session', () async {
        final task = await service.createTask(name: 'Silinecek oturum');
        final session = await service.startTask(task.id);
        await service.deleteSession(session.id);
        expect(await service.watchTaskSessions(task.id).first, isEmpty);
        final summary = await service.watchTask(task.id).first;
        expect(summary!.isRunning, isFalse);
      });

      test('deleteTask removes sessions even with foreign keys off', () async {
        final task = await service.createTask(name: 'Eskiz');
        await service.startTask(task.id);
        clock.advance(const Duration(minutes: 5));
        await service.stopActiveSession();
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await service.deleteTask(task.id);
        expect(await db.select(db.sessions).get(), isEmpty);
        expect(await db.select(db.tasks).get(), isEmpty);
      });

      test('dispose drains writes queued before it was called', () async {
        final topicFuture = service.createTopic('Kuyruk');
        final taskFuture = service.createTask(name: 'Kuyruk görevi');
        final disposeFuture = service.dispose();

        final topic = await topicFuture;
        final task = await taskFuture;
        await disposeFuture;
        expect(topic.name, 'Kuyruk');
        expect(task.name, 'Kuyruk görevi');
      });
    });

    group('platform backup exclusion', () {
      test('excludePathFromBackup completes safely on temp directory', () {
        final dir = Directory.systemTemp.createTempSync('jkgoingx_backup_');
        addTearDown(() {
          if (dir.existsSync()) {
            dir.deleteSync(recursive: true);
          }
        });
        expect(
          () => excludePathFromBackup(dir.path, isDirectory: true),
          returnsNormally,
        );
      });
    });
  });
}
