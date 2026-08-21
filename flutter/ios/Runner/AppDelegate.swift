import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var liveActivityChannel: FlutterMethodChannel?
  private var notificationSettingsChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.kitchenguard.kitchen_guard/live_activity",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    liveActivityChannel = channel

    let settingsChannel = FlutterMethodChannel(
      name: "com.kitchenguard.kitchen_guard/notification_settings",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    notificationSettingsChannel = settingsChannel
    settingsChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "openNotificationSettings":
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    channel.setMethodCallHandler { call, result in
      guard #available(iOS 16.1, *) else {
        result(FlutterError(
          code: "live_activity_unavailable",
          message: "Live Activities require iOS 16.1 or later.",
          details: nil
        ))
        return
      }

      switch call.method {
      case "show":
        guard
          let arguments = call.arguments as? [String: Any],
          let milliseconds = arguments["endsAt"] as? NSNumber
        else {
          result(FlutterError(
            code: "missing_end_time",
            message: "endsAt is required.",
            details: nil
          ))
          return
        }

        let endsAt = Date(timeIntervalSince1970: milliseconds.doubleValue / 1000)
        Task { @MainActor in
          do {
            try await KitchenGuardLiveActivityManager.show(endsAt: endsAt)
            result(nil)
          } catch {
            result(FlutterError(
              code: "live_activity_failed",
              message: error.localizedDescription,
              details: nil
            ))
          }
        }
      case "cancel":
        Task { @MainActor in
          await KitchenGuardLiveActivityManager.cancel()
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
