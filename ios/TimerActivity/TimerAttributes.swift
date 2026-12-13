import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct TimerAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let name: String
    let start: Date
    /// Running: finished duration before this session.
    /// Stopped: total finished duration including the stopped session.
    let previousSeconds: TimeInterval
    let taskId: String
    let sessionId: String
    let isStopped: Bool
    let stoppedAt: Date?

    init(
      name: String,
      start: Date,
      previousSeconds: TimeInterval,
      taskId: String = "",
      sessionId: String = "",
      isStopped: Bool = false,
      stoppedAt: Date? = nil
    ) {
      self.name = name
      self.start = start
      self.previousSeconds = previousSeconds
      self.taskId = taskId
      self.sessionId = sessionId
      self.isStopped = isStopped
      self.stoppedAt = stoppedAt
    }

    // Tolerates content persisted by earlier app versions that lacked the
    // interactive-state fields.
    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      name = try container.decode(String.self, forKey: .name)
      start = try container.decode(Date.self, forKey: .start)
      previousSeconds = try container.decode(
        TimeInterval.self, forKey: .previousSeconds)
      taskId = try container.decodeIfPresent(String.self, forKey: .taskId) ?? ""
      sessionId =
        try container.decodeIfPresent(String.self, forKey: .sessionId) ?? ""
      isStopped =
        try container.decodeIfPresent(Bool.self, forKey: .isStopped) ?? false
      stoppedAt = try container.decodeIfPresent(Date.self, forKey: .stoppedAt)
    }

    func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(name, forKey: .name)
      try container.encode(start, forKey: .start)
      try container.encode(previousSeconds, forKey: .previousSeconds)
      try container.encode(taskId, forKey: .taskId)
      try container.encode(sessionId, forKey: .sessionId)
      try container.encode(isStopped, forKey: .isStopped)
      try container.encodeIfPresent(stoppedAt, forKey: .stoppedAt)
    }

    private enum CodingKeys: String, CodingKey {
      case name, start, previousSeconds, taskId, sessionId, isStopped, stoppedAt
    }
  }

  let sessionID: String
}
