import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../domain/models.dart';

/// Mirrors committed sessions to iOS. ActivityKit renders the clock itself.
class LiveActivitySync with WidgetsBindingObserver {
  static const _channel = MethodChannel('jkgoingx/timer');
  Map<String, Object>? _current;
  bool _loaded = false;
  bool _disposed = false;
  Future<void> _pending = Future.value();
  StreamSubscription<List<TaskSummary>>? _subscription;

  void start(Stream<List<TaskSummary>> tasks) {
    if (_disposed) return;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_subscription?.cancel());
    _subscription = tasks.listen(
      (items) {
        if (_disposed) return;
        final task = items.where((t) => t.isRunning).firstOrNull;
        final session = task?.activeSession;
        final next = task == null || session == null
            ? null
            : <String, Object>{
                'id': session.id,
                'name': task.task.name,
                'start': session.startedAtUtc.millisecondsSinceEpoch,
                'previous': task.completedDuration.inMilliseconds,
              };
        if (_loaded && mapEquals(next, _current)) return;
        _loaded = true;
        _current = next;
        _sync();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Timer stream: $error\n$stackTrace');
      },
    );
  }

  /// Removes the lifecycle observer and cancels the stream subscription.
  /// Safe to call more than once; the instance cannot be restarted afterwards.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    await _subscription?.cancel();
    _subscription = null;
    await _pending;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (_loaded && state == AppLifecycleState.resumed) _sync();
  }

  void _sync() {
    if (_disposed) return;
    final snapshot = _current;
    _pending = _pending
        .then((_) async {
          try {
            await _channel.invokeMethod<void>('sync', snapshot);
          } on MissingPluginException {
            // ActivityKit isn't available on older iOS versions.
          } on PlatformException catch (error) {
            debugPrint('Live Activity: ${error.message}');
          }
        })
        .catchError((Object error, StackTrace stackTrace) {
          // One failed sync must not kill the whole chain: later syncs
          // still have to reach the Live Activity.
          debugPrint('Live Activity sync: $error\n$stackTrace');
        });
  }
}
