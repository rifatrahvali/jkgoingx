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
  Future<void> _pending = Future.value();

  void start(Stream<List<TaskSummary>> tasks) {
    WidgetsBinding.instance.addObserver(this);
    tasks.listen((items) {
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
    }, onError: (Object error) => debugPrint('Timer stream: $error'));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_loaded && state == AppLifecycleState.resumed) _sync();
  }

  void _sync() {
    final snapshot = _current;
    _pending = _pending.then((_) async {
      try {
        await _channel.invokeMethod<void>('sync', snapshot);
      } on MissingPluginException {
        // ActivityKit isn't available on older iOS versions.
      } on PlatformException catch (error) {
        debugPrint('Live Activity: ${error.message}');
      }
    });
  }
}
