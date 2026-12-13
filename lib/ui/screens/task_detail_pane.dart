import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/clock.dart';
import '../../domain/duration_formatter.dart';
import '../../domain/models.dart';
import '../../domain/time_tracking_service.dart';
import '../formatters/date_time_formatter.dart';
import '../timer_toggle.dart';
import '../widgets/async_state_views.dart';
import '../widgets/task_dialogs.dart';
import '../widgets/task_list_item.dart';

enum _TaskMenuAction { rename, changeTopic, complete, reopen, delete }

/// Standalone page wrapper used when pushing task detail on narrow (< 720px) screens.
class TaskDetailPage extends StatefulWidget {
  const TaskDetailPage({
    super.key,
    required this.service,
    required this.clock,
    required this.taskId,
    this.timerCoordinator,
    this.onTaskCompleted,
    this.onTaskReopened,
  });

  final TimeTrackingService service;
  final Clock clock;
  final String taskId;
  final TimerMutationCoordinator? timerCoordinator;
  final VoidCallback? onTaskCompleted;
  final VoidCallback? onTaskReopened;

  @override
  State<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends State<TaskDetailPage> {
  bool _widePopScheduled = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // The pushed page was opened narrow; if the window grows past the
        // breakpoint, hand over to Home's master-detail layout (selection
        // is already stored there) instead of trapping a full page.
        if (constraints.maxWidth >= 720 && !_widePopScheduled) {
          _widePopScheduled = true;
          final navigator = Navigator.of(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (navigator.canPop()) navigator.pop();
          });
          return const SizedBox.shrink();
        }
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
                  service: widget.service,
                  clock: widget.clock,
                  taskId: widget.taskId,
                  timerCoordinator: widget.timerCoordinator,
                  onTaskCompleted: widget.onTaskCompleted,
                  onTaskReopened: widget.onTaskReopened,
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
      },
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
    this.onTaskCompleted,
    this.onTaskReopened,
    this.timerCoordinator,
    this.showBackButton = false,
    this.enableTicker = true,
  });

  final TimeTrackingService service;
  final Clock clock;
  final String taskId;
  final VoidCallback? onTaskDeleted;
  final VoidCallback? onTaskCompleted;
  final VoidCallback? onTaskReopened;
  final TimerMutationCoordinator? timerCoordinator;
  final bool showBackButton;

  /// Whether the pane runs its own 1-second rebuild ticker. Disabled when
  /// embedded in Home's wide layout, whose ticker already rebuilds the pane.
  final bool enableTicker;

  @override
  State<TaskDetailPane> createState() => _TaskDetailPaneState();
}

class _TaskDetailPaneState extends State<TaskDetailPane>
    with WidgetsBindingObserver {
  late Stream<TaskSummary?> _taskStream;
  late Stream<List<WorkSession>> _sessionsStream;
  late Stream<List<Topic>> _topicsStream;

  Timer? _ticker;
  bool _isVisible = true;

  late TimerMutationCoordinator _timerCoordinator;
  late bool _ownsTimerCoordinator;

  TaskSummary? _latestSummary;
  List<Topic> _latestTopics = const [];
  List<WorkSession> _latestSessions = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsTimerCoordinator = widget.timerCoordinator == null;
    _timerCoordinator = widget.timerCoordinator ?? TimerMutationCoordinator();
    _timerCoordinator.addListener(_onTimerCoordinatorChanged);
    _initStreams();
  }

  void _onTimerCoordinatorChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(TaskDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timerCoordinator != widget.timerCoordinator) {
      _timerCoordinator.removeListener(_onTimerCoordinatorChanged);
      if (_ownsTimerCoordinator) _timerCoordinator.dispose();
      _ownsTimerCoordinator = widget.timerCoordinator == null;
      _timerCoordinator = widget.timerCoordinator ?? TimerMutationCoordinator();
      _timerCoordinator.addListener(_onTimerCoordinatorChanged);
    }
    if (oldWidget.service != widget.service ||
        oldWidget.taskId != widget.taskId) {
      _stopTicker();
      _latestSummary = null;
      _latestSessions = const [];
      _initStreams();
    }
  }

  void _initStreams() {
    _taskStream = widget.service.watchTask(widget.taskId);
    _sessionsStream = widget.service.watchTaskSessions(widget.taskId);
    _topicsStream = widget.service.watchTopics();
    // Deliberately no watchAllTasks subscription here: the toggle flow
    // queries a fresh snapshot on demand, and Home already owns that stream
    // in wide layouts.
  }

  void _retryTaskStream() =>
      setState(() => _taskStream = widget.service.watchTask(widget.taskId));

  void _retrySessionsStream() => setState(
    () => _sessionsStream = widget.service.watchTaskSessions(widget.taskId),
  );

  void _retryTopicsStream() =>
      setState(() => _topicsStream = widget.service.watchTopics());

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
    if (isRunning && _isVisible && widget.enableTicker) {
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
    _timerCoordinator.removeListener(_onTimerCoordinatorChanged);
    if (_ownsTimerCoordinator) _timerCoordinator.dispose();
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

  Future<void> _handleToggleTimer(TaskSummary summary) {
    return toggleTaskTimer(
      context: context,
      service: widget.service,
      coordinator: _timerCoordinator,
      target: summary,
      isMounted: () => mounted,
      showSnackBar: _showSnackBar,
      snapshotRunningTask: summary.isRunning ? summary : null,
    );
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
        if (!_timerCoordinator.tryBegin()) return;
        try {
          CompleteTaskResult result;
          try {
            result = await widget.service.completeTask(summary.task.id);
          } on TimeTrackingException catch (error) {
            if (error.code !=
                TimeTrackingErrorCode.longSessionRequiresConfirmation) {
              rethrow;
            }
            if (!mounted) return;
            final longConfirmed = await showLongSessionConfirmationDialog(
              context: context,
            );
            if (!longConfirmed || !mounted) return;
            result = await widget.service.completeTask(
              summary.task.id,
              confirmLongSession: true,
            );
          }
          if (mounted) {
            final stopped = result.stopped;
            _showSnackBar(
              stopped == null
                  ? 'Görev tamamlandı.'
                  : formatAddedAndTotal(
                      added: stopped.addedDuration,
                      total: stopped.newTaskTotal,
                    ),
            );
            widget.onTaskCompleted?.call();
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
          _timerCoordinator.end();
        }
      case _TaskMenuAction.reopen:
        if (!_timerCoordinator.tryBegin()) return;
        try {
          await widget.service.reopenTask(summary.task.id);
          if (mounted) widget.onTaskReopened?.call();
        } on TimeTrackingException catch (error) {
          if (mounted) {
            _showSnackBar(error.message);
          }
        } catch (_) {
          if (mounted) {
            _showSnackBar('İşlem tamamlanamadı. Lütfen tekrar dene.');
          }
        } finally {
          _timerCoordinator.end();
        }
      case _TaskMenuAction.delete:
        final confirmed = await showDeleteTaskDialog(
          context: context,
          taskName: summary.task.name,
          isRunning: summary.isRunning,
        );
        if (!confirmed || !mounted) return;
        if (!_timerCoordinator.tryBegin()) return;
        try {
          await widget.service.deleteTask(summary.task.id);
          if (mounted) {
            widget.onTaskDeleted?.call();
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
          _timerCoordinator.end();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Topic>>(
      stream: _topicsStream,
      builder: (context, topicsSnapshot) {
        if (topicsSnapshot.hasData) {
          _latestTopics = topicsSnapshot.data!;
        }
        final taskContent = StreamBuilder<TaskSummary?>(
          stream: _taskStream,
          builder: (context, taskSnapshot) {
            if (taskSnapshot.connectionState == ConnectionState.waiting &&
                !taskSnapshot.hasData &&
                _latestSummary == null) {
              return _buildPlaceholder(const CircularProgressIndicator());
            }

            if (taskSnapshot.hasData) {
              _latestSummary = taskSnapshot.data;
            }
            // A stream error is not the same as "task deleted": keep the
            // last valid summary visible under a retry banner, and show
            // a full error with retry when nothing was ever loaded.
            final summary = taskSnapshot.hasError
                ? _latestSummary
                : taskSnapshot.data;
            _syncTicker(summary?.isRunning ?? false);

            if (taskSnapshot.hasError && summary == null) {
              return _buildPlaceholder(
                StreamErrorView(
                  message: 'Görev yüklenirken bir hata oluştu.',
                  onRetry: _retryTaskStream,
                ),
              );
            }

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
                if (sessionsSnapshot.hasData) {
                  _latestSessions = [...sessionsSnapshot.data!]
                    ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
                }
                final sessions = _latestSessions;
                final body = _buildDetailBody(
                  context: context,
                  summary: summary,
                  sessions: sessions,
                  sessionsLoadError: sessionsSnapshot.hasError,
                );
                final banners = <Widget>[];
                if (taskSnapshot.hasError) {
                  banners.add(
                    StreamErrorBanner(
                      message: 'Görev güncellenemedi. Son durum gösteriliyor.',
                      onRetry: _retryTaskStream,
                    ),
                  );
                }
                if (sessionsSnapshot.hasError) {
                  banners.add(
                    StreamErrorBanner(
                      message: 'Oturum geçmişi güncellenemedi. Son durum gösteriliyor.',
                      onRetry: _retrySessionsStream,
                    ),
                  );
                }
                if (banners.isEmpty) return body;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...banners,
                    Expanded(child: body),
                  ],
                );
              },
            );
          },
        );
        if (!topicsSnapshot.hasError) return taskContent;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StreamErrorBanner(
              message: 'Konular güncellenemedi. Son durum gösteriliyor.',
              onRetry: _retryTopicsStream,
            ),
            Expanded(child: taskContent),
          ],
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
    bool sessionsLoadError = false,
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
              child: CustomScrollView(
                key: ValueKey(summary.task.id),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        children: [
                          if (summary.topic case final topic?)
                            Text(
                              topic.name,
                              textAlign: TextAlign.center,
                              style: secondary,
                            ),
                          if (summary.hasInvalidSessions) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      size: 20,
                                      color: colorScheme.onErrorContainer,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Bazı oturum kayıtları tutarsız görünüyor '
                                        '(ör. bitiş başlangıçtan önce veya gelecekte). '
                                        'Saatini kontrol edip oturumları düzenleyebilirsin.',
                                        style: TextStyle(
                                          color: colorScheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 32),
                          Text(
                            'Toplam süre',
                            textAlign: TextAlign.center,
                            style: secondary,
                          ),
                          const SizedBox(height: 8),
                          // No FittedBox shrink: at large text scales the total
                          // wraps onto multiple lines instead of being scaled down.
                          Text(
                            formatDuration(totalDuration),
                            textAlign: TextAlign.center,
                            style: textTheme.displayMedium?.copyWith(
                              fontSize: 50,
                              fontWeight: FontWeight.w300,
                              color: colorScheme.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (active != null) ...[
                            const SizedBox(height: 8),
                            if (nowUtc.isBefore(active.startedAtUtc))
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Sayaç açık · Cihaz saati geri alınmış olabilir; '
                                  'süre şu an ilerlemiyor görünüyor.',
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyLarge?.copyWith(
                                    color: colorScheme.error,
                                  ),
                                ),
                              )
                            else
                              Text(
                                'Sayaç açık · ${formatElapsed(active.durationAt(nowUtc))}',
                                textAlign: TextAlign.center,
                                style: textTheme.bodyLarge?.copyWith(
                                  color: colorScheme.primary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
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
                                    isBusy: _timerCoordinator.isMutating,
                                    onPressed: () =>
                                        _handleToggleTimer(summary),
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
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                    sliver: sessions.isEmpty
                        ? SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                sessionsLoadError
                                    ? 'Oturum geçmişi yüklenemedi.'
                                    : 'Henüz oturum kaydı yok.',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : SliverList.builder(
                            itemCount: sessions.length,
                            itemBuilder: (context, index) {
                              final session = sessions[index];
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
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
                                  if (index < sessions.length - 1)
                                    const Divider(height: 1, thickness: 0),
                                ],
                              );
                            },
                          ),
                  ),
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
      hint: 'Oturumu düzenlemek için seçin',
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
