// ignore_for_file: use_build_context_synchronously
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flutter_upshot_method_channel.dart';
import 'upshot_constants.dart';
import 'upshot_events.dart';

export 'show_tutorial/services/upshot_keys.dart';
export 'upshot_constants.dart';

/// Upshot SDK for Flutter.
///
/// Request/response methods return a `Future`. The badges, Fun Zone, rewards,
/// streaks and notification-list futures complete with `null` on failure.
/// Everything the SDK reports on its own (auth result, deep links, push taps,
/// activity lifecycle) arrives through [addListener]; see [UpshotEvents].
class FlutterUpshotPlugin {
  static const MethodChannel _channel = MethodChannel('flutter_upshot_plugin');

  static final UpshotEventHub _events = UpshotEventHub.instance;

  // ---------------------------------------------------------------- init

  /// Initialises Upshot. The result arrives as [UpshotEvents.authStatus].
  /// Accepts the [UpshotInitOptions] keys or the 2.0 keys
  /// (`bkApplicationID`, `bkApplicationOwnerID`, `bkExceptionHandler`,
  /// `bkEnableDebugLogs`, `bkStorageAppMemory`, `appuid`).
  /// `bkFetchLocation` / `enableLocation` are deprecated and ignored: the SDK
  /// no longer reads device location; report it with [setLocation].
  /// Calling again with a different `appuid` re-initialises the SDK.
  static void initialiseUpshotUsingOptions(Map options) {
    _start();
    _channel.invokeMethod(
        'initializeUpshotUsingOptions', _initOptions(options));
  }

  static void terminate() {
    _channel.invokeMethod('terminate');
  }

  /// [seconds] between 10 and 120.
  static void dispatchIntervalInSeconds(int interval) {
    _channel.invokeMethod('setDispatchInterval', interval);
  }

  /// Inactivity window after which a backgrounded session expires.
  /// [milliseconds] is clamped to 30 000–1 800 000; default 30 000.
  static void setSessionTimeout(int milliseconds) {
    _channel.invokeMethod('setSessionTimeout', milliseconds);
  }

  static Future<bool> isAuthenticated() async {
    return await _channel.invokeMethod<bool>('isAuthenticated') ?? false;
  }

  /// Clears all locally stored Upshot data (events, session, user id, appuid,
  /// profile, campaigns, push token) and stops the SDK. Call
  /// [initialiseUpshotUsingOptions] again to start as a fresh install, then
  /// send the appuid and push token again.
  ///
  /// Initialising with a different app id or owner id does the same reset
  /// automatically.
  static void resetData() {
    _channel.invokeMethod('resetData');
  }

  // -------------------------------------------------------------- events

  static Future<String?> createPageViewEvent(String pageName) async {
    return _channel.invokeMethod<String>('createPageViewEvent', pageName);
  }

  static Future<String?> createCustomEvent(
      String eventName, Map data, bool isTimed) async {
    return _channel.invokeMethod<String>('createCustomEvent',
        {'eventName': eventName, 'payload': data, 'isTimed': isTimed});
  }

  /// Adds [data] to the timed event [eventId] and closes it.
  static void setValueAndClose(String eventId, Map data) {
    _channel.invokeMethod(
        'setValueAndClose', {'eventId': eventId, 'payload': data});
  }

  static void closeEventForId(String eventId) {
    _channel.invokeMethod('closeEventForId', eventId);
  }

  static Future<bool> dispatchEvents(bool timedEvents) async {
    return await _channel.invokeMethod<bool>(
            'dispatchEventsWithTimedEvents', timedEvents) ??
        false;
  }

  /// Sets the user's location: stored on the profile and used for
  /// location-targeted activities. [city], [state] and [country] are optional.
  /// Replaces the removed `bkFetchLocation` init option; the app reads the
  /// device location itself (for example with the geolocator package).
  static void setLocation(double latitude, double longitude,
      {String? city, String? state, String? country}) {
    _channel.invokeMethod('setLocation', {
      'latitude': latitude,
      'longitude': longitude,
      'city': city,
      'state': state,
      'country': country,
    });
  }

  static void createLocationEvent(double latitude, double longitude) {
    _channel.invokeMethod(
        'createLocationEvent', {'latitude': latitude, 'longitude': longitude});
  }

  /// Keys in [UpshotAttribution].
  static Future<String?> createAttributionEvent(Map payload) async {
    return _channel.invokeMethod<String>('createAttributionEvent', payload);
  }

  // ---------------------------------------------------------------- user

  /// Keys in [UpshotProfileAttributes]; any other key is a custom attribute.
  /// Use [UpshotGender] / [UpshotMaritalStatus] for those fields.
  static Future<bool> sendUserDetails(Map data) async {
    return await _channel.invokeMethod<bool>('setUserProfile', data) ?? false;
  }

  static Future<Map<String, dynamic>> currentUserDetails() async {
    return _map(await _channel.invokeMethod('getUserDetails'));
  }

  static Future<String?> upshotUserId() async {
    return _channel.invokeMethod<String>('getUserId');
  }

  /// Native SDK version.
  static Future<String?> upshotSDKVersion() async {
    return _channel.invokeMethod<String>('getSDKVersion');
  }

  /// Signs the current user out of Upshot (clears `appuID`).
  static Future<bool> sendLogoutDetails() async {
    return sendUserDetails({UpshotProfileAttributes.appuID: ''});
  }

  /// Disables (GDPR delete) the current user. Returns `false` when the request
  /// failed or, on Android, when the SDK is not authenticated yet.
  static Future<bool> disableUser() async {
    return await _channel.invokeMethod<bool>('disableUser') ?? false;
  }

  // ---------------------------------------------------------- activities

  /// [type] is one of [UpshotActivityType]; use [UpshotActivityType.any] with
  /// a tag for types newer than this plugin. [context] is where an interactive
  /// tutorial is shown, if one is delivered.
  static void showActivity(int type, String tag, [BuildContext? context]) {
    _start(context);
    _channel.invokeMethod('showActivityWithType', {'type': type, 'tag': tag});
  }

  static void showActivityWithId(String activityId, [BuildContext? context]) {
    _start(context);
    _channel.invokeMethod('showActivityWithId', activityId);
  }

  /// Closes the interactive tutorial if one is showing.
  static void removeTutorial() {
    UpshotMethodChannelInternal.dismissTutorial();
    _channel.invokeMethod('removeTutorials');
  }

  /// Context used for interactive tutorials triggered by campaign rules
  /// rather than by a `show…` call. The latest context passed anywhere wins.
  static void setCurrentBuildContext(BuildContext? context) {
    UpshotMethodChannelInternal.attach(context: context);
  }

  /// Fun Zone list: `{status, source_url, config, data: [{name, activities}]}`.
  static Future<Map<String, dynamic>?> fetchInboxDetails() =>
      _quiet(_channel.invokeMethod('fetchInboxInfo').then(_map));

  /// `{status, source_url, config, data: {active_list, inactive_list}}`.
  static Future<Map<String, dynamic>?> fetchUserBadges() =>
      _quiet(_channel.invokeMethod('getUserBadges').then(_map));

  // --------------------------------------------------------- web screens
  // Full-screen and server-configured. They report
  // UpshotEvents.webScreenDidAppear / webScreenDidDismiss.

  static void showUserBadgesScreen() =>
      _channel.invokeMethod('showUserBadgesScreen');

  static void showNotificationListScreen() =>
      _channel.invokeMethod('showNotificationListScreen');

  static void showFunzoneScreen() => _channel.invokeMethod('showFunzoneScreen');

  // ---------------------------------------------------------------- push

  /// Asks for notification permission (iOS; Android 13+) and registers for
  /// remote notifications.
  static void registerForPushNotifications() {
    _channel.invokeMethod('registerForPush');
  }

  static void sendDeviceToken(String token) {
    _channel.invokeMethod('sendDeviceToken', token);
  }

  /// Reports a push tap to Upshot (e.g. from firebase_messaging's
  /// `onMessageOpenedApp`).
  static void sendPushClickDetails(Map data) {
    _start();
    _channel.invokeMethod('sendPushDataToUpshot', data);
  }

  /// Android only: renders an Upshot push from a data message.
  static void displayNotification(Map data) {
    _channel.invokeMethod('displayNotification', data);
  }

  /// Last tapped push payload, cleared once read; null if there is none.
  static Future<Map<String, dynamic>?> getPushClickPayload() async {
    return upshotStringKeyedMap(
        await _channel.invokeMethod('getPushClickPayload'));
  }

  // --------------------------------------------------- notification list

  /// [loadMore] `false` fetches from the start, `true` the next page.
  /// [filter] is `all`, `read` or `unread`.
  static Future<List<Map<String, dynamic>>?> getNotifications(
      bool loadMore, int limit, int fromLastDays,
      {String? filter, String? search}) {
    return _quiet(_channel.invokeMethod('getNotificationList', {
      'limit': limit,
      'loadMore': loadMore,
      'fromLastDays': fromLastDays,
      'filter': filter ?? '',
      'search': search ?? '',
    }).then((result) => result is List
        ? result
            .map(upshotStringKeyedMap)
            .whereType<Map<String, dynamic>>()
            .toList()
        : <Map<String, dynamic>>[]));
  }

  /// [inboxType] is one of [UpshotInboxType].
  static Future<int> getUnreadNotificationsCount(
      int inboxType, int fromLastDays) async {
    return await _channel.invokeMethod<int>('getUnreadNotificationsCount',
            {'inboxType': inboxType, 'fromLastDays': fromLastDays}) ??
        0;
  }

  /// `{status: bool, error: String}`.
  static Future<Map<String, dynamic>> updateNotificationReadStatus(
      String notificationId) async {
    return _map(await _channel.invokeMethod(
        'updateNotificationReadStatus', notificationId));
  }

  // ----------------------------------------------------- streaks/rewards

  /// `{streakData: [...]}`.
  static Future<Map<String, dynamic>?> fetchStreaks() =>
      _quiet(_channel.invokeMethod('getStreaksData').then(_map));

  static Future<Map<String, dynamic>?> fetchRewards() =>
      _quiet(_channel.invokeMethod('getRewardsList').then(_map));

  /// [transactionType] is one of [UpshotRewardHistory].
  static Future<Map<String, dynamic>?> fetchRewardHistory(
          String programId, int transactionType) =>
      _quiet(_channel.invokeMethod('getRewardHistoryForProgram',
          {'programId': programId, 'historyType': transactionType}).then(_map));

  static Future<Map<String, dynamic>?> fetchRewardRules(String programId) =>
      _quiet(_channel
          .invokeMethod('getRewardRulesForProgram', programId)
          .then(_map));

  static Future<Map<String, dynamic>?> redeemRewards(String programId,
          int redeemAmount, int transactionValue, String tag) =>
      _quiet(_channel.invokeMethod('redeemRewardsForProgram', {
        'programId': programId,
        'transactionValue': transactionValue,
        'redeemValue': redeemAmount,
        'tag': tag,
      }).then(_map));

  // ----------------------------------------------------------- listeners

  /// Calls [handler] for every [eventName] event (one of [UpshotEvents]).
  /// Events raised before the first listener for that name are delivered to
  /// it. Cancel the returned subscription to stop listening.
  static StreamSubscription<Map<String, dynamic>> addListener(
      String eventName, void Function(Map<String, dynamic> event) handler) {
    return _events.stream(eventName).listen(handler);
  }

  /// [eventName] events as a stream; see [addListener].
  static Stream<Map<String, dynamic>> on(String eventName) =>
      _events.stream(eventName);

  /// Ends every subscription to [eventName].
  static void removeEventListener(String eventName) =>
      _events.removeAll(eventName);

  // ------------------------------------------------------------- helpers

  /// Starts event delivery and the tutorial channel; called by every entry
  /// point that can lead to an event or a tutorial.
  static void _start([BuildContext? context]) {
    _events.ensureListening();
    UpshotMethodChannelInternal.attach(context: context);
  }

  static Map<String, dynamic> _map(Object? value) =>
      upshotStringKeyedMap(value) ?? <String, dynamic>{};

  /// 1.x callers do not await these; a failure is logged and returns null.
  static Future<T?> _quiet<T>(Future<T> future) =>
      future.then<T?>((value) => value).catchError((Object error) {
        debugPrint('[Upshot] $error');
        return null;
      });

  static const _initKeyAliases = {
    'appId': 'bkApplicationID',
    'ownerId': 'bkApplicationOwnerID',
    'enableCrashlogs': 'bkExceptionHandler',
    'enableDebuglogs': 'bkEnableDebugLogs',
    'enableExternalStorage': 'bkStorageAppMemory',
  };

  static const _removedInitKeys = {'bkFetchLocation', 'enableLocation'};

  /// Accepts the pre-2.0 keys and the 2.0 keys; returns the 2.0 keys.
  static Map<String, dynamic> _initOptions(Map options) {
    final result = <String, dynamic>{};
    options.forEach((key, value) {
      final name = key.toString();
      if (_removedInitKeys.contains(name)) {
        debugPrint('[Upshot] "$name" is deprecated and ignored: the SDK no '
            'longer reads device location. Use FlutterUpshotPlugin.setLocation().');
        return;
      }
      result[_initKeyAliases[name] ?? name] = value;
    });
    return result;
  }
}
