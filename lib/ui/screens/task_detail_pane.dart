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

enum _TaskMenuAction { rename, changeTopic, complete, reopen, delete }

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
          body: SafeArea(
            child: TaskDetailPane(
              showBackButton: true,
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
    this.showBackButton = false,
  });

  final TimeTrackingService service;
  final Clock clock;
  final String taskId;
  final VoidCallback? onTaskDeleted;
  final bool showBackButton;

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
    final visible =
        state == AppLifecycleState.resumed ||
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
                  return _buildPlaceholder(const CircularProgressIndicator());
                }

                final summary = taskSnapshot.data;
                _latestSummary = summary;
                _syncTicker(summary?.isRunning ?? false);

                if (summary == null) {
                  return _buildPlaceholder(
                    const Padding(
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
                    ]..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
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

  Widget _buildPlaceholder(Widget child) {
    return Stack(
      children: [
        Center(child: child),
        if (widget.showBackButton)
          const PositionedDirectional(start: 20, top: 8, child: BackButton()),
      ],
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

    final active = summary.activeSession;
    final secondary = textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  if (widget.showBackButton)
                    const BackButton()
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        summary.task.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<_TaskMenuAction>(
                    tooltip: 'Görev menüsü',
                    icon: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: CircleBorder(
                          side: BorderSide(
                            width: 1.4,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(1),
                        child: Icon(Icons.more_horiz_rounded, size: 18),
                      ),
                    ),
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
            ),
            Expanded(
              child: ListView(
                key: ValueKey(summary.task.id),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                children: [
                  if (summary.topic case final topic?)
                    Text(
                      topic.name,
                      textAlign: TextAlign.center,
                      style: secondary,
                    ),
                  const SizedBox(height: 32),
                  Text(
                    'Toplam süre',
                    textAlign: TextAlign.center,
                    style: secondary,
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatDuration(totalDuration),
                      style: textTheme.displayMedium?.copyWith(
                        fontSize: 50,
                        fontWeight: FontWeight.w300,
                        color: colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (active != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Sayaç açık · ${formatElapsed(active.durationAt(nowUtc))}',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyLarge?.copyWith(
                        color: colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  Center(
                    child: summary.task.isCompleted
                        ? DecoratedBox(
                            decoration: ShapeDecoration(
                              color: colorScheme.surfaceContainerHigh,
                              shape: const StadiumBorder(),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              child: Text(
                                'Tamamlandı',
                                style: textTheme.labelLarge?.copyWith(
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                          )
                        : TimerActionButton(
                            taskName: summary.task.name,
                            isRunning: summary.isRunning,
                            isBusy: _isMutating,
                            onPressed: () => _handleToggleTimer(summary),
                          ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1, thickness: 0),
                  const SizedBox(height: 22),
                  Semantics(
                    header: true,
                    child: Text(
                      'Çalışma geçmişi',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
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
                      if (session != sessions.last)
                        const Divider(height: 1, thickness: 0),
                    ],
                ],
              ),
            ),
          ],
        ),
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

    final dateAndTime = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(dateLabel, style: textTheme.bodyLarge),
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
    final elapsed = Text(
      durationLabel,
      style: textTheme.titleSmall?.copyWith(
        color: session.isRunning ? colorScheme.primary : colorScheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Semantics(
      button: true,
      hint: 'Oturumu düzenlemek için dokunun',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stack =
                  constraints.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(16) >= 22;
              return Row(
                children: [
                  Expanded(
                    child: stack
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              dateAndTime,
                              const SizedBox(height: 6),
                              elapsed,
                            ],
                          )
                        : dateAndTime,
                  ),
                  if (!stack) ...[const SizedBox(width: 12), elapsed],
                  const SizedBox(width: 10),
                  Icon(
                    Icons.edit_outlined,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
