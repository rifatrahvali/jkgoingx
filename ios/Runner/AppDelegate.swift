import ActivityKit
import Flutter
import UIKit
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static var timerChannel: FlutterMethodChannel?
  private static var darwinObserverRegistered = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard #available(iOS 16.2, *),
          let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "JKGoingXTimer")
    else { return }
    let channel = FlutterMethodChannel(name: "jkgoingx/timer", binaryMessenger: registrar.messenger())
    AppDelegate.timerChannel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "sync":
        Task { @MainActor in
          do {
            try await Self.syncActivity(call.arguments as? [String: Any])
            result(nil)
          } catch {
            result(FlutterError(code: "activity", message: error.localizedDescription, details: nil))
          }
        }
      case "fetchPendingCommands":
        result(SharedTimerStore.loadPendingCommands().map { $0.toChannelMap() })
      case "acknowledgeCommands":
        let ids =
          (call.arguments as? [String: Any])?["commandIds"] as? [String] ?? []
        SharedTimerStore.removePendingCommands(ids: Set(ids))
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    Self.registerDarwinObserver()
  }

  /// The widget extension posts this Darwin notification after appending a
  /// lock-screen command. When the app process is alive (suspended), wake
  /// Flutter so it can drain the queue immediately instead of waiting for
  /// the next resume. A terminated app drains on launch/resume.
  private static func registerDarwinObserver() {
    guard !darwinObserverRegistered else { return }
    darwinObserverRegistered = true
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    CFNotificationCenterAddObserver(
      center,
      nil,
      { _, _, _, _, _ in
        Task { @MainActor in
          AppDelegate.timerChannel?.invokeMethod(
            "pendingCommandsChanged", arguments: nil)
        }
      },
      SharedTimerStore.darwinNotificationName as CFString,
      nil,
      .deliverImmediately
    )
  }

  @available(iOS 16.2, *)
  @MainActor
  private static func syncActivity(_ data: [String: Any]?) async throws {
    let snapshot = snapshot(fromPayload: data)
    // The App Group snapshot is the contract with the widgets; always keep
    // it current even when Live Activities are disabled in Settings.
    if snapshot != nil {
      SharedTimerStore.saveSnapshot(snapshot!)
      WidgetCenter.shared.reloadAllTimelines()
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

    let activities = Activity<TimerAttributes>.activities
    guard let snapshot else {
      for activity in activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      return
    }

    if let active = snapshot.active {
      let state = TimerAttributes.ContentState(
        name: String(active.name.prefix(100)),
        start: SharedTimerStore.date(fromUtcMs: active.startedAtUtcMs),
        previousSeconds: TimeInterval(active.previousMs) / 1000,
        taskId: active.taskId,
        sessionId: active.sessionId,
        isStopped: false,
        stoppedAt: nil
      )
      await present(
        state, attributesSessionID: active.sessionId,
        allowRequest: UIApplication.shared.applicationState == .active)
    } else if let stopped = snapshot.stopped,
      let current = activities.first,
      // Only reshape a live activity into its stopped form for a stop that
      // just happened; older stopped entries end the activity instead.
      SharedTimerStore.nowUtcMs() - stopped.stoppedAtUtcMs < 10 * 60 * 1000
    {
      let state = TimerAttributes.ContentState(
        name: String(stopped.name.prefix(100)),
        start: SharedTimerStore.date(fromUtcMs: stopped.startedAtUtcMs),
        previousSeconds: TimeInterval(stopped.previousMs) / 1000,
        taskId: stopped.taskId,
        sessionId: stopped.sessionId,
        isStopped: true,
        stoppedAt: SharedTimerStore.date(fromUtcMs: stopped.stoppedAtUtcMs)
      )
      let content = ActivityContent(state: state, staleDate: nil)
      if current.content.state != state {
        await current.update(content)
        scheduleStoppedDismissal()
      }
      for activity in activities.dropFirst() {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    } else {
      for activity in activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  @available(iOS 16.2, *)
  @MainActor
  private static func present(
    _ state: TimerAttributes.ContentState,
    attributesSessionID: String,
    allowRequest: Bool
  ) async {
    let content = ActivityContent(state: state, staleDate: nil)
    let activities = Activity<TimerAttributes>.activities
    if let current = activities.first {
      // One activity at a time: update it in place even when the session
      // changed underneath (e.g. Devam Et from the lock screen created a
      // new session), and end any strays.
      if current.content.state != state {
        await current.update(content)
      }
      for activity in activities.dropFirst() {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    } else if allowRequest {
      _ = try? Activity.request(
        attributes: TimerAttributes(sessionID: attributesSessionID),
        content: content)
    }
  }

  @available(iOS 16.2, *)
  private static func scheduleStoppedDismissal() {
    Task {
      try? await Task.sleep(nanoseconds: 60_000_000_000)
      for activity in Activity<TimerAttributes>.activities
      where activity.content.state.isStopped {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  /// Builds the shared snapshot from the Dart `sync` payload, accepting
  /// both the current structured payload and the legacy flat keys.
  private static func snapshot(
    fromPayload data: [String: Any]?
  ) -> SharedTimerSnapshot? {
    guard let data else { return nil }

    func int64(_ value: Any?) -> Int64? {
      switch value {
      case let number as NSNumber: return number.int64Value
      case let int as Int: return Int64(int)
      default: return nil
      }
    }

    var openTasks: [SharedTaskRef] = []
    if let rawTasks = data["openTasks"] as? [[String: Any]] {
      openTasks = rawTasks.compactMap { raw in
        guard let id = raw["id"] as? String, let name = raw["name"] as? String
        else { return nil }
        return SharedTaskRef(
          id: id, name: name, previousMs: int64(raw["previousMs"]) ?? 0)
      }
    }

    var active: SharedActiveSession?
    if let rawActive = data["active"] as? [String: Any] {
      if let sessionId = rawActive["sessionId"] as? String,
        let taskId = rawActive["taskId"] as? String,
        let name = rawActive["name"] as? String,
        let started = int64(rawActive["startedAtUtcMs"])
      {
        active = SharedActiveSession(
          sessionId: sessionId, taskId: taskId, name: name,
          startedAtUtcMs: started,
          previousMs: int64(rawActive["previousMs"]) ?? 0)
      }
    } else if let sessionId = data["id"] as? String,
      let name = data["name"] as? String,
      let started = int64(data["start"])
    {
      active = SharedActiveSession(
        sessionId: sessionId, taskId: data["taskId"] as? String ?? "",
        name: name, startedAtUtcMs: started,
        previousMs: int64(data["previous"]) ?? 0)
    }

    var stopped: SharedStoppedSession?
    if let rawStopped = data["stopped"] as? [String: Any],
      let sessionId = rawStopped["sessionId"] as? String,
      let taskId = rawStopped["taskId"] as? String,
      let name = rawStopped["name"] as? String,
      let started = int64(rawStopped["startedAtUtcMs"]),
      let stoppedAt = int64(rawStopped["stoppedAtUtcMs"])
    {
      stopped = SharedStoppedSession(
        sessionId: sessionId, taskId: taskId, name: name,
        startedAtUtcMs: started, stoppedAtUtcMs: stoppedAt,
        previousMs: int64(rawStopped["previousMs"]) ?? 0)
    }

    return SharedTimerSnapshot(
      active: active,
      stopped: stopped,
      openTasks: openTasks,
      generatedAtUtcMs: SharedTimerStore.nowUtcMs()
    )
  }
}
