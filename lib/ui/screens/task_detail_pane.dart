import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/clock.dart';
import '../../domain/duration_formatter.dart';
import '../../domain/models.dart';
import '../../domain/time_tracking_service.dart';
import '../formatters/date_time_formatter.dart';
import '../widgets/task_dialogs.dart';
import '../widgets/task_list_item.dart';

enum _TaskMenuAction {
  rename,
  changeTopic,
  complete,
  reopen,
  delete,
}

/// Standalone page wrapper used when pushing task detail on narrow (< 720px) screens.
class TaskDetailPage extends StatelessWidget {
  const TaskDetailPage({
    super.key,
    required this.service,
    required this.clock,
    required this.taskId,
  });

  final TimeTrackingService service;
  final Clock clock;
  final String taskId;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Görev detayı'),
          ),
          body: SafeArea(
            child: TaskDetailPane(
              service: service,
              clock: clock,
              taskId: taskId,
              onTaskDeleted: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable task detail and session history pane for both narrow pages and wide master-detail.
class TaskDetailPane extends StatefulWidget {
  const TaskDetailPane({
    super.key,
    required this.service,
    required this.clock,
    required this.taskId,
    this.onTaskDeleted,
  });

  final TimeTrackingService service;
  final Clock clock;
  final String taskId;
  final VoidCallback? onTaskDeleted;

  @override
  State<TaskDetailPane> createState() => _TaskDetailPaneState();
}

class _TaskDetailPaneState extends State<TaskDetailPane>
    with WidgetsBindingObserver {
  late Stream<TaskSummary?> _taskStream;
  late Stream<List<WorkSession>> _sessionsStream;
  late Stream<List<Topic>> _topicsStream;
  late Stream<List<TaskSummary>> _allTasksStream;

  Timer? _ticker;
  bool _isVisible = true;
  bool _isMutating = false;

  TaskSummary? _latestSummary;
  List<Topic> _latestTopics = const [];
  List<TaskSummary> _latestAllTasks = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initStreams();
  }

  @override
  void didUpdateWidget(TaskDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service ||
        oldWidget.taskId != widget.taskId) {
      _stopTicker();
      _latestSummary = null;
      _initStreams();
    }
  }

  void _initStreams() {
    _taskStream = widget.service.watchTask(widget.taskId);
    _sessionsStream = widget.service.watchTaskSessions(widget.taskId);
    _topicsStream = widget.service.watchTopics();
    _allTasksStream = widget.service.watchAllTasks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (_isVisible == visible) return;
    _isVisible = visible;
    if (_isVisible) {
      _syncTicker(_latestSummary?.isRunning ?? false);
      if (mounted) {
        setState(() {});
      }
    } else {
      _stopTicker();
    }
  }

  void _syncTicker(bool isRunning) {
    if (isRunning && _isVisible) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTicker();
    super.dispose();
  }

  void _showSnackBar(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  TaskSummary? _findOtherRunningTask() {
    for (final item in _latestAllTasks) {
      if (item.isRunning && item.task.id != widget.taskId) {
        return item;
      }
    }
    return null;
  }

  Future<void> _handleToggleTimer(TaskSummary summary) async {
    if (_isMutating) return;
    setState(() => _isMutating = true);
    try {
      if (summary.isRunning) {
        final result = await widget.service.stopActiveSession();
        if (mounted) {
          _showSnackBar(
            formatAddedAndTotal(
              added: result.addedDuration,
              total: result.newTaskTotal,
            ),
          );
        }
        return;
      }

      final runningOther = _findOtherRunningTask();
      if (runningOther != null) {
        await _promptAndSwitch(runningOther, summary);
        return;
      }

      try {
        await widget.service.startTask(summary.task.id);
      } on TimeTrackingException catch (error) {
        if (error.code == TimeTrackingErrorCode.activeSessionExists &&
            mounted) {
          final currentRunning = _findOtherRunningTask();
          if (currentRunning != null) {
            await _promptAndSwitch(currentRunning, summary);
          } else {
            _showSnackBar(error.message);
          }
        } else if (mounted) {
          _showSnackBar(error.message);
        }
      }
    } on TimeTrackingException catch (error) {
      if (mounted) {
        _showSnackBar(error.message);
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar('İşlem tamamlanamadı. Lütfen tekrar dene.');
      }
    } finally {
      if (mounted) {
        setState(() => _isMutating = false);
      }
    }
  }

  Future<void> _promptAndSwitch(
    TaskSummary activeTask,
    TaskSummary targetTask,
  ) async {
    final confirmed = await showSwitchTaskDialog(
      context: context,
      activeTaskName: activeTask.task.name,
      targetTaskName: targetTask.task.name,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.service.switchActiveTask(targetTask.task.id);
    } on TimeTrackingException catch (error) {
      if (error.code == TimeTrackingErrorCode.noActiveSession) {
        await widget.service.startTask(targetTask.task.id);
      } else if (mounted) {
        _showSnackBar(error.message);
      }
    }
  }

  Future<void> _handleMenuAction(
    _TaskMenuAction action,
    TaskSummary summary,
  ) async {
    switch (action) {
      case _TaskMenuAction.rename:
        await showRenameTaskDialog(
          context: context,
          service: widget.service,
          task: summary.task,
        );
      case _TaskMenuAction.changeTopic:
        await showChangeTopicDialog(
          context: context,
          service: widget.service,
          task: summary.task,
          topics: _latestTopics,
        );
      case _TaskMenuAction.complete:
        if (summary.isRunning) {
          final confirmed = await showCompleteRunningTaskDialog(
            context: context,
            taskName: summary.task.name,
          );
          if (!confirmed || !mounted) return;
        }
        try {
          await widget.service.completeTask(summary.task.id);
        } on TimeTrackingException catch (error) {
          if (mounted) {
            _showSnackBar(error.message);
          }
        }
      case _TaskMenuAction.reopen:
        try {
          await widget.service.reopenTask(summary.task.id);
        } on TimeTrackingException catch (error) {
          if (mounted) {
            _showSnackBar(error.message);
          }
        }
      case _TaskMenuAction.delete:
        final confirmed = await showDeleteTaskDialog(
          context: context,
          taskName: summary.task.name,
          isRunning: summary.isRunning,
        );
        if (!confirmed || !mounted) return;
        try {
          await widget.service.deleteTask(summary.task.id);
          if (mounted) {
            widget.onTaskDeleted?.call();
          }
        } on TimeTrackingException catch (error) {
          if (mounted) {
            _showSnackBar(error.message);
          }
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TaskSummary>>(
      stream: _allTasksStream,
      builder: (context, allTasksSnapshot) {
        if (allTasksSnapshot.hasData) {
          _latestAllTasks = allTasksSnapshot.data!;
        }
        return StreamBuilder<List<Topic>>(
          stream: _topicsStream,
          builder: (context, topicsSnapshot) {
            if (topicsSnapshot.hasData) {
              _latestTopics = topicsSnapshot.data!;
            }
            return StreamBuilder<TaskSummary?>(
              stream: _taskStream,
              builder: (context, taskSnapshot) {
                if (taskSnapshot.connectionState == ConnectionState.waiting &&
                    !taskSnapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final summary = taskSnapshot.data;
                _latestSummary = summary;
                _syncTicker(summary?.isRunning ?? false);

                if (summary == null) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Görev bulunamadı veya silindi.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                return StreamBuilder<List<WorkSession>>(
                  stream: _sessionsStream,
                  builder: (context, sessionsSnapshot) {
                    final sessions = [
                      ...(sessionsSnapshot.data ?? const <WorkSession>[]),
                    ]..sort(
                        (a, b) => b.startedAtUtc.compareTo(a.startedAtUtc),
                      );
                    return _buildDetailBody(
                      context: context,
                      summary: summary,
                      sessions: sessions,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildDetailBody({
    required BuildContext context,
    required TaskSummary summary,
    required List<WorkSession> sessions,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final nowUtc = widget.clock.nowUtc();
    final totalDuration = summary.totalDurationAt(nowUtc);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary.task.name,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _DetailTag(
                            icon: Icons.folder_outlined,
                            label: summary.topic?.name ?? 'Konusuz',
                          ),
                          if (summary.isRunning) const RunningStatusBadge(),
                          if (summary.task.isCompleted)
                            _DetailTag(
                              icon: Icons.check_circle_outline,
                              label: 'Tamamlandı',
                              backgroundColor: colorScheme.tertiaryContainer,
                              foregroundColor: colorScheme.onTertiaryContainer,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<_TaskMenuAction>(
                  tooltip: 'Görev menüsü',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (action) => _handleMenuAction(action, summary),
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: _TaskMenuAction.rename,
                      child: Text('Ad değiştir'),
                    ),
                    const PopupMenuItem(
                      value: _TaskMenuAction.changeTopic,
                      child: Text('Konu değiştir'),
                    ),
                    if (summary.task.isCompleted)
                      const PopupMenuItem(
                        value: _TaskMenuAction.reopen,
                        child: Text('Yeniden aç'),
                      )
                    else
                      const PopupMenuItem(
                        value: _TaskMenuAction.complete,
                        child: Text('Tamamla'),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _TaskMenuAction.delete,
                      child: Text(
                        'Görevi sil',
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: summary.isRunning
                    ? colorScheme.primaryContainer.withValues(alpha: 0.35)
                    : colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: summary.isRunning
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Toplam süre',
                    style: textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatDuration(totalDuration),
                    style: textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: summary.isRunning
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!summary.task.isCompleted)
                    TimerActionButton(
                      taskName: summary.task.name,
                      isRunning: summary.isRunning,
                      isBusy: _isMutating,
                      onPressed: () => _handleToggleTimer(summary),
                    )
                  else
                    Text(
                      'Bu görev tamamlandı. Çalışmaya devam etmek için '
                      'görev menüsünden Yeniden aç seçeneğini kullanabilirsin.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Oturumlar',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            if (sessions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Henüz oturum kaydı yok.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final session in sessions) ...[
                _SessionListItem(
                  key: ValueKey('session_${session.id}'),
                  session: session,
                  nowUtc: nowUtc,
                  onTap: () => showEditSessionDialog(
                    context: context,
                    service: widget.service,
                    clock: widget.clock,
                    session: session,
                  ),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

class _DetailTag extends StatelessWidget {
  const _DetailTag({
    required this.icon,
    required this.label,
    this.backgroundColor,
    this.foregroundColor,
  });

  final IconData icon;
  final String label;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? colorScheme.surfaceContainerHighest;
    final fg = foregroundColor ?? colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionListItem extends StatelessWidget {
  const _SessionListItem({
    super.key,
    required this.session,
    required this.nowUtc,
    required this.onTap,
  });

  final WorkSession session;
  final DateTime nowUtc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dateLabel = formatSessionDateLabel(session, nowUtc);
    final timeRange = formatSessionTimeRange(session);
    final durationLabel = formatDuration(session.durationAt(nowUtc));

    return Card(
      clipBehavior: Clip.antiAlias,
      color: session.isRunning
          ? colorScheme.primaryContainer.withValues(alpha: 0.22)
          : null,
      child: Semantics(
        button: true,
        hint: 'Oturumu düzenlemek için dokunun',
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scaledFont = MediaQuery.textScalerOf(context).scale(16);
                final stack = constraints.maxWidth < 340 || scaledFont >= 22;

                final left = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dateLabel,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      timeRange,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );

                final right = Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (session.isRunning) const RunningStatusBadge(),
                    Text(
                      durationLabel,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: session.isRunning
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                );

                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      left,
                      const SizedBox(height: 8),
                      right,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 12),
                    right,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
