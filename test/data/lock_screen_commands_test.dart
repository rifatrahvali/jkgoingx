import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/domain/lock_screen.dart';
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

int ms(DateTime utc) => utc.millisecondsSinceEpoch;

DateTime at(int hour, int minute) => DateTime.utc(2026, 6, 1, hour, minute);

PendingLockCommand stopCommand(
  String id, {
  required DateTime atUtc,
  String? taskId,
  String? sessionId,
}) => PendingLockCommand(
  commandId: id,
  type: PendingLockCommandType.stop,
  timestampUtcMs: ms(atUtc),
  taskId: taskId,
  sessionId: sessionId,
);

PendingLockCommand startCommand(
  String id, {
  required DateTime atUtc,
  required String taskId,
  String? sessionId,
}) => PendingLockCommand(
  commandId: id,
  type: PendingLockCommandType.start,
  timestampUtcMs: ms(atUtc),
  taskId: taskId,
  sessionId: sessionId,
);

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('lock-screen command queue', () {
    late FakeClock clock;
    late TimeTrackingService service;

    setUp(() {
      clock = FakeClock(at(9, 0));
      service = DriftTimeTrackingService(
        AppDatabase(NativeDatabase.memory()),
        clock: clock,
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    test('single stop is stored with its recorded UTC timestamp', () async {
      final task = await service.createTask(name: 'Eskiz');
      final session = await service.startTask(task.id);

      // The app only drains the queue hours later; the stored end must be
      // the lock-screen tap time (09:37), not `clock.now()` (12:00).
      clock.setNow(at(12, 0));
      final result = await service.applyPendingLockScreenCommands([
        stopCommand(
          'cmd-stop-1',
          atUtc: at(9, 37),
          taskId: task.id,
          sessionId: session.id,
        ),
      ]);

      expect(result.appliedCommandIds, ['cmd-stop-1']);
      expect(result.skipped, isEmpty);
      final sessions = await service.watchTaskSessions(task.id).first;
      expect(sessions.single.endedAtUtc, at(9, 37));
      final summary = await service.watchTask(task.id).first;
      expect(summary?.completedDuration, const Duration(minutes: 37));
      expect(summary?.isRunning, isFalse);
    });

    test(
      'stop -> start -> stop queue applies chronologically as two sessions',
      () async {
        final task = await service.createTask(name: 'Portre');
        final first = await service.startTask(task.id);

        clock.setNow(at(15, 0));
        // Deliberately out of order: application must sort by timestamp.
        final result = await service.applyPendingLockScreenCommands([
          stopCommand(
            'cmd-stop-2',
            atUtc: at(10, 25),
            taskId: task.id,
            sessionId: 'lock-session-2',
          ),
          startCommand(
            'cmd-start-2',
            atUtc: at(10, 20),
            taskId: task.id,
            sessionId: 'lock-session-2',
          ),
          stopCommand(
            'cmd-stop-1',
            atUtc: at(10, 10),
            taskId: task.id,
            sessionId: first.id,
          ),
        ]);

        expect(result.skipped, isEmpty);
        expect(result.appliedCommandIds, [
          'cmd-stop-1',
          'cmd-start-2',
          'cmd-stop-2',
        ]);
        final sessions = await service.watchTaskSessions(task.id).first;
        expect(sessions, hasLength(2));
        // Newest first.
        expect(sessions[0].id, 'lock-session-2');
        expect(sessions[0].startedAtUtc, at(10, 20));
        expect(sessions[0].endedAtUtc, at(10, 25));
        expect(sessions[1].id, first.id);
        expect(sessions[1].startedAtUtc, at(9, 0));
        expect(sessions[1].endedAtUtc, at(10, 10));

        final summary = await service.watchTask(task.id).first;
        expect(summary?.completedDuration, const Duration(minutes: 75));
      },
    );

    test(
      'invalid commands are skipped without blocking later commands',
      () async {
        final task = await service.createTask(name: 'Algoritma');
        final session = await service.startTask(task.id);
        final completed = await service.createTask(name: 'Bitti');
        await service.completeTask(completed.id);

        clock.setNow(at(14, 0));
        final result = await service.applyPendingLockScreenCommands([
          // Deleted/missing task.
          startCommand(
            'cmd-missing-task',
            atUtc: at(9, 5),
            taskId: 'missing-task',
          ),
          // Completed task cannot start.
          startCommand(
            'cmd-completed-task',
            atUtc: at(9, 6),
            taskId: completed.id,
          ),
          // Unknown session cannot be stopped.
          stopCommand(
            'cmd-unknown-session',
            atUtc: at(9, 7),
            taskId: task.id,
            sessionId: 'no-such-session',
          ),
          // Overlapping start while the app session is still running.
          startCommand('cmd-overlap', atUtc: at(9, 8), taskId: task.id),
          // Valid stop + restart carry the queue to completion.
          stopCommand(
            'cmd-stop',
            atUtc: at(9, 30),
            taskId: task.id,
            sessionId: session.id,
          ),
          startCommand(
            'cmd-start',
            atUtc: at(9, 40),
            taskId: task.id,
            sessionId: 'lock-session-valid',
          ),
          stopCommand(
            'cmd-stop-2',
            atUtc: at(9, 50),
            taskId: task.id,
            sessionId: 'lock-session-valid',
          ),
        ]);

        expect(result.appliedCommandIds, [
          'cmd-stop',
          'cmd-start',
          'cmd-stop-2',
        ]);
        expect(
          result.skipped.map((skip) => skip.command.commandId),
          containsAll([
            'cmd-missing-task',
            'cmd-completed-task',
            'cmd-unknown-session',
            'cmd-overlap',
          ]),
        );
        expect(
          result.skipped
              .singleWhere((s) => s.command.commandId == 'cmd-missing-task')
              .code,
          TimeTrackingErrorCode.notFound,
        );
        expect(
          result.skipped
              .singleWhere((s) => s.command.commandId == 'cmd-completed-task')
              .code,
          TimeTrackingErrorCode.taskAlreadyCompleted,
        );
        expect(
          result.skipped
              .singleWhere((s) => s.command.commandId == 'cmd-overlap')
              .code,
          TimeTrackingErrorCode.activeSessionExists,
        );
        // Final (non-storage) failures are all acknowledgeable.
        expect(result.acknowledgeableCommandIds, hasLength(7));

        final sessions = await service.watchTaskSessions(task.id).first;
        expect(sessions, hasLength(2));
        final summary = await service.watchTask(task.id).first;
        expect(summary?.completedDuration, const Duration(minutes: 40));
        expect(summary?.isRunning, isFalse);
      },
    );

    test(
      'overlapping start timestamp is skipped, duplicate command ids once',
      () async {
        final task = await service.createTask(name: 'Okuma');
        await service.startTask(task.id);
        clock.advance(const Duration(minutes: 30));
        await service.stopActiveSession(); // [09:00, 09:30]

        clock.setNow(at(18, 0));
        final stopAgain = stopCommand(
          'cmd-dup',
          atUtc: at(9, 15),
          taskId: task.id,
        );
        final result = await service.applyPendingLockScreenCommands([
          // Starts inside the finished [09:00, 09:30] interval.
          startCommand('cmd-inside', atUtc: at(9, 15), taskId: task.id),
          stopAgain,
          // Same command id delivered twice: applied/skipped only once.
          stopAgain,
        ]);

        expect(result.applied, isEmpty);
        expect(result.skipped.map((s) => s.command.commandId), [
          'cmd-inside',
          'cmd-dup',
        ]);
        expect(result.skipped.first.code, TimeTrackingErrorCode.sessionOverlap);
        expect(result.skipped.last.code, TimeTrackingErrorCode.noActiveSession);
        final sessions = await service.watchTaskSessions(task.id).first;
        expect(sessions, hasLength(1));
      },
    );

    test(
      'stop creating a >24h session is skipped and session stays running',
      () async {
        final task = await service.createTask(name: 'Uzun');
        final session = await service.startTask(task.id);

        final result = await service.applyPendingLockScreenCommands([
          stopCommand(
            'cmd-25h',
            atUtc: at(9, 0).add(const Duration(hours: 25)),
            taskId: task.id,
            sessionId: session.id,
          ),
        ]);

        expect(result.applied, isEmpty);
        expect(
          result.skipped.single.code,
          TimeTrackingErrorCode.longSessionRequiresConfirmation,
        );
        final summary = await service.watchTask(task.id).first;
        expect(summary?.isRunning, isTrue);
      },
    );

    test('stop with mismatched task does not stop another session', () async {
      final taskA = await service.createTask(name: 'A');
      final taskB = await service.createTask(name: 'B');
      final session = await service.startTask(taskA.id);

      final result = await service.applyPendingLockScreenCommands([
        stopCommand(
          'cmd-wrong-task',
          atUtc: at(9, 20),
          taskId: taskB.id,
          sessionId: session.id,
        ),
      ]);

      expect(result.applied, isEmpty);
      expect(result.skipped.single.code, TimeTrackingErrorCode.noActiveSession);
      expect((await service.watchTask(taskA.id).first)?.isRunning, isTrue);
    });

    test('empty queue is a no-op', () async {
      final result = await service.applyPendingLockScreenCommands(const []);
      expect(result.applied, isEmpty);
      expect(result.skipped, isEmpty);
      expect(result.acknowledgeableCommandIds, isEmpty);
    });
  });

  group('LockScreenSnapshot.fromTasks', () {
    final base = DateTime.utc(2026, 12, 13, 9);

    TaskSummary summary(
      String id, {
      Duration completed = Duration.zero,
      WorkSession? active,
      DateTime? lastActivity,
      DateTime? created,
      DateTime? completedAt,
    }) => TaskSummary(
      task: TaskItem(
        id: id,
        name: 'Task $id',
        topicId: null,
        createdAtUtc: created ?? base,
        completedAtUtc: completedAt,
      ),
      topic: null,
      completedDuration: completed,
      activeSession: active,
      lastActivityAtUtc: lastActivity,
    );

    test('open tasks are ordered most-recently-active first', () {
      final snapshot = LockScreenSnapshot.fromTasks([
        summary('old', lastActivity: base),
        summary(
          'running',
          active: WorkSession(
            id: 's-running',
            taskId: 'running',
            startedAtUtc: base.add(const Duration(hours: 3)),
            endedAtUtc: null,
          ),
          lastActivity: base.add(const Duration(hours: 3)),
        ),
        summary(
          'recent',
          completed: const Duration(minutes: 5),
          lastActivity: base.add(const Duration(hours: 2)),
        ),
        summary(
          'done',
          lastActivity: base.add(const Duration(hours: 4)),
          completedAt: base.add(const Duration(hours: 4)),
        ),
      ]);

      expect(snapshot.openTasks.map((task) => task.id), [
        'running',
        'recent',
        'old',
      ]);
      expect(snapshot.lastOpenTask?.id, 'running');
      expect(snapshot.active?.sessionId, 's-running');
      expect(snapshot.isRunning, isTrue);
    });

    test('running -> stopped transition derives a stopped entry', () {
      final running = summary(
        'A',
        active: WorkSession(
          id: 's-A',
          taskId: 'A',
          startedAtUtc: base,
          endedAtUtc: null,
        ),
      );
      final previous = LockScreenSnapshot.fromTasks([running]);
      final stopped = LockScreenSnapshot.fromTasks([
        summary(
          'A',
          completed: const Duration(minutes: 42),
          lastActivity: base.add(const Duration(minutes: 42)),
        ),
      ], previous: previous);

      expect(stopped.isRunning, isFalse);
      expect(stopped.stopped?.sessionId, 's-A');
      expect(stopped.stopped?.startedAtUtcMs, ms(base));
      expect(
        stopped.stopped?.stoppedAtUtcMs,
        ms(base.add(const Duration(minutes: 42))),
      );
      expect(stopped.stopped?.previousMs, 42 * 60 * 1000);
    });

    test('command parsing tolerates malformed queue entries', () {
      expect(PendingLockCommand.tryParse(null), isNull);
      expect(PendingLockCommand.tryParse({'type': 'start'}), isNull);
      expect(
        PendingLockCommand.tryParse({
          'commandId': 'c1',
          'type': 'bogus',
          'timestampUtcMs': 123,
        }),
        isNull,
      );
      final parsed = PendingLockCommand.tryParse({
        'commandId': 'c2',
        'type': 'stop',
        'timestampUtcMs': 456.0,
        'taskId': 't1',
        'sessionId': 's1',
      });
      expect(parsed?.timestampUtcMs, 456);
      expect(parsed?.type, PendingLockCommandType.stop);
      expect(
        PendingLockCommand.rawCommandId({'commandId': 'c1', 'type': 'bogus'}),
        'c1',
      );
    });
  });
}
