# Web support

On the web, `flutter_upshot_plugin` is backed by the Upshot JS SDK 2.0. The Dart API is the same as on iOS and Android: requests return `Future`s with the JS SDK's results, and the SDK's activity, deep-link and push events arrive through `FlutterUpshotPlugin.addListener`.

## How it works

`lib/flutter_upshot_web.dart` registers the web side of the plugin's platform channels (`flutter_upshot_plugin` and `flutter_upshot_plugin/events`) and calls `window.upshot`. `FlutterUpshotPlugin` therefore runs the same code on every platform, and there are no web branches in the public API.

- **Callbacks become Futures.** A JS callback completes the call's `Future`. Callbacks that never fire complete after 30 seconds: rewards and the notification list with a `PlatformException`, everything else with its empty result.
- **Window events become `UpshotEvents`.** The plugin listens for the JS SDK's `UpshotActivity…` window events and sends them in the native shape: `activityType` is the numeric `UpshotActivityType`, and the error `code` is an `UpshotActivityErrorCode`. The JS SDK's own string code is kept as `webCode`. Events raised before you listen are held and delivered to your first listener.
- **Waiting for the SDK.** If `window.upshot` isn't there yet, calls wait for the SDK's `upshotLoaded` event, for up to 20 seconds.

## Setup

Add the SDK to `web/index.html`, before Flutter starts:

```html
<script src="https://cdn.goupshot.com/<cdn-folder>/2.0/upshot.min.js"
        integrity="sha384-…" crossorigin="anonymous"></script>
<!-- ... -->
<script src="flutter_bootstrap.js" async></script>
```

Use the versioned `2.0` path. The SRI hash is published with the file (`upshot.min.js.sri.txt`).

Then initialise with options:

```dart
FlutterUpshotPlugin.initialiseUpshotUsingOptions({
  UpshotInitOptions.appId: 'YOUR_APP_ID',
  UpshotInitOptions.ownerId: 'YOUR_OWNER_ID',
  UpshotInitOptions.appuId: 'signed-in-user-id', // optional
  UpshotInitOptions.enableDebuglogs: true,
  // Web-only options, passed to upshot.init() under these names:
  'subscribePush': true,     // web push, see below
  'useLocalStorage': true,
  'buildVersion': '1.4.0',
});
```

## Web push

1. Download `upshot-service-worker.js` from the Upshot docs (*Push notifications → Web → Add the service worker*) and copy it into your project's `web/` folder. Flutter then serves it from the site root (`/upshot-service-worker.js`), which is where the SDK registers it. A service worker must come from your own origin, so it cannot be loaded from a CDN. If you already have a service worker, add `importScripts('/upshot-service-worker.js')` to it instead. To serve the worker from another path or scope, pass `UpshotServiceWorkerUrl` / `UpshotServiceWorkerScope` as init options.
   Flutter's own `flutter_service_worker.js` also registers at `/` and replaces Upshot's worker, because a scope holds only one service worker. To prevent this, add a `web/flutter_bootstrap.js` that loads the app without service worker settings:
   ```js
   {{flutter_js}}
   {{flutter_build_config}}
   _flutter.loader.load();
   ```
2. Initialise with `'subscribePush': true`, then call `FlutterUpshotPlugin.registerForPushNotifications()`. The browser asks for permission.
3. Taps are reported to Upshot by the JS SDK. The plugin sends each one to Dart as `UpshotEvents.pushPayload`, including the tap that opened the page.

`sendDeviceToken` and `displayNotification` do nothing on the web.

## Method mapping

| Dart | JS SDK 2.0 |
|---|---|
| `initialiseUpshotUsingOptions` | `init(params, callback)` → `authStatus` |
| `isAuthenticated` | result of the last `init` |
| `resetData` | `resetData()`; initialise again afterwards |
| `dispatchIntervalInSeconds(seconds)` | `DispatchTimeInterval` for the next `init` |
| `createPageViewEvent` | `createEvent('UpshotEventPageView', page)` |
| `createCustomEvent` | `createEventByName(name, data, isTimed)` |
| `setValueAndClose` / `closeEventForId` | `setDataAndCloseEvent` / `closeEventForID` |
| `dispatchEvents` | `dispatchTimedEvents()` (doesn't close timed events) |
| `setLocation` | `setLocation({latitude, longitude, city, state, country})` |
| `createLocationEvent` | `sendLocation({latitude, longitude})` (runs location rules) |
| `createAttributionEvent` | `createAttributionEvent` |
| `sendUserDetails` | `updateUserProfile`, with keys mapped (`appuID`→`appuid`, `day/month/year`→`dob`, …); `lat`/`lng` go to `setLocation` |
| `currentUserDetails` | `getCurrentProfile()` |
| `upshotUserId` / `upshotSDKVersion` | `getUserId()` / `version` |
| `disableUser` | `disableUser(callback)` |
| `showActivity(type, tag)` | `getActivity(type, tag)`; `any` (-1) becomes `'any'` |
| `showActivityWithId` | `getActivityById` |
| `removeTutorial` | `dismissAllActivities()` |
| `fetchInboxDetails` / `fetchUserBadges` | `fetchInboxInfo` / `getBadges` |
| `showUserBadgesScreen` / `showNotificationListScreen` / `showFunzoneScreen` | same names, with `onAction` / `onDismiss` → `webScreenAction` / `webScreenDidDismiss` |
| `getNotifications` | `getNotification(loadMore, limit, cb, filter, search, days)` |
| `getUnreadNotificationsCount` | `getUnreadNotificationsCount(type, days, cb)` |
| `updateNotificationReadStatus` | `updateNotificationReadStatus(ids, cb)` |
| `fetchStreaks` | `getStreak(success, failure)`; no records gives `{streakData: []}` |
| `fetchRewards` / `fetchRewardHistory` / `fetchRewardRules` | `getRewardStatus` / `getRewardHistory` / `getRewardDetails` |
| `redeemRewards(programId, redeemAmount, transactionValue, tag)` | `redeemRewards(programId, redeemValue, tag, transactionValue, …)` |
| `registerForPushNotifications` | `subscribePush()` |
| `sendPushClickDetails` | `pushClickEvent(payload)` |
| `terminate`, `setSessionTimeout`, `sendDeviceToken`, `displayNotification` | no-ops |

## Builds

The web implementation uses `dart:js_interop`, so it builds as JavaScript and as WebAssembly (`flutter build web --wasm`).
