import 'package:material_ui/material_ui.dart';

import '../domain/duration_formatter.dart';
import '../domain/models.dart';
import '../domain/time_tracking_service.dart';
import 'widgets/task_dialogs.dart';

/// Shared busy-state coordinator for timer mutations.
///
/// Home (list) and the detail pane can be mounted at the same time on wide
/// screens. Using one coordinator for both prevents the cross-panel double
/// tap that used to produce spurious error snackbars and switch dialogs.
class TimerMutationCoordinator extends ChangeNotifier {
  bool _isMutating = false;

  bool get isMutating => _isMutating;

  /// Claims the mutation slot. Returns false when another mutation (from
  /// either panel) is already running.
  bool tryBegin() {
    if (_isMutating) return false;
    _isMutating = true;
    notifyListeners();
    return true;
  }

  void end() {
    if (!_isMutating) return;
    _isMutating = false;
    notifyListeners();
  }
}

/// Fresh running-task lookup. Deliberately queries the service instead of
/// trusting a possibly stale stream snapshot captured by a widget.
Future<TaskSummary?> _findRunningTask(TimeTrackingService service) async {
  final tasks = await service.watchAllTasks().first;
  for (final summary in tasks) {
    if (summary.isRunning) return summary;
  }
  return null;
}

Future<StopSessionResult?> _stopWithLongConfirmation({
  required BuildContext context,
  required TimeTrackingService service,
  required bool Function() isMounted,
  required void Function(String message) showSnackBar,
}) async {
  try {
    return await service.stopActiveSession();
  } on TimeTrackingException catch (error) {
    if (error.code != TimeTrackingErrorCode.longSessionRequiresConfirmation) {
      rethrow;
    }
    if (!isMounted() || !context.mounted) return null;
    final confirmed = await showLongSessionConfirmationDialog(context: context);
    if (!confirmed || !isMounted()) return null;
    return service.stopActiveSession(confirmLongSession: true);
  }
}

/// The single toggle flow used by both the home list and the detail pane:
/// stop when running, otherwise start — asking before switching away from
/// another running task, and confirming sessions longer than 24 hours.
Future<void> toggleTaskTimer({
  required BuildContext context,
  required TimeTrackingService service,
  required TimerMutationCoordinator coordinator,
  required TaskSummary target,
  required bool Function() isMounted,
  required void Function(String message) showSnackBar,
  TaskSummary? snapshotRunningTask,
}) async {
  if (!coordinator.tryBegin()) return;
  try {
    if (target.isRunning) {
      // Never stop a session a snapshot attributes to another task (global
      // stop would otherwise stop the wrong session). The caller's snapshot
      // is authoritative for the happy path; only an inconsistent snapshot
      // falls back to a fresh query.
      final knownActive = snapshotRunningTask;
      if (knownActive != null && knownActive.task.id != target.task.id) {
        showSnackBar('Başka bir görev çalışıyor. Önce o görevi durdurun.');
        return;
      }
      if (knownActive == null) {
        final freshActive = await _findRunningTask(service);
        if (freshActive != null && freshActive.task.id != target.task.id) {
          showSnackBar('Başka bir görev çalışıyor. Önce o görevi durdurun.');
          return;
        }
        if (!context.mounted) return;
      }
      final result = await _stopWithLongConfirmation(
        context: context,
        service: service,
        isMounted: isMounted,
        showSnackBar: showSnackBar,
      );
      if (result != null && isMounted()) {
        showSnackBar(
          formatAddedAndTotal(
            added: result.addedDuration,
            total: result.newTaskTotal,
          ),
        );
      }
      return;
    }

    // Fast path: start first. Only when the service reports another running
    // session do we query a fresh snapshot to offer the switch — this keeps
    // the happy path to a single write and avoids acting on stale lists.
    try {
      await service.startTask(target.task.id);
    } on TimeTrackingException catch (error) {
      if (error.code == TimeTrackingErrorCode.activeSessionExists &&
          isMounted()) {
        final currentActive = await _findRunningTask(service);
        if (currentActive != null && currentActive.task.id != target.task.id) {
          if (!context.mounted) return;
          await _promptAndSwitch(
            context: context,
            service: service,
            activeTask: currentActive,
            targetTask: target,
            isMounted: isMounted,
            showSnackBar: showSnackBar,
          );
        } else {
          showSnackBar(error.message);
        }
      } else if (isMounted()) {
        showSnackBar(error.message);
      }
    }
  } on TimeTrackingException catch (error) {
    if (isMounted()) showSnackBar(error.message);
  } catch (_) {
    if (isMounted()) {
      showSnackBar('İşlem tamamlanamadı. Lütfen tekrar dene.');
    }
  } finally {
    coordinator.end();
  }
}

Future<void> _promptAndSwitch({
  required BuildContext context,
  required TimeTrackingService service,
  required TaskSummary activeTask,
  required TaskSummary targetTask,
  required bool Function() isMounted,
  required void Function(String message) showSnackBar,
}) async {
  final confirmed = await showSwitchTaskDialog(
    context: context,
    activeTaskName: activeTask.task.name,
    targetTaskName: targetTask.task.name,
  );
  if (!confirmed || !isMounted()) return;
  try {
    final result = await service.switchActiveTask(targetTask.task.id);
    if (isMounted()) {
      showSnackBar(
        formatAddedAndTotal(
          added: result.stopped.addedDuration,
          total: result.stopped.newTaskTotal,
        ),
      );
    }
  } on TimeTrackingException catch (error) {
    if (error.code == TimeTrackingErrorCode.noActiveSession) {
      try {
        await service.startTask(targetTask.task.id);
      } on TimeTrackingException catch (startError) {
        if (isMounted()) showSnackBar(startError.message);
      }
    } else if (error.code ==
        TimeTrackingErrorCode.longSessionRequiresConfirmation) {
      if (!isMounted() || !context.mounted) return;
      final longConfirmed = await showLongSessionConfirmationDialog(
        context: context,
      );
      if (!longConfirmed || !isMounted()) return;
      try {
        final result = await service.switchActiveTask(
          targetTask.task.id,
          confirmLongSession: true,
        );
        if (isMounted()) {
          showSnackBar(
            formatAddedAndTotal(
              added: result.stopped.addedDuration,
              total: result.stopped.newTaskTotal,
            ),
          );
        }
      } on TimeTrackingException catch (retryError) {
        if (isMounted()) showSnackBar(retryError.message);
      }
    } else if (isMounted()) {
      showSnackBar(error.message);
    }
  }
}
