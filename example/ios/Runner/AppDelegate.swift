import UIKit
import Flutter
import UserNotifications
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  /// Started here, not by SceneDelegate, so plugins still receive the launch callbacks.
  let flutterEngine = FlutterEngine(name: "main")

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // FlutterAppDelegate passes notification callbacks to plugins; flutter_upshot_plugin handles
    // taps on Upshot pushes (in every app state) and shows them in the foreground. The delegate
    // must be set before this method returns, or iOS does not deliver the tap that launched the
    // app. (The plugin also sets it when no delegate is set; this makes it explicit.)
    UNUserNotificationCenter.current().delegate = self
    flutterEngine.run()
    GeneratedPluginRegistrant.register(with: flutterEngine)
    if let registrar = flutterEngine.registrar(forPlugin: "UpshotExampleSession") {
      // Smoke test only: the session id the SDK stores for its app extensions, and closing an
      // Upshot web screen the way its own back button does (the SDK has no method for it).
      FlutterMethodChannel(name: "upshot_example/session", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          if call.method == "closeWebScreen" {
            // All of them: the SDK also keeps hidden ones ready, which ignore this.
            let webViews = Self.webViews()
            for webView in webViews {
              webView.evaluateJavaScript(
                "window.webkit.messageHandlers.upshot.postMessage({a: 'dismiss'}); 1")
            }
            return result(!webViews.isEmpty)
          }
          guard call.method == "sessionId" else { return result(FlutterMethodNotImplemented) }
          let suite = "group.\(Bundle.main.bundleIdentifier ?? "").Upshot"
          result(UserDefaults(suiteName: suite)?.string(forKey: "upshot_sessionId"))
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private static func webViews() -> [WKWebView] {
    func search(_ view: UIView) -> [WKWebView] {
      (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(search)
    }
    return UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }.flatMap(\.windows).flatMap(search)
  }
}

/// Apps built with the iOS 27 SDK must use scenes; iOS 27 stops them at launch otherwise.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene,
      let appDelegate = UIApplication.shared.delegate as? AppDelegate
    else { return }
    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = FlutterViewController(
      engine: appDelegate.flutterEngine, nibName: nil, bundle: nil)
    window.makeKeyAndVisible()
    self.window = window
    appDelegate.window = window  // some plugins look for it here
  }
}
