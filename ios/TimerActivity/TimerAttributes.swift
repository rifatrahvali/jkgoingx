import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct TimerAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let name: String
    let start: Date
    let previousSeconds: TimeInterval
  }
  let sessionID: String
}
