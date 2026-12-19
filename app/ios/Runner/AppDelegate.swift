import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // a notification shown also while the app is open
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PushPlugin") {
      PushPlugin.register(with: registrar)
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  // Apple's answer comes here first: given to the plugin by hand, as the
  // scene-based engine does not always pass it on
  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    PushPlugin.shared?.gotToken(deviceToken)
  }

  override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    PushPlugin.shared?.failed(error)
  }
}

/// The phone's notification token for the app (owner 2026-12-19: «اشعار
/// طبيعي»): asks the permission, registers with Apple, gives the token.
class PushPlugin: NSObject, FlutterPlugin {
  static var shared: PushPlugin?
  private var pending: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "pharmamarche/push", binaryMessenger: registrar.messenger())
    let instance = PushPlugin()
    shared = instance
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func gotToken(_ deviceToken: Data) {
    pending?(deviceToken.map { String(format: "%02x", $0) }.joined())
    pending = nil
  }

  func failed(_ error: Error) {
    pending?(FlutterError(code: "register", message: error.localizedDescription, details: nil))
    pending = nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "token" else {
      result(FlutterMethodNotImplemented)
      return
    }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
      DispatchQueue.main.async {
        guard granted else {
          result(FlutterError(code: "denied", message: "notifications not allowed", details: nil))
          return
        }
        self.pending = result
        UIApplication.shared.registerForRemoteNotifications()
      }
    }
  }
}
