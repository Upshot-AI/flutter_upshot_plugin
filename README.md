# flutter_upshot_plugin

Upshot.ai is an analytics and customer engagement platform. This plugin captures analytics, tracks events, shows in-app activities (surveys, polls, tutorials, ratings, trivia, games) and handles push notifications, with one Dart API for iOS, Android and the web.

| Platform | Backed by |
|---|---|
| iOS | Upshot iOS SDK 2.0 |
| Android | Upshot Android SDK 2.0 |
| Web | Upshot JS SDK 2.0 (`window.upshot`) |

## Installation

```yaml
dependencies:
  flutter_upshot_plugin: ^2.0.0
```

## Setup

### iOS

Push notifications need the Push Notifications capability (`aps-environment` entitlement). Set the notification-center delegate in `AppDelegate` before `didFinishLaunching` returns; iOS only delivers the tap that launched the app to a delegate that is already set:

```swift
import UIKit
import Flutter
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
```

`FlutterAppDelegate` passes notification callbacks to plugins. The plugin handles taps on Upshot pushes (those with `bk_mdata`) in every app state, and shows Upshot pushes while the app is in the foreground. Other notifications are left to the plugins they belong to. The plugin also sets this delegate itself when none is set, but setting it explicitly is the reliable option.

### Android

The plugin's manifest already declares the push-tap receiver and `POST_NOTIFICATIONS`. In your app's `AndroidManifest.xml`, inside `<application>`:

```xml
<!-- Renders Upshot pushes and forwards FCM tokens (needs Firebase: google-services.json
     and the com.google.gms.google-services Gradle plugin). If the app already has a
     FirebaseMessagingService, call FlutterUpshotPlugin.showUpshotPush(context, bundle) and
     FlutterUpshotPlugin.sendRegistrationToServer(token) from it instead. -->
<service
    android:name="com.upshot.flutter_upshot_plugin.UpshotFirebaseMessagingService"
    android:exported="false">
    <intent-filter>
        <action android:name="com.google.firebase.MESSAGING_EVENT" />
    </intent-filter>
</service>

<!-- Recommended: the Activity the SDK opens on a tap. Without it the app is opened from a
     broadcast receiver, a background launch Android 10+ can block. -->
<meta-data
    android:name="BkPushLaunchActivity"
    android:value="com.example.app.MainActivity" />

<!-- Optional: show Upshot pushes while the app is in the foreground. -->
<meta-data
    android:name="UpshotAllowForegroundPush"
    android:value="true" />
```

### Web

Load the Upshot JS SDK 2.0 in `web/index.html`, from the versioned `2.0` path on your Upshot CDN:

```html
<head>
  ...
  <script src="https://cdn.goupshot.com/<cdn-folder>/2.0/upshot.min.js"
          integrity="sha384-…" crossorigin="anonymous"></script>
</head>
```

Calls made before the script has loaded wait for it, for up to 20 seconds. See [WEB_SUPPORT.md](WEB_SUPPORT.md) for web push and the web-only options.

## Usage

### Initialisation

```dart
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

FlutterUpshotPlugin.addListener(UpshotEvents.authStatus, (event) {
  print('Upshot authenticated: ${event['status']} ${event['error']}');
});

FlutterUpshotPlugin.initialiseUpshotUsingOptions({
  UpshotInitOptions.appId: 'YOUR_APP_ID',
  UpshotInitOptions.ownerId: 'YOUR_OWNER_ID',
  UpshotInitOptions.appuId: 'signed-in-user-id', // optional
  UpshotInitOptions.enableDebuglogs: true,
});
```

### Events

```dart
await FlutterUpshotPlugin.createPageViewEvent('home_screen');
final eventId = await FlutterUpshotPlugin.createCustomEvent(
    'product_viewed', {'product_id': '12345', 'price': 99.99}, false);
```

### User profile and location

```dart
await FlutterUpshotPlugin.sendUserDetails({
  UpshotProfileAttributes.email: 'user@example.com',
  UpshotProfileAttributes.firstName: 'John',
  'plan': 'gold', // any other key is a custom attribute
});

// The SDKs do not read device location. Read it yourself (for example with the
// geolocator package) and report it; city, state and country are optional.
FlutterUpshotPlugin.setLocation(17.385, 78.486, city: 'Hyderabad', country: 'India');
```

### Activities

```dart
FlutterUpshotPlugin.showActivity(UpshotActivityType.survey, 'welcome', context);
FlutterUpshotPlugin.showActivityWithId('activity_123');

FlutterUpshotPlugin.addListener(UpshotEvents.activityError, (event) {
  // {code, error, activityType, tag, activityId}; code is an UpshotActivityErrorCode.
  if (event['code'] == UpshotActivityErrorCode.notFound) { /* … */ }
});
FlutterUpshotPlugin.addListener(UpshotEvents.deepLink, (event) { /* route the user */ });
```

### Push notifications

```dart
FlutterUpshotPlugin.registerForPushNotifications();

FlutterUpshotPlugin.addListener(UpshotEvents.pushPayload, (event) {
  final payload = event['payload']; // the tapped push
});
```

Taps are delivered in every app state: foreground, background, and a cold start from a killed app. A tap that arrives before you listen is held and delivered to your first listener. A tap that arrives before the SDK has authenticated (a cold start) is reported to Upshot once authentication finishes (at most 15 s later), so the push's linked activity is shown and the message is marked read.

You don't need to call `sendPushClickDetails` for Upshot pushes the plugin receives. Use it only for taps the plugin can't see. On iOS, the same tap reported twice within 10 s is counted once.

## Events

Subscribe with `FlutterUpshotPlugin.addListener(name, handler)` or `FlutterUpshotPlugin.on(name)`. The names are in `UpshotEvents`:

| Event | Body |
|---|---|
| `authStatus` | `{status, error}` |
| `activityWillAppear` / `activityDidAppear` / `activityDidDismiss` / `activitySkip` | `{activityType}` |
| `activityError` | `{code, error, activityType, tag, activityId}` (web adds `webCode`) |
| `deepLink` | `{deepLink}` or `{deepLink_keyValue: {…}}`, plus `activityType` |
| `pushToken` | `{token}` (iOS, Android) |
| `pushPayload` | `{payload}` |
| `onPushClickInfo` | `{payload}`: a push button or image deep link |
| `webScreenDidAppear` / `webScreenDidDismiss` | `{screen}` |
| `webScreenAction` | `{screen, action, payload}` (Android, web) |
| `campaignDetailsLoaded` | `{}` (iOS, Android) |

## Platform differences

| | iOS / Android | Web |
|---|---|---|
| Activities, web screens | native SDK views | JS SDK overlays |
| Interactive tutorials | rendered by the plugin in Flutter | rendered by the JS SDK |
| Push | APNs / FCM | Web Push through `upshot-service-worker.js` |
| `terminate`, `setSessionTimeout`, `sendDeviceToken`, `displayNotification` | supported (some Android only) | no-ops; the JS SDK manages the session and push itself |
| `currentUserDetails` | from the SDK | the profile stored by the JS SDK |

## Deprecated

- `bkFetchLocation` / `UpshotInitOptions.enableLocation`: the 2.0 SDKs never read device location, so these are ignored (with a debug warning). Use `setLocation`.
- Method names are unchanged from 1.x. See the [CHANGELOG](CHANGELOG.md#migrating-from-1x) for how results are now delivered.

## Requirements

- Dart ≥ 3.4, Flutter ≥ 3.22
- iOS 13.4+
- Android API 24+ (`minSdk 24`)
- Android push is optional. Firebase (`google-services.json` and the `com.google.gms.google-services` Gradle plugin) is needed only if your app uses push; without it the SDK runs normally and just gets no device token. The plugin bundles `firebase-messaging` 24.0.0 (override with `firebaseMessagingVersion`).
- Web: browsers supported by the Upshot JS SDK 2.0. Builds as JavaScript or WebAssembly (`flutter build web --wasm`).

## License

See [LICENSE](LICENSE).
