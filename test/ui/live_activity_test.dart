import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/ui/live_activity.dart';

void main() {
  testWidgets('Lock screen sync mirrors committed sessions in order', (
    tester,
  ) async {
    const channel = MethodChannel('jkgoingx/timer');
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
    final start = DateTime.utc(2026, 12, 13);
    TaskSummary task(String id) => TaskSummary(
      task: TaskItem(
        id: id,
        name: 'Task $id',
        topicId: null,
        createdAtUtc: start,
        completedAtUtc: null,
      ),
      topic: null,
      completedDuration: const Duration(minutes: 15),
      activeSession: WorkSession(
        id: 'session-$id',
        taskId: id,
        startedAtUtc: start,
        endedAtUtc: null,
      ),
    );
    source
      ..add([])
      ..add([task('A')])
      ..add([task('A')])
      ..add([task('B')])
      ..add([]);
    await tester.pump();
    await source.close();
    expect(messages, [
      null,
      for (final id in ['A', 'B'])
        {
          'id': 'session-$id',
          'name': 'Task $id',
          'start': start.millisecondsSinceEpoch,
          'previous': 900000,
        },
      null,
    ]);
  });

  testWidgets('dispose cancels the subscription and ignores later events', (
    tester,
  ) async {
    const channel = MethodChannel('jkgoingx/timer');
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
    expect(messages, [null]);

    // In the fake-async test zone, stream cancellation futures only make
    // progress on pump(); assert the observable behaviour instead of
    // awaiting the dispose future directly.
    unawaited(sync.dispose());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    unawaited(sync.dispose()); // idempotent
    source.add([]);
    await tester.pump();
    expect(messages, [null]);
    unawaited(source.close());
  });
}
