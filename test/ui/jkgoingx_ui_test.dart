import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/domain/models.dart';
import 'package:jkgoingx/domain/time_tracking_service.dart';
import 'package:jkgoingx/ui/app.dart';
import 'package:jkgoingx/ui/screens/task_detail_pane.dart';
import 'package:jkgoingx/ui/widgets/task_dialogs.dart';
import 'package:jkgoingx/ui/widgets/task_list_item.dart';
import 'package:material_ui/material_ui.dart';

class _FakeClock implements Clock {
  _FakeClock(DateTime initialUtc) : _nowUtc = initialUtc.toUtc();

  DateTime _nowUtc;

  @override
  DateTime nowUtc() => _nowUtc;

  void advance(Duration delta) {
    _nowUtc = _nowUtc.add(delta);
  }
}

class _FakeTimeTrackingService implements TimeTrackingService {
  _FakeTimeTrackingService(this.clock);

  final _FakeClock clock;
  final _changeController = StreamController<void>.broadcast();

  final List<Topic> _topics = [];
  final List<TaskItem> _tasks = [];
  final List<WorkSession> _sessions = [];

  int _idSeq = 1;
  bool throwOnNextUpdate = false;

  String _nextId(String prefix) => '${prefix}_${_idSeq++}';

  void seedTopic(Topic topic) {
    _topics.add(topic);
    _notify();
  }

  void seedTask(TaskItem task) {
    _tasks.add(task);
    _notify();
  }

  void seedSession(WorkSession session) {
    _sessions.add(session);
    _notify();
  }

  void _notify() {
    if (!_changeController.isClosed) {
      _changeController.add(null);
    }
  }

  List<TaskSummary> _buildAllSummaries() {
    final topicMap = {for (final t in _topics) t.id: t};
    return _tasks.map((task) {
      final taskSessions = _sessions.where((s) => s.taskId == task.id).toList();
      Duration completed = Duration.zero;
      WorkSession? active;
      for (final session in taskSessions) {
        if (session.isRunning) {
          active = session;
        } else {
          completed += session.durationAt(clock.nowUtc());
        }
      }
      return TaskSummary(
        task: task,
        topic: task.topicId == null ? null : topicMap[task.topicId],
        completedDuration: completed,
        activeSession: active,
      );
    }).toList();
  }

  TaskSummary? _buildTaskSummary(String taskId) {
    for (final summary in _buildAllSummaries()) {
      if (summary.task.id == taskId) return summary;
    }
    return null;
  }

  List<WorkSession> _sessionsForTask(String taskId) {
    final list = _sessions.where((s) => s.taskId == taskId).toList()
      ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
    return list;
  }

  @override
  Stream<List<Topic>> watchTopics() async* {
    yield List.unmodifiable(_topics);
    await for (final _ in _changeController.stream) {
      yield List.unmodifiable(_topics);
    }
  }

  @override
  Stream<List<TaskSummary>> watchAllTasks() async* {
    yield _buildAllSummaries();
    await for (final _ in _changeController.stream) {
      yield _buildAllSummaries();
    }
  }

  @override
  Stream<TaskSummary?> watchTask(String taskId) async* {
    yield _buildTaskSummary(taskId);
    await for (final _ in _changeController.stream) {
      yield _buildTaskSummary(taskId);
    }
  }

  @override
  Stream<List<WorkSession>> watchTaskSessions(String taskId) async* {
    yield _sessionsForTask(taskId);
    await for (final _ in _changeController.stream) {
      yield _sessionsForTask(taskId);
    }
  }

  @override
  Future<Topic> createTopic(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.emptyName,
        'Konu adı boş olamaz.',
      );
    }
    final topic = Topic(
      id: _nextId('topic'),
      name: trimmed,
      createdAtUtc: clock.nowUtc(),
    );
    _topics.add(topic);
    _notify();
    return topic;
  }

  @override
  Future<TaskItem> createTask({
    required String name,
    String? topicId,
    String? newTopicName,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.emptyName,
        'Görev adı boş olamaz.',
      );
    }

    String? resolvedTopicId = topicId;
    if (newTopicName != null && newTopicName.trim().isNotEmpty) {
      final createdTopic = await createTopic(newTopicName);
      resolvedTopicId = createdTopic.id;
    }

    final task = TaskItem(
      id: _nextId('task'),
      name: trimmed,
      topicId: resolvedTopicId,
      createdAtUtc: clock.nowUtc(),
      completedAtUtc: null,
    );
    _tasks.add(task);
    _notify();
    return task;
  }

  @override
  Future<void> renameTask(String taskId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.emptyName,
        'Görev adı boş olamaz.',
      );
    }
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Görev bulunamadı.',
      );
    }
    final old = _tasks[index];
    _tasks[index] = TaskItem(
      id: old.id,
      name: trimmed,
      topicId: old.topicId,
      createdAtUtc: old.createdAtUtc,
      completedAtUtc: old.completedAtUtc,
    );
    _notify();
  }

  @override
  Future<void> updateTaskTopic(
    String taskId, {
    String? topicId,
    String? newTopicName,
  }) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Görev bulunamadı.',
      );
    }
    String? resolvedTopicId = topicId;
    if (newTopicName != null && newTopicName.trim().isNotEmpty) {
      final created = await createTopic(newTopicName);
      resolvedTopicId = created.id;
    }
    final old = _tasks[index];
    _tasks[index] = TaskItem(
      id: old.id,
      name: old.name,
      topicId: resolvedTopicId,
      createdAtUtc: old.createdAtUtc,
      completedAtUtc: old.completedAtUtc,
    );
    _notify();
  }

  @override
  Future<WorkSession> startTask(String taskId) async {
    final task = _tasks.where((t) => t.id == taskId).firstOrNull;
    if (task == null) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Görev bulunamadı.',
      );
    }
    if (task.isCompleted) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.taskAlreadyCompleted,
        'Tamamlanan görev başlatılamaz.',
      );
    }
    final hasRunning = _sessions.any((s) => s.isRunning);
    if (hasRunning) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.activeSessionExists,
        'Başka bir görev zaten çalışıyor.',
      );
    }
    final session = WorkSession(
      id: _nextId('session'),
      taskId: taskId,
      startedAtUtc: clock.nowUtc(),
      endedAtUtc: null,
    );
    _sessions.add(session);
    _notify();
    return session;
  }

  @override
  Future<StopSessionResult> stopActiveSession() async {
    final index = _sessions.indexWhere((s) => s.isRunning);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.noActiveSession,
        'Etkin oturum bulunamadı.',
      );
    }
    final now = clock.nowUtc();
    final running = _sessions[index];
    if (now.isBefore(running.startedAtUtc)) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.clockSkewDetected,
        'Bitiş zamanı başlangıçtan önce. Lütfen saatleri kontrol et.',
      );
    }
    final stopped = WorkSession(
      id: running.id,
      taskId: running.taskId,
      startedAtUtc: running.startedAtUtc,
      endedAtUtc: now,
    );
    _sessions[index] = stopped;
    final added = stopped.durationAt(now);
    final newTotal = _buildTaskSummary(running.taskId)!.totalDurationAt(now);
    _notify();
    return StopSessionResult(
      stoppedSession: stopped,
      addedDuration: added,
      newTaskTotal: newTotal,
    );
  }

  @override
  Future<WorkSession> switchActiveTask(String newTaskId) async {
    final runningIndex = _sessions.indexWhere((s) => s.isRunning);
    if (runningIndex == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.noActiveSession,
        'Etkin oturum bulunamadı.',
      );
    }
    final now = clock.nowUtc();
    final running = _sessions[runningIndex];
    _sessions[runningIndex] = WorkSession(
      id: running.id,
      taskId: running.taskId,
      startedAtUtc: running.startedAtUtc,
      endedAtUtc: now,
    );
    final nextSession = WorkSession(
      id: _nextId('session'),
      taskId: newTaskId,
      startedAtUtc: now,
      endedAtUtc: null,
    );
    _sessions.add(nextSession);
    _notify();
    return nextSession;
  }

  @override
  Future<void> updateSession({
    required String sessionId,
    required DateTime startedAtUtc,
    required DateTime endedAtUtc,
  }) async {
    if (throwOnNextUpdate) {
      throwOnNextUpdate = false;
      throw const TimeTrackingException(
        TimeTrackingErrorCode.sessionOverlap,
        'Bu aralık başka bir oturumla çakışıyor.',
      );
    }
    if (!endedAtUtc.isAfter(startedAtUtc)) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.invalidTimeRange,
        'Bitiş zamanı başlangıç zamanından sonra olmalıdır.',
      );
    }
    if (endedAtUtc.isAfter(clock.nowUtc())) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.endTimeInFuture,
        'Bitiş zamanı gelecekte olamaz.',
      );
    }
    final index = _sessions.indexWhere((s) => s.id == sessionId);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Oturum bulunamadı.',
      );
    }
    final existing = _sessions[index];
    _sessions[index] = WorkSession(
      id: existing.id,
      taskId: existing.taskId,
      startedAtUtc: startedAtUtc,
      endedAtUtc: endedAtUtc,
    );
    _notify();
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    _sessions.removeWhere((s) => s.id == sessionId);
    _notify();
  }

  @override
  Future<void> completeTask(String taskId) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Görev bulunamadı.',
      );
    }
    final now = clock.nowUtc();
    final activeIdx = _sessions.indexWhere(
      (s) => s.taskId == taskId && s.isRunning,
    );
    if (activeIdx != -1) {
      final running = _sessions[activeIdx];
      _sessions[activeIdx] = WorkSession(
        id: running.id,
        taskId: running.taskId,
        startedAtUtc: running.startedAtUtc,
        endedAtUtc: now,
      );
    }
    final old = _tasks[index];
    _tasks[index] = TaskItem(
      id: old.id,
      name: old.name,
      topicId: old.topicId,
      createdAtUtc: old.createdAtUtc,
      completedAtUtc: now,
    );
    _notify();
  }

  @override
  Future<void> reopenTask(String taskId) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) {
      throw const TimeTrackingException(
        TimeTrackingErrorCode.notFound,
        'Görev bulunamadı.',
      );
    }
    final old = _tasks[index];
    _tasks[index] = TaskItem(
      id: old.id,
      name: old.name,
      topicId: old.topicId,
      createdAtUtc: old.createdAtUtc,
      completedAtUtc: null,
    );
    _notify();
  }

  @override
  Future<void> deleteTask(String taskId) async {
    _sessions.removeWhere((s) => s.taskId == taskId);
    _tasks.removeWhere((t) => t.id == taskId);
    _notify();
  }

  @override
  Future<void> dispose() async {
    await _changeController.close();
  }
}

void main() {
  Future<void> setViewportSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  Future<void> withSemantics(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await body();
    } finally {
      handle.dispose();
    }
  }

  testWidgets(
    'Dark mobile quick ideas are editable and save from the keyboard',
    (tester) async {
      await setViewportSize(tester, const Size(375, 667));
      final platform = tester.binding.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.dark;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      final clock = _FakeClock(DateTime.utc(2026, 12, 12, 10));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);
      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Görev ekle'));
      await tester.pumpAndSettle();
      expect(find.text('Hızlı fikirler'), findsOneWidget);
      await tester.tap(find.text('Eskiz defteri'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      expect(tester.widget<TextField>(field).controller!.text, 'Eskiz defteri');
      await tester.tap(find.byTooltip('Temizle'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.enterText(field, 'Resim');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Resim'), findsOneWidget);
      expect(find.text('Başlat'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Resim'))).brightness,
        Brightness.dark,
      );
    },
  );

  testWidgets(
    'Narrow screen (400x800): empty state, validation, first task creation, '
    'start/stop live timer, semantics, and detail route navigation',
    (tester) => withSemantics(tester, () async {
      await setViewportSize(tester, const Size(400, 800));
      final clock = _FakeClock(DateTime.utc(2026, 12, 12, 10, 0));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);

      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();

      // Empty state visible.
      expect(find.text('Neye vakit ayırıyorsun?'), findsOneWidget);
      expect(find.text('İlk görevini ekle'), findsOneWidget);

      // Open first task form and verify local storage note.
      await tester.tap(find.text('İlk görevini ekle'));
      await tester.pumpAndSettle();
      expect(find.text(localStorageNotice(isWeb: false)), findsOneWidget);

      // Reject whitespace-only name.
      await tester.enterText(find.byType(TextFormField).first, '   ');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Görev adı boş olamaz.'), findsOneWidget);

      // Create task with a new topic.
      await tester.enterText(find.byType(TextFormField).first, 'Eskiz defteri');
      await tester.tap(find.text('Yeni konu'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, 'Çizim');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();

      expect(find.text('Çizim'), findsOneWidget);
      expect(find.text('Tüm görevler'), findsOneWidget);
      expect(find.text('Eskiz defteri'), findsOneWidget);
      expect(find.text('0 dk'), findsWidgets);

      // Start the task.
      final startFinder = find.bySemanticsLabel('Eskiz defteri, sayacı başlat');
      expect(startFinder, findsOneWidget);
      await tester.tap(startFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Verify running indicator, button semantics, and non-interrupting live text.
      expect(find.textContaining('Sayaç açık ·'), findsOneWidget);
      expect(find.text('Durdur'), findsOneWidget);
      final stopFinder = find.bySemanticsLabel('Eskiz defteri, sayacı durdur');
      expect(stopFinder, findsOneWidget);

      final semanticsData = tester.getSemantics(stopFinder).getSemanticsData();
      expect(semanticsData.label, 'Eskiz defteri, sayacı durdur');
      expect(semanticsData.flagsCollection.isButton, isTrue);
      expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
      expect(semanticsData.flagsCollection.isLiveRegion, isFalse);

      // Advance clock by 15 minutes and trigger 1-second UI ticker.
      clock.advance(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('15 dk'), findsWidgets);
      expect(find.text('Sayaç açık · 15:00'), findsOneWidget);

      // Verify live duration text does not use liveRegion.
      final durationData = tester
          .getSemantics(find.text('15 dk').first)
          .getSemanticsData();
      expect(durationData.flagsCollection.isLiveRegion, isFalse);

      // Stop active session and check feedback snackbar.
      await tester.tap(stopFinder);
      await tester.pumpAndSettle();
      expect(find.text('15 dk eklendi · Toplam 15 dk'), findsOneWidget);

      // Tap task card to open pushed detail page on narrow screen.
      await tester.tap(find.text('Eskiz defteri'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailPage), findsOneWidget);
      expect(find.text('Eskiz defteri'), findsOneWidget);
      expect(find.text('Çalışma geçmişi'), findsOneWidget);

      // Escape key pops detail page.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailPage), findsNothing);
    }),
  );

  testWidgets(
    'Switch task confirmation dialog: cancel keeps active, confirm switches',
    (tester) => withSemantics(tester, () async {
      await setViewportSize(tester, const Size(400, 800));
      final clock = _FakeClock(DateTime.utc(2026, 12, 12, 10, 0));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);

      service.seedTask(
        TaskItem(
          id: 't1',
          name: 'Eskiz defteri',
          topicId: null,
          createdAtUtc: clock.nowUtc(),
          completedAtUtc: null,
        ),
      );
      service.seedTask(
        TaskItem(
          id: 't2',
          name: 'Portre çalışması',
          topicId: null,
          createdAtUtc: clock.nowUtc(),
          completedAtUtc: null,
        ),
      );

      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();

      // No redundant topic header when all tasks are unassigned.
      expect(find.text('Diğer görevler'), findsNothing);

      // Start Eskiz defteri.
      await tester.tap(find.bySemanticsLabel('Eskiz defteri, sayacı başlat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.bySemanticsLabel('Eskiz defteri, sayacı durdur'),
        findsOneWidget,
      );

      // Tap Başlat on Portre çalışması -> switch confirmation dialog.
      await tester.tap(
        find.bySemanticsLabel('Portre çalışması, sayacı başlat'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.text(
          'Eskiz defteri oturumunu durdurup Portre çalışması’e geçilsin mi?',
        ),
        findsOneWidget,
      );

      // Tap Vazgeç -> Eskiz defteri remains running.
      await tester.tap(find.text('Vazgeç'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.bySemanticsLabel('Eskiz defteri, sayacı durdur'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Portre çalışması, sayacı başlat'),
        findsOneWidget,
      );

      // Tap Başlat on Portre çalışması again and confirm Geç.
      await tester.tap(
        find.bySemanticsLabel('Portre çalışması, sayacı başlat'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Geç'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.bySemanticsLabel('Eskiz defteri, sayacı başlat'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Portre çalışması, sayacı durdur'),
        findsOneWidget,
      );
    }),
  );

  testWidgets(
    'Wide screen (1024x768): master-detail, topic total includes completed, '
    'session edit error & stop, complete running confirmation, reopen, delete',
    (tester) => withSemantics(tester, () async {
      await setViewportSize(tester, const Size(1024, 768));
      final clock = _FakeClock(DateTime.utc(2026, 12, 12, 14, 0));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);

      final drawingTopic = Topic(
        id: 'topic_1',
        name: 'Çizim',
        createdAtUtc: DateTime.utc(2026, 12, 10, 9, 0),
      );
      service.seedTopic(drawingTopic);
      service.seedTask(
        TaskItem(
          id: 't_done',
          name: 'Gölge etüdü',
          topicId: drawingTopic.id,
          createdAtUtc: DateTime.utc(2026, 12, 10, 9, 0),
          completedAtUtc: DateTime.utc(2026, 12, 11, 12, 0),
        ),
      );
      service.seedSession(
        WorkSession(
          id: 's_done',
          taskId: 't_done',
          startedAtUtc: DateTime.utc(2026, 12, 10, 10, 0),
          endedAtUtc: DateTime.utc(2026, 12, 10, 10, 25),
        ),
      );
      service.seedTask(
        TaskItem(
          id: 't_active',
          name: 'Eskiz defteri',
          topicId: drawingTopic.id,
          createdAtUtc: DateTime.utc(2026, 12, 11, 9, 0),
          completedAtUtc: null,
        ),
      );
      service.seedSession(
        WorkSession(
          id: 's_1',
          taskId: 't_active',
          startedAtUtc: DateTime.utc(2026, 12, 11, 13, 0),
          endedAtUtc: DateTime.utc(2026, 12, 11, 13, 15),
        ),
      );

      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();

      // Master-detail placeholder visible before selecting a task.
      expect(find.text('Bir görev seçin'), findsOneWidget);
      // Topic header total includes completed task (25 dk + 15 dk = 40 dk).
      expect(find.text('40 dk'), findsOneWidget);
      expect(find.text('15 dk'), findsOneWidget);

      // Select Eskiz defteri -> opens on right pane without pushing route.
      await tester.tap(find.text('Eskiz defteri'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailPage), findsNothing);
      expect(find.byType(TaskDetailPane), findsOneWidget);
      expect(find.text('Çalışma geçmişi'), findsOneWidget);

      // Start Eskiz defteri from detail pane, advance 10 min, edit running session.
      await tester.tap(
        find.bySemanticsLabel('Eskiz defteri, sayacı başlat').last,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('25 dk'), findsWidgets);

      // Open running session edit dialog.
      await tester.tap(find.textContaining('Devam ediyor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Oturumu düzenle'), findsOneWidget);

      // Simulate service overlap/validation error shown inline in form.
      service.throwOnNextUpdate = true;
      await tester.tap(find.text('Kaydet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text('Bu aralık başka bir oturumla çakışıyor.'),
        findsOneWidget,
      );

      // Save valid range -> stops running session and updates total.
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Oturumu düzenle'), findsNothing);
      expect(find.textContaining('Sayaç açık ·'), findsNothing);

      // Start again, then choose Tamamla from task menu -> Durdur ve tamamla dialog.
      await tester.tap(
        find.bySemanticsLabel('Eskiz defteri, sayacı başlat').last,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byTooltip('Görev menüsü'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tamamla'));
      await tester.pumpAndSettle();

      expect(find.text('Durdur ve tamamla'), findsWidgets);
      await tester.tap(find.text('Durdur ve tamamla').last);
      await tester.pumpAndSettle();

      // Switch to Tamamlananlar tab -> newest completed (Eskiz defteri) is listed.
      await tester.tap(find.text('Biten'));
      await tester.pumpAndSettle();
      expect(find.text('Eskiz defteri'), findsWidgets);
      expect(find.text('Gölge etüdü'), findsOneWidget);

      // Reopen Eskiz defteri via task menu.
      await tester.tap(find.byTooltip('Görev menüsü'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yeniden aç'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Aktif'));
      await tester.pumpAndSettle();
      expect(find.text('Eskiz defteri'), findsWidgets);

      // Delete task permanently via menu.
      await tester.tap(find.byTooltip('Görev menüsü'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Görevi sil'));
      await tester.pumpAndSettle();
      expect(find.textContaining('kalıcı olarak silinecek'), findsOneWidget);
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();

      expect(find.text('Eskiz defteri'), findsNothing);
      expect(find.text('Bir görev seçin'), findsOneWidget);
    }),
  );

  testWidgets(
    'Large text scale (2.0x) on narrow screen has no RenderFlex overflow and '
    'supports midnight-crossing session display + session deletion',
    (tester) async {
      await setViewportSize(tester, const Size(360, 640));
      final clock = _FakeClock(DateTime.utc(2026, 12, 13, 1, 0));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);

      service.seedTask(
        TaskItem(
          id: 't1',
          name: 'Uzun görev adı ile büyük metin ölçeği testi',
          topicId: null,
          createdAtUtc: DateTime.utc(2026, 12, 12, 20, 0),
          completedAtUtc: null,
        ),
      );

      // Session crossing local midnight (2026-12-12 23:45 local -> 2026-12-13 00:15 local).
      final startLocal = DateTime(2026, 12, 12, 23, 45);
      final endLocal = DateTime(2026, 12, 13, 0, 15);
      service.seedSession(
        WorkSession(
          id: 's_mid',
          taskId: 't1',
          startedAtUtc: startLocal.toUtc(),
          endedAtUtc: endLocal.toUtc(),
        ),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(2.0),
          ),
          child: JkGoingXApp(service: service, clock: clock),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      await tester.tap(
        find.text('Uzun görev adı ile büyük metin ölçeği testi'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Both dates are shown when crossing midnight.
      await tester.scrollUntilVisible(
        find.text('12.12.2026 – 13.12.2026'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('12.12.2026 – 13.12.2026'), findsOneWidget);
      expect(find.text('23:45 – 00:15'), findsOneWidget);

      // Delete session with confirmation.
      await tester.ensureVisible(find.text('12.12.2026 – 13.12.2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('12.12.2026 – 13.12.2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oturumu sil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();

      expect(find.text('Henüz oturum kaydı yok.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Keyboard navigation: Tab, Space/Enter activate start/stop and open detail',
    (tester) => withSemantics(tester, () async {
      await setViewportSize(tester, const Size(400, 800));
      final clock = _FakeClock(DateTime.utc(2026, 12, 12, 10, 0));
      final service = _FakeTimeTrackingService(clock);
      addTearDown(service.dispose);

      service.seedTask(
        TaskItem(
          id: 't_kb',
          name: 'Klavye görevi',
          topicId: null,
          createdAtUtc: clock.nowUtc(),
          completedAtUtc: null,
        ),
      );

      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();

      // Move focus until the Start button is focused.
      var focusedStart = false;
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focus = FocusManager.instance.primaryFocus;
        final ctx = focus?.context;
        if (ctx != null) {
          final button = ctx.findAncestorWidgetOfExactType<TimerActionButton>();
          if (button != null) {
            focusedStart = true;
            break;
          }
        }
      }
      expect(focusedStart, isTrue);

      // Activate with Space key -> task starts.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.bySemanticsLabel('Klavye görevi, sayacı durdur'),
        findsOneWidget,
      );

      // Stop with Enter key -> task stops.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Klavye görevi, sayacı başlat'),
        findsOneWidget,
      );
    }),
  );
}
