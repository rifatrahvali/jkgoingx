import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/clock.dart';
import '../../domain/duration_formatter.dart';
import '../../domain/models.dart';
import '../../domain/time_tracking_service.dart';
import '../timer_toggle.dart';
import '../widgets/async_state_views.dart';
import '../widgets/task_dialogs.dart';
import '../widgets/task_list_item.dart';
import 'task_detail_pane.dart';

const double _kWideLayoutBreakpoint = 720.0;

enum _HomeTab { active, completed }

/// Primary screen adapting between single-column mobile and wide master-detail layouts.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service, required this.clock});

  final TimeTrackingService service;
  final Clock clock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late Stream<List<TaskSummary>> _tasksStream;
  late Stream<List<Topic>> _topicsStream;

  Timer? _ticker;
  bool _isAppVisible = true;
  bool _isRouteCurrent = true;
  bool _anyRunning = false;
  final TimerMutationCoordinator _timerCoordinator = TimerMutationCoordinator();
  final FocusNode _detailFocusNode = FocusNode();

  _HomeTab _selectedTab = _HomeTab.active;
  String? _selectedTaskId;

  List<TaskSummary> _latestTasks = const [];
  List<Topic> _latestTopics = const [];
  bool _hasLoadedTasks = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timerCoordinator.addListener(_onTimerCoordinatorChanged);
    _initStreams();
  }

  void _onTimerCoordinatorChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _stopTicker();
      _initStreams();
    }
  }

  void _initStreams() {
    _tasksStream = widget.service.watchAllTasks();
    _topicsStream = widget.service.watchTopics();
  }

  void _retryTasksStream() {
    setState(() {
      _tasksStream = widget.service.watchAllTasks();
    });
  }

  void _retryTopicsStream() {
    setState(() {
      _topicsStream = widget.service.watchTopics();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (_isAppVisible == visible) return;
    _isAppVisible = visible;
    _syncTicker();
    if (_isAppVisible && mounted) {
      setState(() {});
    }
  }

  void _syncTicker() {
    final shouldTick = _anyRunning && _isAppVisible && _isRouteCurrent;
    if (shouldTick) {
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
    _timerCoordinator.dispose();
    _detailFocusNode.dispose();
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

  Future<void> _openCreateTaskDialog({bool? isWide}) async {
    final task = await showCreateTaskDialog(
      context: context,
      service: widget.service,
      topics: _latestTopics,
      isFirstTask: _latestTasks.isEmpty,
      isWide: isWide,
    );
    if (mounted && task != null && _selectedTab == _HomeTab.completed) {
      setState(() {
        _selectedTab = _HomeTab.active;
        _selectedTaskId = null;
      });
    }
  }

  Future<void> _renameTopic(Topic topic) async {
    await showRenameTopicDialog(
      context: context,
      service: widget.service,
      topic: topic,
    );
  }

  Future<void> _deleteTopic(Topic topic) async {
    final confirmed = await showDeleteTopicDialog(
      context: context,
      topicName: topic.name,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.service.deleteTopic(topic.id);
    } on TimeTrackingException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) {
        _showSnackBar('Konu silinemedi. Lütfen tekrar dene.');
      }
    }
  }

  Future<void> _handleToggleTimer(TaskSummary target) {
    TaskSummary? snapshotRunning;
    for (final summary in _latestTasks) {
      if (summary.isRunning) {
        snapshotRunning = summary;
        break;
      }
    }
    return toggleTaskTimer(
      context: context,
      service: widget.service,
      coordinator: _timerCoordinator,
      target: target,
      isMounted: () => mounted,
      showSnackBar: _showSnackBar,
      snapshotRunningTask: snapshotRunning,
    );
  }

  Future<void> _openTaskDetail(TaskSummary summary, bool isWide) async {
    setState(() => _selectedTaskId = summary.task.id);
    if (isWide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _detailFocusNode.requestFocus();
      });
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TaskDetailPage(
          service: widget.service,
          clock: widget.clock,
          taskId: summary.task.id,
          timerCoordinator: _timerCoordinator,
          onTaskCompleted: _handleDetailTaskCompleted,
          onTaskReopened: _handleDetailTaskReopened,
        ),
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  void _handleDetailTaskCompleted() {
    if (!mounted) return;
    setState(() => _selectedTab = _HomeTab.completed);
  }

  void _handleDetailTaskReopened() {
    if (!mounted) return;
    setState(() => _selectedTab = _HomeTab.active);
  }

  List<_TaskGroup> _buildActiveGroups({
    required List<TaskSummary> allTasks,
    required List<Topic> topics,
    required DateTime nowUtc,
  }) {
    final activeTasks = allTasks
        .where((summary) => !summary.task.isCompleted)
        .toList();
    if (activeTasks.isEmpty) {
      return const [];
    }

    final topicById = <String, Topic>{
      for (final topic in topics) topic.id: topic,
    };
    for (final summary in allTasks) {
      final topic = summary.topic;
      if (topic != null) {
        topicById.putIfAbsent(topic.id, () => topic);
      }
    }

    final orderedTopics = topicById.values.toList()
      ..sort((a, b) => a.createdAtUtc.compareTo(b.createdAtUtc));

    final groups = <_TaskGroup>[];
    for (final topic in orderedTopics) {
      final groupTasks = activeTasks
          .where((summary) => summary.task.topicId == topic.id)
          .toList();
      if (groupTasks.isEmpty) continue;

      final totalDuration = allTasks
          .where((summary) => summary.task.topicId == topic.id)
          .fold(Duration.zero, (sum, s) => sum + s.totalDurationAt(nowUtc));

      groups.add(
        _TaskGroup(
          id: topic.id,
          title: topic.name,
          totalDuration: totalDuration,
          tasks: groupTasks,
          topic: topic,
        ),
      );
    }

    // Tasks whose topicId points at a missing topic (corrupt/foreign
    // writes) fall back to the unassigned group instead of disappearing.
    bool isUnassigned(TaskSummary summary) =>
        summary.task.topicId == null ||
        !topicById.containsKey(summary.task.topicId);
    final unassignedTasks = activeTasks.where(isUnassigned).toList();
    if (unassignedTasks.isNotEmpty) {
      final unassignedTotal = allTasks
          .where(isUnassigned)
          .fold(Duration.zero, (sum, s) => sum + s.totalDurationAt(nowUtc));
      groups.add(
        _TaskGroup(
          id: '_unassigned',
          title: 'Diğer görevler',
          totalDuration: unassignedTotal,
          tasks: unassignedTasks,
        ),
      );
    }

    return groups;
  }

  @override
  Widget build(BuildContext context) {
    _isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;

    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<Topic>>(
          stream: _topicsStream,
          builder: (context, topicsSnapshot) {
            if (topicsSnapshot.hasData) {
              _latestTopics = topicsSnapshot.data!;
            }
            final tasksContent = StreamBuilder<List<TaskSummary>>(
              stream: _tasksStream,
              builder: (context, tasksSnapshot) {
                if (tasksSnapshot.connectionState == ConnectionState.waiting &&
                    !tasksSnapshot.hasData &&
                    !_hasLoadedTasks) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (tasksSnapshot.hasData) {
                  _hasLoadedTasks = true;
                  _latestTasks = tasksSnapshot.data!;
                  _anyRunning = _latestTasks.any(
                    (summary) => summary.isRunning,
                  );
                  _syncTicker();
                }

                // Before the first successful load an error is a full-area
                // state with retry; afterwards keep showing the last valid
                // list under a retry banner instead of pretending it is empty.
                if (tasksSnapshot.hasError && !_hasLoadedTasks) {
                  return StreamErrorView(
                    message: 'Görevler yüklenirken bir hata oluştu.',
                    onRetry: _retryTasksStream,
                  );
                }

                final allTasks = tasksSnapshot.data ?? _latestTasks;

                TaskSummary? selectedSummary;
                for (final summary in allTasks) {
                  if (summary.task.id == _selectedTaskId) {
                    selectedSummary = summary;
                    break;
                  }
                }
                // A task completed/reopened under another tab must not leave
                // an orphaned detail pane: only show the selection when it
                // belongs to the visible tab.
                final selectedVisible =
                    selectedSummary != null &&
                    (_selectedTab == _HomeTab.completed) ==
                        selectedSummary.task.isCompleted;
                final effectiveSelectedId = selectedVisible
                    ? _selectedTaskId
                    : null;

                final content = LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide =
                        constraints.maxWidth >= _kWideLayoutBreakpoint;

                    final listPane = _buildListPane(
                      context: context,
                      allTasks: allTasks,
                      topics: _latestTopics,
                      isWide: isWide,
                      selectedTaskId: effectiveSelectedId,
                    );

                    if (!isWide) {
                      return listPane;
                    }

                    final leftWidth = (constraints.maxWidth * 0.42).clamp(
                      320.0,
                      440.0,
                    );

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: leftWidth, child: listPane),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: effectiveSelectedId != null
                              ? CallbackShortcuts(
                                  bindings: {
                                    const SingleActivator(
                                      LogicalKeyboardKey.escape,
                                    ): () {
                                      if (mounted) {
                                        setState(() => _selectedTaskId = null);
                                      }
                                    },
                                  },
                                  child: Focus(
                                    focusNode: _detailFocusNode,
                                    child: TaskDetailPane(
                                      key: ValueKey(
                                        'detail_$effectiveSelectedId',
                                      ),
                                      service: widget.service,
                                      clock: widget.clock,
                                      taskId: effectiveSelectedId,
                                      timerCoordinator: _timerCoordinator,
                                      enableTicker: false,
                                      onTaskCompleted:
                                          _handleDetailTaskCompleted,
                                      onTaskReopened: _handleDetailTaskReopened,
                                      onTaskDeleted: () {
                                        if (mounted) {
                                          setState(
                                            () => _selectedTaskId = null,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                )
                              : _EmptyDetailPlaceholder(
                                  selectedTab: _selectedTab,
                                ),
                        ),
                      ],
                    );
                  },
                );
                if (!tasksSnapshot.hasError) return content;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StreamErrorBanner(
                      message:
                          'Görevler güncellenemedi. Son durum gösteriliyor.',
                      onRetry: _retryTasksStream,
                    ),
                    Expanded(child: content),
                  ],
                );
              },
            );
            if (!topicsSnapshot.hasError) return tasksContent;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StreamErrorBanner(
                  message: 'Konular güncellenemedi. Son durum gösteriliyor.',
                  onRetry: _retryTopicsStream,
                ),
                Expanded(child: tasksContent),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildListPane({
    required BuildContext context,
    required List<TaskSummary> allTasks,
    required List<Topic> topics,
    required bool isWide,
    required String? selectedTaskId,
  }) {
    final nowUtc = widget.clock.nowUtc();
    final activeTasks = allTasks
        .where((summary) => !summary.task.isCompleted)
        .toList();
    final completedTasks =
        allTasks.where((summary) => summary.task.isCompleted).toList()
          ..sort((a, b) {
            final bTime = b.task.completedAtUtc ?? b.task.createdAtUtc;
            final aTime = a.task.completedAtUtc ?? a.task.createdAtUtc;
            return bTime.compareTo(aTime);
          });

    final toolbar = _TaskToolbar(
      selectedTab: _selectedTab,
      onAdd: () => _openCreateTaskDialog(isWide: isWide),
      onSelect: (tab) {
        if (tab == _selectedTab) return;
        setState(() {
          _selectedTab = tab;
          final visible = tab == _HomeTab.active ? activeTasks : completedTasks;
          if (!visible.any((item) => item.task.id == _selectedTaskId)) {
            _selectedTaskId = null;
          }
        });
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide) toolbar,
        Expanded(
          child: _selectedTab == _HomeTab.active
              ? _buildActiveTabBody(
                  context: context,
                  allTasks: allTasks,
                  activeTasks: activeTasks,
                  topics: topics,
                  nowUtc: nowUtc,
                  isWide: isWide,
                  selectedTaskId: selectedTaskId,
                )
              : _buildCompletedTabBody(
                  context: context,
                  completedTasks: completedTasks,
                  nowUtc: nowUtc,
                  isWide: isWide,
                  selectedTaskId: selectedTaskId,
                ),
        ),
        if (!isWide) toolbar,
      ],
    );
  }

  Widget _buildActiveTabBody({
    required BuildContext context,
    required List<TaskSummary> allTasks,
    required List<TaskSummary> activeTasks,
    required List<Topic> topics,
    required DateTime nowUtc,
    required bool isWide,
    required String? selectedTaskId,
  }) {
    if (activeTasks.isEmpty) {
      final hasAnyTasks = allTasks.isNotEmpty;
      return _EmptyStateView(
        icon: Icons.hourglass_empty_rounded,
        title: 'Neye vakit ayırıyorsun?',
        subtitle: hasAnyTasks
            ? 'Etkin görevin yok. Yeni bir görev ekleyebilir veya '
                  'Biten sekmesine bakabilirsin.'
            : 'Bir görev ekle, çalışırken sayacı başlat. '
                  'Biriken süreni her dönüşte gör.',
        actionLabel: hasAnyTasks ? 'Görev ekle' : 'İlk görevini ekle',
        onAction: () => _openCreateTaskDialog(isWide: isWide),
      );
    }

    final groups = _buildActiveGroups(
      allTasks: allTasks,
      topics: topics,
      nowUtc: nowUtc,
    );

    // Flatten groups into builder items so long histories build lazily.
    final items = <(String, Object?)>[];
    for (var i = 0; i < groups.length; i++) {
      if (i > 0) items.add(('spacer', null));
      if (groups.length > 1 || groups[i].id != '_unassigned') {
        items.add(('header', groups[i]));
      }
      for (final summary in groups[i].tasks) {
        items.add(('task', (summary, summary == groups[i].tasks.first)));
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final (kind, payload) = items[index];
        switch (kind) {
          case 'spacer':
            return const SizedBox(height: 20);
          case 'header':
            final group = payload as _TaskGroup;
            return _TopicGroupHeader(
              key: ValueKey('group_${group.id}'),
              title: group.title,
              totalDuration: group.totalDuration,
              topic: group.topic,
              onRenameTopic: group.topic == null
                  ? null
                  : () => _renameTopic(group.topic!),
              onDeleteTopic: group.topic == null
                  ? null
                  : () => _deleteTopic(group.topic!),
            );
          default:
            final (summary, isFirst) = payload as (TaskSummary, bool);
            return Column(
              key: ValueKey('taskwrap_${summary.task.id}'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isFirst) const Divider(height: 1, thickness: 0.5),
                TaskListItem(
                  key: ValueKey('task_${summary.task.id}'),
                  summary: summary,
                  nowUtc: nowUtc,
                  isSelected: isWide && selectedTaskId == summary.task.id,
                  isBusy: _timerCoordinator.isMutating,
                  onOpenDetail: () => _openTaskDetail(summary, isWide),
                  onToggleTimer: () => _handleToggleTimer(summary),
                ),
              ],
            );
        }
      },
    );
  }

  Widget _buildCompletedTabBody({
    required BuildContext context,
    required List<TaskSummary> completedTasks,
    required DateTime nowUtc,
    required bool isWide,
    required String? selectedTaskId,
  }) {
    if (completedTasks.isEmpty) {
      return const _EmptyStateView(
        icon: Icons.check_circle_outline,
        title: 'Tamamlanan görev yok',
        subtitle: 'Tamamladığın görevler burada birikir.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      itemCount: completedTasks.length,
      separatorBuilder: (_, _) => const Divider(height: 1, thickness: 0.5),
      itemBuilder: (context, index) {
        final summary = completedTasks[index];
        return TaskListItem(
          key: ValueKey('completed_${summary.task.id}'),
          summary: summary,
          nowUtc: nowUtc,
          isSelected: isWide && selectedTaskId == summary.task.id,
          showTopicTag: true,
          onOpenDetail: () => _openTaskDetail(summary, isWide),
        );
      },
    );
  }
}

class _TaskToolbar extends StatelessWidget {
  const _TaskToolbar({
    required this.selectedTab,
    required this.onSelect,
    required this.onAdd,
  });

  final _HomeTab selectedTab;
  final ValueChanged<_HomeTab> onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.07),
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ];

    Widget tab(_HomeTab value, String title, IconData icon) {
      final selected = selectedTab == value;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            onPressed: () => onSelect(value),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              minimumSize: const Size(0, 48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: selected
                  ? colors.onSurface
                  : colors.onSurfaceVariant,
              backgroundColor: selected
                  ? (isDark ? colors.surfaceContainerHighest : Colors.white)
                  : null,
              shape: const StadiumBorder(),
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Icon(icon, size: 17),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 292),
          child: Row(
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(60),
                    boxShadow: shadow,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: [
                        tab(_HomeTab.active, 'Aktif', Icons.schedule),
                        tab(
                          _HomeTab.completed,
                          'Biten',
                          Icons.check_circle_outline,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: shadow,
                ),
                child: IconButton.filled(
                  onPressed: onAdd,
                  tooltip: 'Görev ekle',
                  icon: const Icon(Icons.add),
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(52),
                    foregroundColor: colors.onSurface,
                    backgroundColor: Color.alphaBlend(
                      const Color(0x29FF9E5E),
                      colors.surfaceContainerHigh,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskGroup {
  const _TaskGroup({
    required this.id,
    required this.title,
    required this.totalDuration,
    required this.tasks,
    this.topic,
  });

  final String id;
  final String title;
  final Duration totalDuration;
  final List<TaskSummary> tasks;
  final Topic? topic;
}

class _TopicGroupHeader extends StatelessWidget {
  const _TopicGroupHeader({
    super.key,
    required this.title,
    required this.totalDuration,
    this.topic,
    this.onRenameTopic,
    this.onDeleteTopic,
  });

  final String title;
  final Duration totalDuration;
  final Topic? topic;
  final VoidCallback? onRenameTopic;
  final VoidCallback? onDeleteTopic;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Tüm görevler',
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                formatDuration(totalDuration),
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (topic != null) ...[
                PopupMenuButton<String>(
                  tooltip: 'Konu seçenekleri',
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onSelected: (value) {
                    if (value == 'rename') {
                      onRenameTopic?.call();
                    } else if (value == 'delete') {
                      onDeleteTopic?.call();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'rename',
                      child: Text('Yeniden adlandır'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Konuyu sil',
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyStateView extends StatelessWidget {
  const _EmptyStateView({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.add),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDetailPlaceholder extends StatelessWidget {
  const _EmptyDetailPlaceholder({required this.selectedTab});

  final _HomeTab selectedTab;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final description = selectedTab == _HomeTab.active
        ? 'Toplam süreyi ve oturum geçmişini görmek için soldan bir görev seçin.'
        : 'Oturum geçmişini incelemek veya görevi yeniden açmak için soldan bir görev seçin.';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.touch_app_outlined,
                size: 44,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              Text(
                'Bir görev seçin',
                textAlign: TextAlign.center,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
