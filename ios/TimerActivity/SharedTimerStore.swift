import Foundation

/// One open (not completed) task mirrored from the app into the App Group.
/// `previousMs` is the finished duration before any running session.
struct SharedTaskRef: Codable, Hashable {
  let id: String
  let name: String
  let previousMs: Int64
}

/// The running session as last committed by the app, or optimistically
/// updated by a lock-screen intent.
struct SharedActiveSession: Codable, Hashable {
  let sessionId: String
  let taskId: String
  let name: String
  let startedAtUtcMs: Int64
  let previousMs: Int64
}

/// The just-stopped session shown by the stopped Live Activity.
/// `previousMs` is the total finished duration including this session.
struct SharedStoppedSession: Codable, Hashable {
  let sessionId: String
  let taskId: String
  let name: String
  let startedAtUtcMs: Int64
  let stoppedAtUtcMs: Int64
  let previousMs: Int64
}

/// App Group snapshot shared between the app (`Runner`) and the widget
/// extension (`TimerActivity`). `openTasks` is ordered
/// most-recently-active first, so its first entry is the default
/// ("Son görev") start target.
struct SharedTimerSnapshot: Codable {
  var active: SharedActiveSession?
  var stopped: SharedStoppedSession?
  var openTasks: [SharedTaskRef]
  var generatedAtUtcMs: Int64?

  init(
    active: SharedActiveSession? = nil,
    stopped: SharedStoppedSession? = nil,
    openTasks: [SharedTaskRef] = [],
    generatedAtUtcMs: Int64? = nil
  ) {
    self.active = active
    self.stopped = stopped
    self.openTasks = openTasks
    self.generatedAtUtcMs = generatedAtUtcMs
  }

  /// The task a parameterless Start targets: the stopped task when a
  /// just-stopped session exists, otherwise the most recently active
  /// open task.
  var defaultStartTask: SharedTaskRef? {
    if let stopped {
      return SharedTaskRef(
        id: stopped.taskId, name: stopped.name, previousMs: stopped.previousMs)
    }
    return openTasks.first
  }
}

/// One queued lock-screen action. `timestampUtcMs` is captured at tap time
/// in the extension; the app applies it verbatim, never its own clock.
struct PendingTimerCommand: Codable {
  let commandId: String
  let type: String  // "start" | "stop"
  let taskId: String?
  let sessionId: String?
  let timestampUtcMs: Int64

  func toChannelMap() -> [String: Any] {
    var map: [String: Any] = [
      "commandId": commandId,
      "type": type,
      "timestampUtcMs": NSNumber(value: timestampUtcMs),
    ]
    if let taskId { map["taskId"] = taskId }
    if let sessionId { map["sessionId"] = sessionId }
    return map
  }
}

/// App Group backed store for the snapshot and the pending-command queue.
/// The snapshot and the queue live under separate UserDefaults keys so the
/// app (snapshot writer) and the extension (queue writer) only contend on
/// their own key in practice.
enum SharedTimerStore {
  static let appGroupIdentifier = "group.com.jkgoingx.jkgoingx"
  static let darwinNotificationName = "com.jkgoingx.jkgoingx.pendingCommands"

  private static let snapshotKey = "jkgoingx.sharedSnapshot.v2"
  private static let commandsKey = "jkgoingx.pendingCommands.v1"

  private static var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroupIdentifier)
  }

  static func loadSnapshot() -> SharedTimerSnapshot {
    guard let data = defaults?.data(forKey: snapshotKey),
      let snapshot = try? JSONDecoder().decode(
        SharedTimerSnapshot.self, from: data)
    else { return SharedTimerSnapshot() }
    return snapshot
  }

  static func saveSnapshot(_ snapshot: SharedTimerSnapshot) {
    guard let defaults,
      let data = try? JSONEncoder().encode(snapshot)
    else { return }
    defaults.set(data, forKey: snapshotKey)
  }

  static func loadPendingCommands() -> [PendingTimerCommand] {
    guard let data = defaults?.data(forKey: commandsKey),
      let commands = try? JSONDecoder().decode(
        [PendingTimerCommand].self, from: data)
    else { return [] }
    return commands
  }

  static func appendPendingCommand(_ command: PendingTimerCommand) {
    var commands = loadPendingCommands()
    commands.append(command)
    savePendingCommands(commands)
  }

  static func removePendingCommands(ids: Set<String>) {
    guard !ids.isEmpty else { return }
    let remaining = loadPendingCommands().filter { !ids.contains($0.commandId) }
    savePendingCommands(remaining)
  }

  private static func savePendingCommands(_ commands: [PendingTimerCommand]) {
    guard let defaults,
      let data = try? JSONEncoder().encode(commands)
    else { return }
    defaults.set(data, forKey: commandsKey)
  }

  /// Wakes a suspended (but alive) app process so Flutter can drain the
  /// queue immediately via the `pendingCommandsChanged` channel call.
  static func notifyAppOfPendingCommands() {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(darwinNotificationName as CFString),
      nil,
      nil,
      true
    )
  }

  static func nowUtcMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
  }

  static func date(fromUtcMs ms: Int64) -> Date {
    Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
  }
}
