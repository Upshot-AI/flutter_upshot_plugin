import UIKit
import Flutter
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // FlutterAppDelegate passes notification callbacks to plugins; flutter_upshot_plugin handles
    // taps on Upshot pushes (in every app state) and shows them in the foreground. The delegate
    // must be set before this method returns, or iOS does not deliver the tap that launched the
    // app. (The plugin also sets it when no delegate is set; this makes it explicit.)
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
