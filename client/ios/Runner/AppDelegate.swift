import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import workmanager_apple

// The app uses the UIScene life cycle (#171): `Info.plist` names Flutter's
// `FlutterSceneDelegate`, which makes the window and the engine. Plugins and
// the app's own channels are registered once that engine exists, in
// `didInitializeImplicitFlutterEngine`; `self.window` is nil here.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Sync in the background (sync design §7.4, step 7): the plugins of the
    // background isolate, and the BGAppRefreshTask of
    // `lib/sync/background_sync.dart` (BackgroundSync.task), scheduled from
    // Dart while a device is paired. Registered before launch ends, as
    // BGTaskScheduler requires.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "fr.cephal.cephal.sync",
      earliestBeginInSeconds: 900
    )
    // Task reminders (FR-3.22): show notifications while the app is open.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // While a voice note is recorded (FR-9.7) the screen stays on: the
    // microphone is not used in the background.
    FlutterMethodChannel(
      name: "cephal/screen_awake",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "keepOn" else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
      result(nil)
    }
    // A password copied from the vault (FR-11.17): it leaves the clipboard by
    // itself, also once the app is left, and does not go to the user's other
    // devices.
    FlutterMethodChannel(
      name: "cephal/clipboard",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any]
      guard call.method == "copySecret", let text = args?["text"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      let seconds = args?["seconds"] as? Double ?? 30
      UIPasteboard.general.setItems(
        [[UTType.utf8PlainText.identifier: text]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(seconds)]
      )
      result(nil)
    }
    // The text of an image (FR-9.3), read away from the main thread.
    FlutterMethodChannel(
      name: "cephal/text_reader",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      guard let path = args?["path"] as? String else {
        result(FlutterError(code: "arguments", message: "No path", details: nil))
        return
      }
      let languages = args?["languages"] as? [String] ?? []
      DispatchQueue.global(qos: .utility).async {
        let answer: Any
        do {
          answer = try TextReader.read(path: path, languages: languages)
        } catch {
          answer = FlutterError(code: "unreadable", message: "\(error)", details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }
}
