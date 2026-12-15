## 2.0.0

Targets the Upshot 2.0 native SDKs, with the same API as `react-native-upshotsdk` 1.0.

### Requirements

- Minimum is now Flutter 3.22 / Dart 3.4 (the interactive tutorial uses `PopScope.onPopInvokedWithResult`).
- Android: the plugin compiles against API 34 (override with `ext.compileSdkVersion`), and debug logging follows the host app's `debuggable` flag instead of the Flutter engine's build flag.

### New

- Every request/response method returns a `Future` with its result (the badges, Fun Zone, rewards, streaks and notification-list calls return `null` on failure).
- Events: `FlutterUpshotPlugin.addListener(UpshotEvents.x, handler)` / `on(UpshotEvents.x)`. Events raised before you listen (auth result, a push tap that cold-started the app) are delivered to your first listener.
- Web screens: `showUserBadgesScreen`, `showNotificationListScreen`, `showFunzoneScreen` (+ `webScreenDidAppear` / `webScreenDidDismiss`, and `webScreenAction` on Android).
- `filter` and `search` arguments for `getNotifications`, `isAuthenticated`, `resetData`, `getPushClickPayload`, `setSessionTimeout` (Android).
- `UpshotActivityType` adds `scratchCard` (19) and `generic` (-2); types newer than the plugin can be requested with `any` and a tag.
- `removeTutorial` now also closes a tutorial that is on screen, on both platforms.
- Interactive tutorials triggered by campaign rules use the latest `BuildContext` passed to any `show…` call or `setCurrentBuildContext`.
- Android: no `Application` subclass is required any more, and `UpshotApplication` is removed (apps that extended it should use the default Flutter `Application`; the SDK creates its own notification channel and handles zip extraction itself). Push-click deeplink info is read from the launch intent automatically.
- iOS: the APNs token is captured automatically and reported as `UpshotEvents.pushToken`. Callbacks no longer depend on the root view controller being a `FlutterViewController`.
- `setLocation(latitude, longitude, {city, state, country})`: the 2.0 SDKs never read device location; the app reports it.
- `UpshotEvents.activityError` now carries `{code, error, activityType, tag, activityId}` on every platform; `code` is one of the new `UpshotActivityErrorCode` constants.

### Push taps

- Android: the plugin's manifest now declares the tap receiver (`BKPushAction`) and the `BkPushActionReceiver` meta-data. Before, the SDK sent taps as a package broadcast that no receiver was registered for, so they never reached the plugin. The receiver no longer starts the app itself when the SDK already has (`BkPushLaunchActivity`), avoiding a background launch Android 10+ blocks.
- iOS: the plugin handles taps on Upshot pushes through `FlutterAppDelegate`'s notification forwarding, in every app state, including the tap that launches the app. It sets the notification-center delegate at registration when none is set, and shows Upshot pushes in the foreground.
- iOS and Android: a tap that arrives before the SDK has authenticated (a cold start) is reported to Upshot once authentication finishes (at most 15 s later). Before, the push's linked activity and its read status were lost.

### Web

- Rewritten for the Upshot JS SDK 2.0. The web implementation now serves the plugin's platform channels, so futures return the JS SDK's results and its activity, deep-link, web-screen and push events arrive through `addListener`. Before, most calls named JS functions that don't exist in 2.0 and returned placeholder values, and no events were delivered.
- Web screens, `resetData`, `setLocation`, `currentUserDetails` and web push (`subscribePush` init option + `registerForPushNotifications`) work on the web.
- Builds as JavaScript and as WebAssembly. See [WEB_SUPPORT.md](WEB_SUPPORT.md).

### Deprecated

- `bkFetchLocation` / `UpshotInitOptions.enableLocation`: ignored, with a debug warning. Use `setLocation`.

### Interactive Tutorial

- Removed the `webview_flutter` dependency: the tooltip description HTML is now rendered as native Flutter text, sized by Flutter itself (no native height round trip)
- Long descriptions scroll inside the tooltip instead of being clipped
- Fixed tutorials being blocked for the rest of the session after one arrived with no `BuildContext` or no elements
- Fixed later tutorials being dropped because the description-height handler replaced the tutorial handler on the internal channel

### Fixes

- `UpshotAttribution.utmSource` / `utmMedium` / `utmCampaign` now send `utm_source` / `utm_medium` / `utm_campaign`, the keys the SDKs read.
- `UpshotGender.reset` is 4 and `UpshotMaritalStatus.reset` is 6 (iOS values); Android maps them to its own reset value.
- Android: `createLocationEvent` no longer fails with a ClassCastException; `updateNotificationReadStatus` and `fetchStreaks` no longer fall through into other calls; `disableUser` reports its result.
- Android: `fetchStreaks` returns `{streakData: [...]}` like iOS; it used to nest the SDK's whole payload (`streakData.streakData`).
- iOS: builds against the 2.0 SDK (`currentUserDetails` is asynchronous, `BKFetchLocation` and `BKUserInfo.location` were removed); `updateNotificationReadStatus` uses the multi-id API.

### Removed

- Native UI customization (`UpshotInitOptions.enableCustomization`, theme JSON assets, `setFontStyles`). Style actions on the Upshot dashboard.
- `showInboxScreen(Map)` and `UpshotInboxScreenConfig`. Use `showNotificationListScreen()`; the screen is configured on the Upshot dashboard.
- Native → Dart callbacks on the `flutter_upshot_plugin` method channel (`upshotAuthenticationStatus`, `upshotRewardsResponse`, …). Use the returned `Future`s and `addListener`.

### Migrating from 1.x

| 1.x | 2.0 |
|---|---|
| `MethodChannel('flutter_upshot_plugin').setMethodCallHandler(...)` | `FlutterUpshotPlugin.addListener(UpshotEvents.…, handler)` and `await` the calls below |
| `upshotAuthenticationStatus` | `UpshotEvents.authStatus` → `{status: bool, error}` |
| `upshotActivityDeeplink` | `UpshotEvents.deepLink` |
| `upshotActivityDidAppear` / `DidDismiss` / `Skip` / `Error` | `UpshotEvents.activityDidAppear` / … |
| `onUpshotPushClick` | `UpshotEvents.onPushClickInfo` |
| `upshotPushToken` | `UpshotEvents.pushToken` |
| `sendUserDetails(map)` → `upshotProfileUpdatingStatus` | `await sendUserDetails(map)` |
| `currentUserDetails()` → `upshotCurrentUserDetails` | `await currentUserDetails()` |
| `upshotUserId()` / `upshotSDKVersion()` | `await upshotUserId()` / `await upshotSDKVersion()` |
| `dispatchEvents(timed)` | `await dispatchEvents(timed)` |
| `fetchUserBadges()` → `upshotBadgesData` | `await fetchUserBadges()` |
| `fetchInboxDetails()` → `upshotCampaignDetails` | `await fetchInboxDetails()` |
| `fetchRewards()` / `fetchRewardHistory()` / `fetchRewardRules()` | `await fetchRewards()` / `fetchRewardHistory()` / `fetchRewardRules()` |
| `redeemRewards(id, redeemAmount, transactionValue, tag)` | `await redeemRewards(id, redeemAmount, transactionValue, tag)` |
| `getNotifications(loadMore, limit, days)` → `upshotGetNotifications` | `await getNotifications(loadMore, limit, days)`; optional `filter:` and `search:` |
| `getUnreadNotificationsCount(type, days)` → `upshotUnreadNotificationsCount` | `await getUnreadNotificationsCount(type, days)` |
| `updateNotificationReadStatus(id)` → `updateNotificationReadStatus` | `await updateNotificationReadStatus(id)` |
| `fetchStreaks()` → `upshotStreakResponse` | `await fetchStreaks()` |
| `disableUser()` → `upshotUserStateCompletion` | `await disableUser()` |

Method names and arguments are the same as in 1.x. Results that used to arrive on the channel are now the returned `Future`s. The `fetch…` methods, `redeemRewards` and `getNotifications` never throw: a failed request returns `null`.

Setup: Android minSdk 24; iOS 13.4. The Android SDK defaults to `com.github.Upshot-AI:upshot-android-sdk:v2.0.0x` and can be pinned with `ext.upshotAndroidSdk` in the app's `android/build.gradle`.

## 1.3.0

### Web Platform Support

- ✨ **NEW:** Added complete web platform support
- 🌐 Web implementation using JavaScript interop with Upshot JS SDK
- 🔔 Web push notifications support via service worker
- 📱 Same API across iOS, Android, and Web platforms
- 🚀 CDN-based JS library loading for optimal performance
- ✅ All features supported: events, user management, activities, rewards, inbox, notifications

### Technical Changes

- Added `lib/flutter_upshot_web.dart` for web-specific implementation
- Added `lib/flutter_upshot_platform.dart` stub for non-web platforms
- Updated `lib/flutter_upshot_plugin.dart` with conditional imports for platform detection
- Added `flutter_web_plugins` dependency for web support
- Updated minimum SDK version to 3.3.0 for modern JS interop
- Added service worker template for web push notifications
- Registered web platform in `pubspec.yaml`

### Documentation

- Added comprehensive `WEB_SUPPORT.md` documentation
- Included setup instructions, usage examples, and troubleshooting guide
- Documented platform-specific differences and browser compatibility

### Migration

- **No breaking changes** - Existing iOS/Android code works without modifications
- Web support is opt-in by deploying to web platform
- See `WEB_SUPPORT.md` for web-specific setup instructions

## 1.2.2

- Initial release with iOS and Android support
- Analytics and event tracking
- User management and authentication
- Activities (surveys, polls, tutorials, ratings, trivia)
- Rewards and badges system
- Inbox and notifications
- Push notification support
