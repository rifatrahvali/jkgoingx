import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Lock-screen widget (accessoryRectangular / accessoryCircular)

struct LockScreenEntry: TimelineEntry {
  let date: Date
  let snapshot: SharedTimerSnapshot
  let configuration: SelectTaskIntent

  /// Which task the Start button would begin: the widget's configured
  /// task when set, otherwise the just-stopped task, otherwise the most
  /// recently active open task ("Son görev").
  var resolvedStartTask: SharedTaskRef? {
    if let selectedId = configuration.task?.id,
      let selected = snapshot.openTasks.first(where: { $0.id == selectedId })
    {
      return selected
    }
    return snapshot.defaultStartTask
  }
}

struct LockScreenProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> LockScreenEntry {
    LockScreenEntry(
      date: Date(), snapshot: SharedTimerSnapshot(),
      configuration: SelectTaskIntent())
  }

  func snapshot(for configuration: SelectTaskIntent, in context: Context) async -> LockScreenEntry {
    LockScreenEntry(
      date: Date(), snapshot: SharedTimerStore.loadSnapshot(),
      configuration: configuration)
  }

  func timeline(for configuration: SelectTaskIntent, in context: Context) async -> Timeline<LockScreenEntry> {
    // Intents and app syncs call reloadAllTimelines(), so a single entry
    // with a .never policy is enough.
    Timeline(
      entries: [await snapshot(for: configuration, in: context)],
      policy: .never)
  }
}

struct LockScreenTimerWidget: Widget {
  let kind = "com.jkgoingx.jkgoingx.lockScreen"

  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: kind, intent: SelectTaskIntent.self, provider: LockScreenProvider()
    ) { entry in
      LockScreenView(entry: entry)
    }
    .configurationDisplayName("JKGoingX")
    .description("Sayacı kilit ekranından başlat veya durdur.")
    .supportedFamilies([.accessoryRectangular, .accessoryCircular])
  }
}

struct LockScreenView: View {
  let entry: LockScreenEntry
  @Environment(\.widgetFamily) private var family

  private let peach = Color(red: 1, green: 0.62, blue: 0.37)

  var body: some View {
    if family == .accessoryCircular {
      circularView
    } else {
      rectangularView
    }
  }

  private var rectangularView: some View {
    let snapshot = entry.snapshot
    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        if let active = snapshot.active {
          Text(active.name).font(.headline).lineLimit(1)
          HStack(spacing: 6) {
            Text(SharedTimerStore.date(fromUtcMs: active.startedAtUtcMs), style: .timer)
              .font(.title3.monospacedDigit()).lineLimit(1)
            Text("· \(TimerFormat.duration(TimeInterval(active.previousMs) / 1000))")
              .font(.caption).opacity(0.75).lineLimit(1)
          }
        } else if let task = entry.resolvedStartTask {
          Text(task.name).font(.headline).lineLimit(1)
          Text(
            snapshot.stopped != nil && snapshot.stopped?.taskId == task.id
              ? "Durduruldu"
              : TimerFormat.duration(TimeInterval(task.previousMs) / 1000)
          )
          .font(.caption).opacity(0.75).lineLimit(1)
        } else {
          Text("JKGoingX").font(.headline).lineLimit(1)
          Text("Görev yok").font(.caption).opacity(0.75)
        }
      }
      Spacer(minLength: 6)
      if snapshot.active != nil {
        Button(intent: StopTimerIntentFromWidget()) {
          Label("Durdur", systemImage: "stop.fill")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(peach)
      } else if let task = entry.resolvedStartTask {
        Button(intent: StartTimerIntent(taskId: task.id)) {
          Label("Başlat", systemImage: "play.fill")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(peach)
      }
    }
    .padding(10)
  }

  private var circularView: some View {
    let snapshot = entry.snapshot
    return Group {
      if snapshot.active != nil {
        Button(intent: StopTimerIntentFromWidget()) {
          Image(systemName: "stop.fill").font(.title3)
        }
        .tint(peach)
      } else if let task = entry.resolvedStartTask {
        Button(intent: StartTimerIntent(taskId: task.id)) {
          Image(systemName: "play.fill").font(.title3)
        }
        .tint(peach)
      } else {
        Image(systemName: "timer")
      }
    }
  }
}

/// `StopTimerIntent` is a `LiveActivityIntent` (lock-screen card / Dynamic
/// Island). Home/lock-screen widgets use this plain `AppIntent` twin; both
/// funnel into the same stop action and queue entry.
struct StopTimerIntentFromWidget: AppIntent {
  static var title: LocalizedStringResource = "Durdur"
  static var openAppWhenRun = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await TimerLockActions.stopActive()
    return .result()
  }
}

// MARK: - iOS 18 Control Center / lock-screen shortcut control

@available(iOS 18.0, *)
struct TimerControlProvider: ControlValueProvider {
  var previewValue: Bool { false }

  func currentValue() async throws -> Bool {
    SharedTimerStore.loadSnapshot().active != nil
  }
}

@available(iOS 18.0, *)
struct TimerControlWidget: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(
      kind: "com.jkgoingx.jkgoingx.timerControl",
      provider: TimerControlProvider()
    ) { isOn in
      ControlWidgetToggle(isOn: isOn, action: SetTimerRunningIntent()) {
        Label(
          isOn ? "Durdur" : "Başlat",
          systemImage: isOn ? "stop.fill" : "play.fill")
      }
    }
    .displayName("JKGoingX")
    .description("Sayacı başlat veya durdur.")
  }
}
