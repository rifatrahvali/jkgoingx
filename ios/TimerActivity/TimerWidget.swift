import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TimerBundle: WidgetBundle {
  var body: some Widget {
    TimerWidget()
    LockScreenTimerWidget()
    if #available(iOS 18.0, *) {
      TimerControlWidget()
    }
  }
}

struct TimerWidget: Widget {
  private let peach = Color(red: 1, green: 0.62, blue: 0.37)

  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TimerAttributes.self) { context in
      let state = context.state
      if state.isStopped {
        stoppedView(state)
      } else {
        runningView(state)
      }
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.name).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          if context.state.isStopped {
            HStack(spacing: 12) {
              Text("Durduruldu").font(.caption)
                .foregroundStyle(.white.opacity(0.75))
              Spacer()
              Button(intent: ContinueTimerIntent()) {
                Label("Devam Et", systemImage: "play.fill")
              }
              .buttonStyle(.bordered)
              .tint(peach)
              Button(intent: CloseTimerIntent()) {
                Label("Kapat", systemImage: "xmark")
              }
              .buttonStyle(.bordered)
              .tint(.gray)
            }
          } else {
            HStack(spacing: 12) {
              Text(context.state.start, style: .timer).monospacedDigit()
              Spacer()
              Button(intent: StopTimerIntent()) {
                Label("Durdur", systemImage: "stop.fill")
              }
              .buttonStyle(.bordered)
              .tint(peach)
            }
          }
        }
      } compactLeading: {
        Image(systemName: "timer").foregroundStyle(peach)
      } compactTrailing: {
        if context.state.isStopped {
          Image(systemName: "pause.circle").foregroundStyle(peach)
        } else {
          Text(context.state.start, style: .timer).monospacedDigit().frame(width: 62)
        }
      } minimal: {
        Image(systemName: context.state.isStopped ? "pause" : "timer")
          .foregroundStyle(peach)
      }
    }
  }

  private func runningView(_ state: TimerAttributes.ContentState) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(state.name, systemImage: "timer")
        .font(.headline).lineLimit(1).foregroundStyle(peach)
      HStack(alignment: .center) {
        time("Bu oturum", state.start)
        Spacer()
        time("Toplam süre", state.start.addingTimeInterval(-state.previousSeconds))
        Spacer()
        // Interactive Live Activity button: openAppWhenRun = false on the
        // intent, so the lock screen never asks for Touch ID here.
        Button(intent: StopTimerIntent()) {
          Label("Durdur", systemImage: "stop.fill")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(peach)
      }
    }
    .padding(16)
    .activityBackgroundTint(Color(white: 0.09))
    .activitySystemActionForegroundColor(.white)
  }

  private func stoppedView(_ state: TimerAttributes.ContentState) -> some View {
    let stoppedAt = state.stoppedAt ?? state.start
    let sessionSeconds = max(0, stoppedAt.timeIntervalSince(state.start))
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(state.name, systemImage: "pause.circle")
          .font(.headline).lineLimit(1).foregroundStyle(peach)
        Spacer()
        Text("Durduruldu").font(.caption.weight(.semibold))
          .foregroundStyle(.white.opacity(0.75))
      }
      HStack(alignment: .center) {
        frozenTime("Bu oturum", TimerFormat.duration(sessionSeconds))
        Spacer()
        frozenTime("Toplam süre", TimerFormat.duration(state.previousSeconds))
        Spacer()
        Button(intent: ContinueTimerIntent()) {
          Label("Devam Et", systemImage: "play.fill")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(peach)
        Button(intent: CloseTimerIntent()) {
          Label("Kapat", systemImage: "xmark")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(.gray)
      }
    }
    .padding(16)
    .activityBackgroundTint(Color(white: 0.09))
    .activitySystemActionForegroundColor(.white)
  }

  private func time(_ label: String, _ start: Date) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.caption).foregroundStyle(.white.opacity(0.75))
      Text(start, style: .timer).font(.title2.monospacedDigit())
        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }
  }

  private func frozenTime(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.caption).foregroundStyle(.white.opacity(0.75))
      Text(value).font(.title2.monospacedDigit())
        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }
  }
}

enum TimerFormat {
  static func duration(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded())
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
    return hours > 0 ? "\(hours):\(two(minutes)):\(two(secs))" : "\(minutes):\(two(secs))"
  }
}
