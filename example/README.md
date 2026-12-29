# Upshot Flutter sample app

A test app for `flutter_upshot_plugin`. It covers the same features as the native iOS and Android sample apps:

- **Actions:** request every activity type, by tag or by id.
- **Screens:** Fun Zone, user badges and the notification list.
- **Events:** page view, custom, timed, attribution and dispatch.
- **Users:** user profile, opt-outs and disabling a user.
- **Session:** init, terminate, timeouts and location.
- **Engagement data:** rewards, streaks and the notifications API.
- **Push:** permission, token and the payload of a tapped push.
- **Tutorials:** screens with widgets for an interactive tutorial or screen tip to point at.
- **Event log:** every `UpshotEvents` callback since launch.

The app ID and owner ID are in [lib/src/upshot_setup.dart](lib/src/upshot_setup.dart).

## Requirements

- Flutter 3.22 or later (Dart 3.4). The repo pins Flutter **3.32.0** with [FVM](https://fvm.app) (`.fvmrc` in the plugin root).
- **iOS:** Xcode, CocoaPods and an iOS 15.0+ simulator or device.
- **Android:**
  - Android SDK, with minSdk 24 and compileSdk 34 or later.
  - JDK 17. Gradle 8.12 does not run on JDK 25, the JDK bundled with recent Android Studio releases.
- **Web:** Chrome.

Without FVM, use `flutter` wherever these commands say `fvm flutter`.

## Setup (once)

Run from the plugin root:

```sh
fvm install                 # installs the Flutter version pinned in .fvmrc
cd example
fvm flutter pub get
```

## Run on iOS

The example uses a local `Upshot.xcframework` instead of the published `Upshot` pod. Link it before the first run, and again whenever the framework is rebuilt:

```sh
example/scripts/link-local-ios-sdk.sh [path/to/Upshot.xcframework]
```

Then:

```sh
cd example
open -a Simulator           # or connect an iPhone
fvm flutter devices         # find the simulator or device name/id
fvm flutter run -d "iPhone 16"   # a name or id from the list
```

`flutter run` runs `pod install` itself. If CocoaPods reports that its specs are out of date:

```sh
cd example/ios
pod install --repo-update
cd ..
```

> **Push on iOS:** use a physical device. Push also needs a signing team with the Push Notifications capability, set under *Signing & Capabilities* in `ios/Runner.xcworkspace`. Simulators do not get a device token.

To open the project in Xcode instead, open `ios/Runner.xcworkspace`, not the `.xcodeproj`.

## Run on Android

```sh
cd example
fvm flutter config --jdk-dir "<path to a JDK 17>"   # once; e.g. Android Studio's JBR 17
fvm flutter emulators --launch <emulator id>         # or connect a device
fvm flutter devices
fvm flutter run -d <device id>
```

To build an APK without running it:

```sh
fvm flutter build apk --debug
# build/app/outputs/flutter-apk/app-debug.apk
```

The Upshot Android SDK comes from JitPack (`com.github.upshot-git:upshottestrepo:2.2` by default). To build against a different SDK artifact, set it in `android/build.gradle.kts`:

```kotlin
extra["upshotAndroidSdk"] = "<group>:<artifact>:<version>"
```

> **Push on Android:**
> - Add your Firebase `google-services.json` to `android/app/`.
> - Apply the `com.google.gms.google-services` Gradle plugin.
> - Without them, everything else still works and the app simply gets no FCM token.

## Run on web

```sh
cd example
fvm flutter run -d chrome
```

`web/index.html` loads the Upshot JS SDK, which defines `window.upshot` and must load before the plugin can work on web. To serve a release build:

```sh
fvm flutter build web
# serve build/web with any static server, e.g.
python3 -m http.server 8080 --directory build/web
```

> **Push on web:**
> - The app initialises with `subscribePush: true`. The JS SDK then registers `web/upshot-service-worker.js` at `/`. That file is the one offered for download in the Upshot docs; replace it when you update the JS SDK. **Register for Push** asks the browser for permission.
> - `web/flutter_bootstrap.js` stops Flutter registering its own service worker, which would replace Upshot's at the same scope.
> - Push needs `localhost` or HTTPS. Allow notifications for the site in the browser.
> - If push stops working after you switch branches, unregister old workers in DevTools → Application → Service workers.

See [WEB_SUPPORT.md](../WEB_SUPPORT.md) for what each API does on web.

## Tests

```sh
cd example
fvm flutter analyze
fvm flutter test
```

## Smoke test

Open **Smoke test** in the example app, or run it unattended:

```bash
scripts/run_smoke_test.sh <device id>   # ids: fvm flutter devices
```

It calls every public method, sends the app to the background and back to check the session timeout, and
exits 1 if a check fails. It sends real events, overwrites the user's profile, disables a user it creates
and resets the local Upshot data, so use a test app.
