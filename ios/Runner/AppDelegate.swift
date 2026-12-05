import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications: FlutterAppDelegate forwards notification
    // presentation and tap callbacks (including the one that launched the
    // app) to the plugin. This never asks for permission.
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    DeviceChannel.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

/// The approved device channel (Phase 7, decision D6): the IANA time-zone id
/// and opening Billfern's notification settings. It takes no arguments and
/// returns nothing else.
enum DeviceChannel {
  static let name = "com.billfern.app/device"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.arguments == nil || call.arguments is NSNull else {
        result(FlutterError(code: "invalid_arguments", message: nil, details: nil))
        return
      }
      switch call.method {
      case "timeZoneId":
        // Pick up a zone changed while Billfern was running.
        NSTimeZone.resetSystemTimeZone()
        result(TimeZone.current.identifier)
      case "openNotificationSettings":
        openNotificationSettings(result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func openNotificationSettings(_ result: @escaping FlutterResult) {
    let address: String
    if #available(iOS 16.0, *) {
      address = UIApplication.openNotificationSettingsURLString
    } else {
      address = UIApplication.openSettingsURLString
    }
    guard let url = URL(string: address) else {
      result(false)
      return
    }
    UIApplication.shared.open(url, options: [:]) { opened in
      result(opened)
    }
  }
}
