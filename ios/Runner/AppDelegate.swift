import ActivityKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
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
    channel.setMethodCallHandler { call, result in
      guard call.method == "sync" else { result(FlutterMethodNotImplemented); return }
      Task { @MainActor in
        do {
          try await Self.syncActivity(call.arguments as? [String: Any])
          result(nil)
        } catch {
          result(FlutterError(code: "activity", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  @available(iOS 16.2, *)
  @MainActor
  private static func syncActivity(_ data: [String: Any]?) async throws {
    let id = data?["id"] as? String
    var current: Activity<TimerAttributes>?
    for activity in Activity<TimerAttributes>.activities {
      if activity.attributes.sessionID == id && current == nil {
        current = activity
      } else {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
    guard let id, let name = data?["name"] as? String,
          let start = data?["start"] as? NSNumber,
          let previous = data?["previous"] as? NSNumber,
          ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let state = TimerAttributes.ContentState(
      name: String(name.prefix(100)),
      start: Date(timeIntervalSince1970: start.doubleValue / 1000),
      previousSeconds: previous.doubleValue / 1000)
    let content = ActivityContent(state: state, staleDate: nil)
    if let current {
      if current.content.state != state { await current.update(content) }
    } else if UIApplication.shared.applicationState == .active {
      _ = try Activity.request(attributes: TimerAttributes(sessionID: id), content: content)
    }
  }
}
