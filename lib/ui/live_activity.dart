import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../domain/lock_screen.dart';
import '../domain/models.dart';

/// Applies lock-screen commands drained from the App Group queue.
typedef LockCommandApplier = Future<LockCommandProcessingResult> Function(
  List<PendingLockCommand> commands,
);

/// Loads the latest committed summaries (used right after a drain so the
/// snapshot synced to iOS already reflects the applied commands).
typedef CurrentTasksLoader = Future<List<TaskSummary>> Function();

/// Mirrors committed sessions to iOS and drains lock-screen commands.
///
/// Ordering guarantee: on iOS, pending lock-screen commands are always
/// drained (and acknowledged) *before* a database-derived snapshot is
/// synced back to the native side. All native interactions run through one
/// serial chain, and a sync job reads the newest known snapshot when it
/// executes, so a stale snapshot can never overwrite a newer lock-screen
/// state. When no [applyLockCommands] is configured (other platforms /
/// legacy tests) the sync behaves exactly as before.
class LiveActivitySync with WidgetsBindingObserver {
  LiveActivitySync({
    this.applyLockCommands,
    this.loadCurrentTasks,
    MethodChannel? channel,
  }) : _channel = channel ?? _defaultChannel;

  static const _defaultChannel = MethodChannel('jkgoingx/timer');

  final MethodChannel _channel;
  final LockCommandApplier? applyLockCommands;
  final CurrentTasksLoader? loadCurrentTasks;

  LockScreenSnapshot? _latestSnapshot;
  Map<String, Object?>? _latestPayload;
  Map<String, Object?>? _lastSentPayload;
  bool _disposed = false;
  bool _drainQueued = false;
  Future<void> _pending = Future<void>.value();
  StreamSubscription<List<TaskSummary>>? _subscription;

  void start(Stream<List<TaskSummary>> tasks) {
    if (_disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler(_handleNativeCall);
    // Drain before subscribing so the very first database snapshot cannot
    // race ahead of lock-screen commands recorded while the app was away.
    if (applyLockCommands != null) {
      _enqueueDrain();
    }
    unawaited(_subscription?.cancel());
    _subscription = tasks.listen(
      (items) {
        if (_disposed) return;
        final snapshot = LockScreenSnapshot.fromTasks(
          items,
          previous: _latestSnapshot,
        );
        _latestSnapshot = snapshot;
        final payload = snapshot.toPayload();
        if (_deepEquals(payload, _latestPayload)) return;
        _latestPayload = payload;
        _enqueueSync();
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
    _channel.setMethodCallHandler(null);
    await _subscription?.cancel();
    _subscription = null;
    await _pending;
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method == 'pendingCommandsChanged') {
      requestPendingCommandDrain();
      return null;
    }
    throw MissingPluginException(
      'No implementation for method ${call.method} on channel ${_channel.name}',
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state != AppLifecycleState.resumed) return;
    // Drain first: queued ahead of any sync this resume triggers.
    if (applyLockCommands != null) {
      _enqueueDrain();
    }
    _enqueueSync(force: true);
  }

  /// Enqueues a queue drain (also used by the native Darwin-notification
  /// bridge). Coalesced while a drain is already queued or running.
  void requestPendingCommandDrain() {
    if (_disposed || applyLockCommands == null) return;
    _enqueueDrain();
    _enqueueSync(force: true);
  }

  void _enqueueDrain() {
    if (_drainQueued || applyLockCommands == null) return;
    _drainQueued = true;
    _enqueueJob(() async {
      try {
        await _drainPendingCommands();
      } finally {
        _drainQueued = false;
      }
    });
  }

  Future<void> _drainPendingCommands() async {
    final apply = applyLockCommands;
    if (apply == null || _disposed) return;
    final List<Object?> rawCommands;
    try {
      rawCommands =
          await _channel.invokeMethod<List<Object?>>('fetchPendingCommands') ??
          const [];
    } on MissingPluginException {
      return;
    } on PlatformException catch (error) {
      debugPrint('Live Activity fetchPendingCommands: ${error.message}');
      return;
    }
    if (rawCommands.isEmpty || _disposed) return;

    final commands = <PendingLockCommand>[];
    final malformedIds = <String>[];
    for (final raw in rawCommands) {
      final parsed = PendingLockCommand.tryParse(raw);
      if (parsed != null) {
        commands.add(parsed);
      } else {
        final id = PendingLockCommand.rawCommandId(raw);
        if (id != null) malformedIds.add(id);
      }
    }

    LockCommandProcessingResult result;
    try {
      result = await apply(commands);
    } catch (error, stackTrace) {
      // Keep commands queued for the next resume rather than acking them.
      debugPrint('Live Activity apply lock commands: $error\n$stackTrace');
      return;
    }
    if (_disposed) return;

    final acknowledgeable = <String>{
      ...result.acknowledgeableCommandIds,
      ...malformedIds,
    };
    if (acknowledgeable.isNotEmpty) {
      try {
        await _channel.invokeMethod<void>('acknowledgeCommands', {
          'commandIds': acknowledgeable.toList(),
        });
      } on MissingPluginException {
        // Older native side without a queue: nothing to acknowledge.
      } on PlatformException catch (error) {
        debugPrint('Live Activity acknowledgeCommands: ${error.message}');
      }
    }
    if (_disposed) return;

    // Refresh the known snapshot from committed state so the sync that
    // follows this drain job sends post-drain state, never the stale
    // pre-drain snapshot.
    final loader = loadCurrentTasks;
    if (loader != null) {
      try {
        final tasks = await loader();
        if (_disposed) return;
        final snapshot = LockScreenSnapshot.fromTasks(
          tasks,
          previous: _latestSnapshot,
        );
        _latestSnapshot = snapshot;
        _latestPayload = snapshot.toPayload();
      } catch (error, stackTrace) {
        debugPrint('Live Activity reload after drain: $error\n$stackTrace');
      }
    }
  }

  void _enqueueSync({bool force = false}) {
    _enqueueJob(() async {
      if (_disposed) return;
      final payload = _latestPayload;
      if (payload == null) return;
      if (!force && _deepEquals(payload, _lastSentPayload)) return;
      _lastSentPayload = payload;
      try {
        await _channel.invokeMethod<void>('sync', payload);
      } on MissingPluginException {
        // ActivityKit isn't available on older iOS versions.
      } on PlatformException catch (error) {
        debugPrint('Live Activity: ${error.message}');
      }
    });
  }

  void _enqueueJob(Future<void> Function() job) {
    if (_disposed) return;
    _pending = _pending.then((_) => job()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      // One failed job must not kill the whole chain: later syncs and
      // drains still have to reach the native side.
      debugPrint('Live Activity job: $error\n$stackTrace');
    });
  }

  static bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}
