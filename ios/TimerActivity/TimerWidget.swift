import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TimerBundle: WidgetBundle {
  var body: some Widget {
    TimerWidget()
  }
}

struct TimerWidget: Widget {
  private let peach = Color(red: 1, green: 0.62, blue: 0.37)

  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TimerAttributes.self) { context in
      let state = context.state
      VStack(alignment: .leading, spacing: 8) {
        Label(state.name, systemImage: "timer")
          .font(.headline).lineLimit(1).foregroundStyle(peach)
        HStack {
          time("Bu oturum", state.start)
          Spacer()
          time("Toplam süre", state.start.addingTimeInterval(-state.previousSeconds))
        }
      }
      .padding(16)
      .activityBackgroundTint(Color(white: 0.09))
      .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.name).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text(context.state.start, style: .timer).monospacedDigit()
        }
      } compactLeading: {
        Image(systemName: "timer").foregroundStyle(peach)
      } compactTrailing: {
        Text(context.state.start, style: .timer).monospacedDigit().frame(width: 62)
      } minimal: {
        Image(systemName: "timer").foregroundStyle(peach)
      }
    }
  }

  private func time(_ label: String, _ start: Date) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.caption).foregroundStyle(.white.opacity(0.75))
      Text(start, style: .timer).font(.title2.monospacedDigit())
        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }
  }
}
