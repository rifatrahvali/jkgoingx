import ActivityKit
import AppIntents
import Foundation
import WidgetKit

/// Shared lock-screen actions. Every intent runs with
/// `openAppWhenRun = false` and `authenticationPolicy = .alwaysAllowed`, so
/// tapping Durdur/Başlat on the lock screen never presents Touch ID or
/// tries to open the app. Each action appends a timestamped command to the
/// App Group queue, optimistically updates the shared snapshot and any
/// Live Activity, notifies a suspended app process, and reloads widgets.
enum TimerLockActions {
  static func stopActive() async {
    var snapshot = SharedTimerStore.loadSnapshot()
    guard let active = snapshot.active else { return }
    let nowMs = SharedTimerStore.nowUtcMs()
    let stoppedAt = SharedTimerStore.date(fromUtcMs: nowMs)
    let sessionMs = max(Int64(0), nowMs - active.startedAtUtcMs)
    let totalMs = active.previousMs + sessionMs

    SharedTimerStore.appendPendingCommand(
      PendingTimerCommand(
        commandId: UUID().uuidString,
        type: "stop",
        taskId: active.taskId,
        sessionId: active.sessionId,
        timestampUtcMs: nowMs
      ))

    snapshot.active = nil
    snapshot.stopped = SharedStoppedSession(
      sessionId: active.sessionId,
      taskId: active.taskId,
      name: active.name,
      startedAtUtcMs: active.startedAtUtcMs,
      stoppedAtUtcMs: nowMs,
      previousMs: totalMs
    )
    snapshot.openTasks = snapshot.openTasks.map { task in
      task.id == active.taskId
        ? SharedTaskRef(id: task.id, name: task.name, previousMs: totalMs)
        : task
    }
    snapshot.generatedAtUtcMs = nowMs
    SharedTimerStore.saveSnapshot(snapshot)
    SharedTimerStore.notifyAppOfPendingCommands()

    let state = TimerAttributes.ContentState(
      name: active.name,
      start: SharedTimerStore.date(fromUtcMs: active.startedAtUtcMs),
      previousSeconds: TimeInterval(totalMs) / 1000,
      taskId: active.taskId,
      sessionId: active.sessionId,
      isStopped: true,
      stoppedAt: stoppedAt
    )
    await updateActivities(state)
    scheduleStoppedDismissal()
    WidgetCenter.shared.reloadAllTimelines()
  }

  static func startTask(_ task: SharedTaskRef) async {
    var snapshot = SharedTimerStore.loadSnapshot()
    guard snapshot.active == nil else { return }
    let nowMs = SharedTimerStore.nowUtcMs()
    let sessionId = UUID().uuidString

    SharedTimerStore.appendPendingCommand(
      PendingTimerCommand(
        commandId: UUID().uuidString,
        type: "start",
        taskId: task.id,
        sessionId: sessionId,
        timestampUtcMs: nowMs
      ))

    snapshot.active = SharedActiveSession(
      sessionId: sessionId,
      taskId: task.id,
      name: task.name,
      startedAtUtcMs: nowMs,
      previousMs: task.previousMs
    )
    snapshot.stopped = nil
    snapshot.generatedAtUtcMs = nowMs
    SharedTimerStore.saveSnapshot(snapshot)
    SharedTimerStore.notifyAppOfPendingCommands()

    let state = TimerAttributes.ContentState(
      name: task.name,
      start: SharedTimerStore.date(fromUtcMs: nowMs),
      previousSeconds: TimeInterval(task.previousMs) / 1000,
      taskId: task.id,
      sessionId: sessionId,
      isStopped: false,
      stoppedAt: nil
    )
    await updateActivities(state)
    WidgetCenter.shared.reloadAllTimelines()
  }

  static func startDefaultTask() async {
    let snapshot = SharedTimerStore.loadSnapshot()
    if let task = snapshot.defaultStartTask {
      await startTask(task)
    }
  }

  static func closeActivities() async {
    var snapshot = SharedTimerStore.loadSnapshot()
    snapshot.stopped = nil
    SharedTimerStore.saveSnapshot(snapshot)
    for activity in Activity<TimerAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    WidgetCenter.shared.reloadAllTimelines()
  }

  private static func updateActivities(_ state: TimerAttributes.ContentState) async {
    let content = ActivityContent(state: state, staleDate: nil)
    for activity in Activity<TimerAttributes>.activities {
      await activity.update(content)
    }
  }

  /// Best-effort auto-dismiss of the stopped card. The extension process
  /// may be suspended before the delay elapses; the card then dismisses on
  /// the next app sync (stopped entries older than the freshness window
  /// are ended by `AppDelegate`) or when the user taps Kapat.
  private static func scheduleStoppedDismissal() {
    Task {
      try? await Task.sleep(nanoseconds: 60_000_000_000)
      for activity in Activity<TimerAttributes>.activities
      where activity.content.state.isStopped {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      WidgetCenter.shared.reloadAllTimelines()
    }
  }
}

/// Stops the running session from the Live Activity (lock screen card and
/// Dynamic Island expanded view) without opening the app.
struct StopTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Durdur"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await TimerLockActions.stopActive()
    return .result()
  }
}

/// Starts a new session for the just-stopped task from the stopped Live
/// Activity, without opening the app.
struct ContinueTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Devam Et"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await TimerLockActions.startDefaultTask()
    return .result()
  }
}

/// Dismisses the stopped Live Activity immediately.
struct CloseTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Kapat"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await TimerLockActions.closeActivities()
    return .result()
  }
}

/// Starts [taskId] (or the most recently active open task when nil) from
/// the lock-screen widget, without opening the app.
struct StartTimerIntent: AppIntent {
  static var title: LocalizedStringResource = "Başlat"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  @Parameter(title: "Görev")
  var taskId: String?

  init() {}

  init(taskId: String?) {
    self.taskId = taskId
  }

  func perform() async throws -> some IntentResult {
    let snapshot = SharedTimerStore.loadSnapshot()
    if let taskId,
      let task = snapshot.openTasks.first(where: { $0.id == taskId })
    {
      await TimerLockActions.startTask(task)
    } else {
      await TimerLockActions.startDefaultTask()
    }
    return .result()
  }
}

/// Single-button start/stop used by the circular accessory widget.
struct ToggleTimerIntent: AppIntent {
  static var title: LocalizedStringResource = "Başlat / Durdur"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    if SharedTimerStore.loadSnapshot().active != nil {
      await TimerLockActions.stopActive()
    } else {
      await TimerLockActions.startDefaultTask()
    }
    return .result()
  }
}

/// iOS 18 Control Center / lock-screen shortcut toggle.
/// `ControlWidgetToggleAction` feeds the switch state as [value].
@available(iOS 18.0, *)
struct SetTimerRunningIntent: SetValueIntent {
  static var title: LocalizedStringResource = "JKGoingX"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  @Parameter(title: "Çalışıyor")
  var value: Bool

  func perform() async throws -> some IntentResult {
    let running = SharedTimerStore.loadSnapshot().active != nil
    if value && !running {
      await TimerLockActions.startDefaultTask()
    } else if !value && running {
      await TimerLockActions.stopActive()
    }
    return .result()
  }
}

// MARK: - Lock-screen widget task selection

struct TaskEntity: AppEntity {
  let id: String
  let name: String

  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Görev"
  static var defaultQuery = TaskEntityQuery()

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(name)")
  }
}

struct TaskEntityQuery: EntityQuery {
  func entities(for identifiers: [String]) async throws -> [TaskEntity] {
    SharedTimerStore.loadSnapshot().openTasks
      .filter { identifiers.contains($0.id) }
      .map { TaskEntity(id: $0.id, name: $0.name) }
  }

  func suggestedEntities() async throws -> [TaskEntity] {
    SharedTimerStore.loadSnapshot().openTasks.map {
      TaskEntity(id: $0.id, name: $0.name)
    }
  }
}

/// Widget configuration for the lock-screen widget: the task the Start
/// button begins. No selection means "Son görev" (most recently active
/// open task from the shared snapshot).
struct SelectTaskIntent: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "JKGoingX Görevi"

  @Parameter(title: "Görev")
  var task: TaskEntity?
}
