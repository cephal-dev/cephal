import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Sync in the background (sync design §7.4, step 7): the plugins of the
    // background isolate, and the BGAppRefreshTask of
    // `lib/sync/background_sync.dart` (BackgroundSync.task), scheduled from
    // Dart while a device is paired.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "fr.cephal.cephal.sync",
      earliestBeginInSeconds: 900
    )
    // Task reminders (FR-3.22): show notifications while the app is open.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    // While a voice note is recorded (FR-9.7) the screen stays on: the
    // microphone is not used in the background.
    if let registrar = self.registrar(forPlugin: "CephalScreenAwake") {
      FlutterMethodChannel(name: "cephal/screen_awake", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          guard call.method == "keepOn" else {
            result(FlutterMethodNotImplemented)
            return
          }
          application.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
          result(nil)
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
