import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/domain/lock_screen.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/ui/live_activity.dart';

void main() {
  const channel = MethodChannel('jkgoingx/timer');
  final start = DateTime.utc(2026, 12, 13);

  TaskSummary task(String id, {bool running = true, Duration? completed}) =>
      TaskSummary(
        task: TaskItem(
          id: id,
          name: 'Task $id',
          topicId: null,
          createdAtUtc: start,
          completedAtUtc: null,
        ),
        topic: null,
        completedDuration: completed ?? const Duration(minutes: 15),
        activeSession: running
            ? WorkSession(
                id: 'session-$id',
                taskId: id,
                startedAtUtc: start,
                endedAtUtc: null,
              )
            : null,
        lastActivityAtUtc: start.add(const Duration(minutes: 15)),
      );

  String? activeSessionIdOf(Object? payload) {
    if (payload is! Map) return null;
    final active = payload['active'];
    if (active is Map) return active['sessionId'] as String?;
    return payload['id'] as String?;
  }

  testWidgets('Lock screen sync mirrors committed sessions in order', (
    tester,
  ) async {
    final messages = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      messages.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final source = StreamController<List<TaskSummary>>();
    final sync = LiveActivitySync()..start(source.stream);
    addTearDown(() => tester.binding.removeObserver(sync));
    source
      ..add([])
      ..add([task('A')])
      ..add([task('A')])
      ..add([task('B')])
      ..add([]);
    await tester.pump();
    await source.close();
    // Payloads carry the active snapshot plus the open-task list; the flat
    // legacy keys mirror the active session.
    expect(messages.map(activeSessionIdOf), [
      null,
      'session-A',
      'session-B',
      null,
    ]);
    final firstRunning = messages[1]! as Map;
    expect(firstRunning['id'], 'session-A');
    expect(firstRunning['name'], 'Task A');
    expect(firstRunning['start'], start.millisecondsSinceEpoch);
    expect(firstRunning['previous'], 900000);
    expect(firstRunning['isRunning'], isTrue);
    final openTasks = firstRunning['openTasks'] as List;
    expect(openTasks.single, {
      'id': 'A',
      'name': 'Task A',
      'previousMs': 900000,
    });
  });

  testWidgets('dispose cancels the subscription and ignores later events', (
    tester,
  ) async {
    final messages = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      messages.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final source = StreamController<List<TaskSummary>>();
    final sync = LiveActivitySync()..start(source.stream);
    source.add([]);
    await tester.pump();
    expect(messages, hasLength(1));
    expect(activeSessionIdOf(messages.single), isNull);

    // In the fake-async test zone, stream cancellation futures only make
    // progress on pump(); assert the observable behaviour instead of
    // awaiting the dispose future directly.
    unawaited(sync.dispose());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    unawaited(sync.dispose()); // idempotent
    source.add([]);
    await tester.pump();
    expect(messages, hasLength(1));
    unawaited(source.close());
  });

  testWidgets(
    'pending lock-screen stop drains before any stale snapshot is synced',
    (tester) async {
      final syncPayloads = <Object?>[];
      final acknowledged = <String>[];
      var drained = false;
      var fetches = 0;
      final stopAt = start.add(const Duration(minutes: 20));
      PendingLockCommand stopFor(String sessionId) => PendingLockCommand(
        commandId: 'cmd-stop-$sessionId',
        type: PendingLockCommandType.stop,
        timestampUtcMs: stopAt.millisecondsSinceEpoch,
        taskId: 'A',
        sessionId: sessionId,
      );

      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'sync':
            syncPayloads.add(call.arguments);
            return null;
          case 'fetchPendingCommands':
            fetches++;
            // First drain (at start) and the simulated resume below each
            // find the stop waiting in the native queue.
            return [stopFor('session-A').toMap()];
          case 'acknowledgeCommands':
            final args = call.arguments as Map;
            acknowledged.addAll((args['commandIds'] as List).cast<String>());
            return null;
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final source = StreamController<List<TaskSummary>>();
      // The applier flips `drained`; the loader then reports the committed
      // (stopped) state, exactly like the real Drift service would.
      PendingLockCommand? appliedCommand;
      final sync = LiveActivitySync(
        applyLockCommands: (commands) async {
          drained = true;
          appliedCommand = commands.single;
          return LockCommandProcessingResult(applied: commands);
        },
        loadCurrentTasks: () async =>
            drained ? [task('A', running: false)] : [task('A')],
      )..start(source.stream);
      addTearDown(() => tester.binding.removeObserver(sync));

      // Stale database view: still running, because the stop has not been
      // persisted yet. The initial drain must win over this snapshot.
      source.add([task('A')]);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));

      expect(fetches, greaterThanOrEqualTo(1));
      expect(drained, isTrue);
      expect(appliedCommand?.sessionId, 'session-A');
      expect(appliedCommand?.timestampUtcMs, stopAt.millisecondsSinceEpoch);
      expect(acknowledged, contains('cmd-stop-session-A'));
      // No sync ever published the stale running snapshot after the drain;
      // the only payloads describe the stopped state.
      expect(syncPayloads, isNotEmpty);
      expect(syncPayloads.map(activeSessionIdOf), everyElement(isNull));
      final stoppedPayload = syncPayloads.last! as Map;
      expect(stoppedPayload['isRunning'], isFalse);
      expect(stoppedPayload['stopped'], isNotNull);

      // Resume path: another stale running emission followed synchronously
      // by `resumed` must still drain first and never re-publish running.
      final payloadsBeforeResume = syncPayloads.length;
      drained = false;
      source.add([task('A')]);
      sync.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));

      expect(drained, isTrue);
      final resumePayloads = syncPayloads.sublist(payloadsBeforeResume);
      expect(resumePayloads.map(activeSessionIdOf), everyElement(isNull));
      await source.close();
    },
  );
}
