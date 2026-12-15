import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'upshot_constants.dart';

/// Web implementation of the plugin, backed by the Upshot JS SDK 2.0
/// (`window.upshot`, loaded by the app's `web/index.html`).
///
/// It serves the same platform channels as the iOS and Android plugins:
/// `flutter_upshot_plugin` (method calls) and `flutter_upshot_plugin/events`
/// (the [UpshotEvents] stream). `FlutterUpshotPlugin` therefore runs the same
/// code on every platform, and futures complete with the JS SDK's results.
class FlutterUpshotWeb {
  FlutterUpshotWeb._();

  static const _errorCode = 'E_UPSHOT';
  static const _maxPendingPerEvent = 20;

  /// How long to wait for `window.upshot` before giving up on a call.
  static const _sdkLoadTimeout = Duration(seconds: 20);

  /// Callbacks that never fire (a request the SDK dropped) complete with this.
  static const _callbackTimeout = Duration(seconds: 30);

  late final _events =
      StreamController<Object?>.broadcast(onListen: _flushPendingEvents);
  final _pendingEvents = <String, List<Object?>>{};

  bool _authenticated = false;
  // Bumped by every init and resetData: a callback of an init that was
  // replaced (e.g. by an init with another app id) is ignored, so only the
  // latest init reports authStatus - as on iOS and Android.
  int _initGeneration = 0;
  bool _windowListenersAdded = false;
  int? _dispatchIntervalMs;
  Map<String, dynamic>? _lastPushClickPayload;

  static void registerWith(Registrar registrar) {
    final plugin = FlutterUpshotWeb._();
    MethodChannel('flutter_upshot_plugin', const StandardMethodCodec(), registrar)
        .setMethodCallHandler(plugin._handle);
    PluginEventChannel<Object?>('flutter_upshot_plugin/events',
            const StandardMethodCodec(), registrar)
        .setController(plugin._events);
  }

  /// Events raised before Dart listens are kept (up to [_maxPendingPerEvent]
  /// per name) and delivered when it does, as the native plugins do.
  void _flushPendingEvents() {
    scheduleMicrotask(() {
      final pending = Map.of(_pendingEvents);
      _pendingEvents.clear();
      for (final messages in pending.values) {
        messages.forEach(_events.add);
      }
    });
  }

  void _emit(String event, Map<String, Object?> body) {
    final message = {'event': event, 'body': body};
    if (_events.hasListener) {
      _events.add(message);
      return;
    }
    final queue = _pendingEvents.putIfAbsent(event, () => []);
    if (queue.length >= _maxPendingPerEvent) {
      queue.removeAt(0);
    }
    queue.add(message);
  }

  // ------------------------------------------------------------ method calls

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments;
    final map = args is Map ? args : const {};
    switch (call.method) {
      // Initialisation
      case 'initializeUpshotUsingOptions':
        await _init(map);
        return null;
      case 'terminate':
        // The JS SDK manages its session from page visibility.
        return null;
      case 'setSessionTimeout':
        if (args is num) {
          await _call('setSessionTimeout', [args.toJS]);
        }
        return null;
      case 'setDispatchInterval':
        // Read by the next init; the JS SDK takes it as an init option.
        if (args is num) {
          _dispatchIntervalMs = (args * 1000).round();
        }
        return null;
      case 'isAuthenticated':
        return _authenticated;
      case 'resetData':
        _initGeneration++;
        await _call('resetData');
        _authenticated = false;
        return null;

      // Events
      case 'createPageViewEvent':
        if (args is! String || args.isEmpty) return null;
        return _string(
            await _call('createEvent', ['UpshotEventPageView'.toJS, args.toJS]));
      case 'createCustomEvent':
        final name = map['eventName'];
        if (name is! String || name.isEmpty) return null;
        return _string(await _call('createEventByName', [
          name.toJS,
          _jsify(map['payload'] ?? const {}),
          (map['isTimed'] == true).toJS,
        ]));
      case 'setValueAndClose':
        final eventId = map['eventId'];
        if (eventId is String && eventId.isNotEmpty) {
          await _call('setDataAndCloseEvent',
              [eventId.toJS, _jsify(map['payload'] ?? const {})]);
        }
        return null;
      case 'closeEventForId':
        if (args is String && args.isNotEmpty) {
          await _call('closeEventForID', [args.toJS]);
        }
        return null;
      case 'dispatchEventsWithTimedEvents':
        // The JS SDK sends queued events now; it never closes timed events.
        if (!await _has('dispatchTimedEvents')) return false;
        await _call('dispatchTimedEvents');
        return true;
      case 'createLocationEvent':
        // Runs location rules (geofences); it does not update the profile.
        await _call('sendLocation', [
          _jsify({
            'latitude': _double(map['latitude']),
            'longitude': _double(map['longitude']),
          })
        ]);
        return null;
      case 'setLocation':
        final latitude = _double(map['latitude']);
        final longitude = _double(map['longitude']);
        if (latitude == null || longitude == null) {
          throw PlatformException(
              code: _errorCode, message: 'latitude and longitude are required');
        }
        await _setLocation(latitude, longitude, map['city'], map['state'],
            map['country']);
        return null;
      case 'createAttributionEvent':
        if (map.isEmpty) return null;
        return _string(await _call('createAttributionEvent', [_jsify(map)]));

      // User profile
      case 'setUserProfile':
        return _setUserProfile(map);
      case 'getUserDetails':
        final profile = _dart(await _call('getCurrentProfile'));
        return profile is Map ? profile : <String, Object?>{};
      case 'getUserId':
        return _string(await _call('getUserId')) ?? '';
      case 'getSDKVersion':
        final sdk = await _sdk();
        return sdk == null ? '' : _string(sdk['version']) ?? '';
      case 'disableUser':
        return _callback<bool>('disableUser', (complete) => [
              (([JSAny? status]) => complete(_dart(status) == 'success')).toJS,
            ], fallback: false);

      // Activities. No getActivity callback options are passed: they would
      // replace the window events the plugin forwards as UpshotEvents.
      case 'showActivityWithType':
        final type = map['type'] is num ? (map['type'] as num).toInt() : -1;
        final tag = map['tag'] is String ? map['tag'] as String : '';
        await _call('getActivity', [_jsActivityType(type), tag.toJS]);
        return null;
      case 'showActivityWithId':
        if (args is String && args.isNotEmpty) {
          await _call('getActivityById', [args.toJS]);
        }
        return null;
      case 'removeTutorials':
        await _call('dismissAllActivities');
        return null;
      case 'fetchInboxInfo':
        return _callback<Map>('fetchInboxInfo', (complete) => [
              (([JSAny? response]) => complete(_dartMap(response))).toJS,
            ], fallback: <String, Object?>{});
      case 'getUserBadges':
        return _callback<Map>('getBadges', (complete) => [
              (([JSAny? response, JSAny? error]) =>
                  complete(_dartMap(response))).toJS,
            ], fallback: <String, Object?>{});

      // Web screens
      case 'showUserBadgesScreen':
        await _showWebScreen('showUserBadgesScreen', UpshotWebScreen.userBadges);
        return null;
      case 'showNotificationListScreen':
        await _showWebScreen(
            'showNotificationListScreen', UpshotWebScreen.notificationList);
        return null;
      case 'showFunzoneScreen':
        await _showWebScreen('showFunzoneScreen', UpshotWebScreen.funzone);
        return null;

      // Push
      case 'registerForPush':
        // Asks for permission and subscribes through upshot-service-worker.js.
        await _call('subscribePush');
        return null;
      case 'sendDeviceToken':
      case 'displayNotification':
        // Web push subscriptions and display are handled by the JS SDK.
        return null;
      case 'sendPushDataToUpshot':
        if (map.isEmpty) return null;
        final payload = map.map((key, value) => MapEntry('$key', value));
        _lastPushClickPayload = payload;
        _emit(UpshotEvents.pushPayload, {'payload': payload});
        await _call('pushClickEvent', [_jsify(payload)]);
        return null;
      case 'getPushClickPayload':
        final payload = _lastPushClickPayload;
        _lastPushClickPayload = null;
        return payload;

      // Notification list
      case 'getNotificationList':
        return _getNotificationList(map);
      case 'getUnreadNotificationsCount':
        final days = _int(map['fromLastDays']) ?? 0;
        return _callback<int>('getUnreadNotificationsCount', (complete) => [
              (_int(map['inboxType']) ?? UpshotInboxType.both).toJS,
              days > 0 ? days.toJS : null,
              (([JSAny? count]) => complete(_int(_dart(count)) ?? 0)).toJS,
            ], fallback: 0);
      case 'updateNotificationReadStatus':
        final ids = args is List ? args : [args];
        return _callback<Map>('updateNotificationReadStatus', (complete) => [
              _jsify(ids),
              (([JSAny? status, JSAny? message]) => complete({
                    'status': _dart(status) == true,
                    'error': _string(message) ?? '',
                  })).toJS,
            ], fallback: {'status': false, 'error': 'Request timed out'});

      // Streaks & rewards
      case 'getStreaksData':
        return _callback<Map>('getStreak', (complete) => [
              (([JSAny? data]) => complete({'streakData': _streakList(data)})).toJS,
              // "NO RECORDS FOUND FOR THIS USER": no streaks yet.
              (([JSAny? _]) => complete({'streakData': <Object?>[]})).toJS,
            ], fallback: {'streakData': <Object?>[]});
      case 'getRewardsList':
        return _rewards('getRewardStatus', const []);
      case 'getRewardHistoryForProgram':
        final programId = _programId(map['programId']);
        return _rewards('getRewardHistory', [
          programId.toJS,
          (_int(map['historyType']) ?? UpshotRewardHistory.entire).toJS,
        ]);
      case 'getRewardRulesForProgram':
        return _rewards('getRewardDetails', [_programId(args).toJS]);
      case 'redeemRewardsForProgram':
        // JS order: programId, redeemValue, tag, transactionValue.
        return _rewards('redeemRewards', [
          _programId(map['programId']).toJS,
          (_int(map['redeemValue']) ?? 0).toJS,
          (map['tag'] is String ? map['tag'] as String : '').toJS,
          (_int(map['transactionValue']) ?? 0).toJS,
        ]);

      // Interactive tutorials are rendered by the JS SDK on web.
      case 'activityShown_Internal':
      case 'activitySkiped_Internal':
      case 'activityDismiss_Internal':
      case 'activityRedirection_Internal':
        return null;

      default:
        throw PlatformException(
            code: 'Unimplemented',
            details: "flutter_upshot_plugin for web doesn't implement "
                "'${call.method}'");
    }
  }

  // ------------------------------------------------------------------- init

  Future<void> _init(Map options) async {
    _addWindowListeners();
    final params = <String, Object?>{};
    void put(String webKey, Object? value) {
      if (value != null && !(value is String && value.isEmpty)) {
        params[webKey] = value;
      }
    }

    put('UpshotApplicationID', options['bkApplicationID']?.toString());
    put('UpshotApplicationOwnerID', options['bkApplicationOwnerID']?.toString());
    put('UpshotApplicationAppUID', options['appuid']?.toString());
    if (options['bkEnableDebugLogs'] is bool) {
      params['enableDebugLogs'] = options['bkEnableDebugLogs'];
    }
    put('DispatchTimeInterval', _dispatchIntervalMs);
    // Web-only init options pass through under their JS SDK names. Web push
    // needs subscribePush: true (registers /upshot-service-worker.js).
    for (final key in const [
      'useLocalStorage',
      'buildVersion',
      'DispatchTimeInterval',
      'subscribePush',
      'UpshotServiceWorkerUrl',
      'UpshotServiceWorkerScope',
    ]) {
      if (options.containsKey(key)) {
        params[key] = options[key];
      }
    }

    final sdk = await _sdk();
    if (sdk == null) {
      _emit(UpshotEvents.authStatus, {
        'status': false,
        'error': 'The Upshot JS SDK is not loaded. Add its <script> tag to '
            'web/index.html.',
      });
      return;
    }
    // callback(true) on success, callback(false, message) on failure; it is
    // not called when the parameters are invalid (init returns false).
    final generation = ++_initGeneration;
    final callback = (([JSAny? status, JSAny? message]) {
      if (generation != _initGeneration) return;
      final ok = _dart(status) != false;
      _authenticated = ok;
      _emit(UpshotEvents.authStatus,
          {'status': ok, 'error': ok ? '' : (_string(message) ?? '')});
    }).toJS;
    final result = sdk.callMethod('init'.toJS, _jsify(params), callback);
    if (result.dartify() == false) {
      _authenticated = false;
      _emit(UpshotEvents.authStatus, {
        'status': false,
        'error': 'Invalid init options: bkApplicationID and '
            'bkApplicationOwnerID are required.',
      });
    }
  }

  // ---------------------------------------------------------------- profile

  // Dart keys (UpshotProfileAttributes) whose JS SDK name differs.
  static const _profileKeys = {
    'appuID': 'appuid',
    'facebookID': 'facebook',
    'twitterID': 'twitter',
    'foursquareID': 'foursquare',
    'linkedinID': 'linkedin',
    'googleplusID': 'googleplus',
    'enterpriseUID': 'enterpriseuid',
    'advertisingID': 'advertisingid',
  };

  // Dart sends the iOS "reset" values (gender 4, marital status 6); the JS
  // SDK resets with 0.
  static const _dartGenderReset = 4;
  static const _dartMaritalStatusReset = 6;

  Future<bool> _setUserProfile(Map profile) async {
    if (profile.isEmpty) return false;
    final remaining = profile.map((key, value) => MapEntry('$key', value));
    final lat = _double(remaining.remove('lat'));
    final lng = _double(remaining.remove('lng'));
    if (lat != null && lng != null) {
      await _setLocation(lat, lng, null, null, null);
    }
    // An APNs token has no meaning on web.
    remaining.remove('token');

    final webProfile = <String, Object?>{};
    final dob = <String, Object?>{};
    remaining.forEach((key, value) {
      if (value == null) return;
      if (key == 'day' || key == 'month' || key == 'year') {
        dob[key] = value;
      } else if (key == 'gender' && value == _dartGenderReset) {
        webProfile[key] = 0;
      } else if (key == 'maritalStatus' && value == _dartMaritalStatusReset) {
        webProfile[key] = 0;
      } else {
        webProfile[_profileKeys[key] ?? key] = value;
      }
    });
    if (dob.isNotEmpty) {
      webProfile['dob'] = dob;
    }
    if (webProfile.isEmpty) return true;
    // The callback runs (with no arguments) once the profile is sent.
    return _callback<bool>('updateUserProfile', (complete) => [
          _jsify(webProfile),
          (([JSAny? _]) => complete(true)).toJS,
        ], fallback: false);
  }

  Future<void> _setLocation(double latitude, double longitude, Object? city,
      Object? state, Object? country) async {
    final location = <String, Object?>{
      'latitude': latitude,
      'longitude': longitude,
    };
    if (city is String && city.isNotEmpty) location['city'] = city;
    if (state is String && state.isNotEmpty) location['state'] = state;
    if (country is String && country.isNotEmpty) location['country'] = country;
    await _call('setLocation', [_jsify(location)]);
  }

  // ---------------------------------------------------------- notifications

  Future<List<Object?>> _getNotificationList(Map args) async {
    final filter = args['filter'] is String ? args['filter'] as String : '';
    final search = args['search'] is String ? args['search'] as String : '';
    final days = _int(args['fromLastDays']) ?? 0;
    final completer = Completer<List<Object?>>();
    // callback(response, null) on success, (null, message) on failure and
    // (null, "") when the notification list is off for this app.
    final callback = (([JSAny? response, JSAny? error]) {
      if (completer.isCompleted) return;
      final message = _string(error);
      if (message != null && message.isNotEmpty) {
        completer.completeError(
            PlatformException(code: _errorCode, message: message));
        return;
      }
      final data = _dart(response);
      final list = data is Map ? data['data'] : data;
      completer.complete(list is List ? list : const []);
    }).toJS;
    await _call('getNotification', [
      (args['loadMore'] == true).toJS,
      (_int(args['limit']) ?? 10).toJS,
      callback,
      filter.isEmpty ? null : filter.toJS,
      search.isEmpty ? null : search.toJS,
      days > 0 ? days.toJS : null,
    ], () => completer.complete(const []));
    return completer.future.timeout(_callbackTimeout,
        onTimeout: () => throw PlatformException(
            code: _errorCode, message: 'Request timed out'));
  }

  // -------------------------------------------------------------- rewards

  /// Rewards calls take (…args, success, failure).
  Future<Map> _rewards(String method, List<JSAny?> args) {
    final completer = Completer<Map>();
    final success = (([JSAny? response]) {
      if (!completer.isCompleted) completer.complete(_dartMap(response));
    }).toJS;
    final failure = (([JSAny? error]) {
      if (!completer.isCompleted) {
        completer.completeError(PlatformException(
            code: _errorCode, message: _string(error) ?? 'Request failed'));
      }
    }).toJS;
    _call(method, [...args, success, failure], () {
      if (!completer.isCompleted) {
        completer.completeError(PlatformException(
            code: _errorCode, message: 'The Upshot JS SDK is not loaded'));
      }
    });
    return completer.future.timeout(_callbackTimeout,
        onTimeout: () => throw PlatformException(
            code: _errorCode, message: 'Request timed out'));
  }

  static String _programId(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    throw PlatformException(code: _errorCode, message: 'Invalid Program Id');
  }

  // ------------------------------------------------------------ web screens

  Future<void> _showWebScreen(String method, String screen) async {
    final onAction = (([JSAny? action, JSAny? payload]) {
      _emit(UpshotEvents.webScreenAction, {
        'screen': screen,
        'action': _string(action) ?? '',
        'payload': _dart(payload),
      });
    }).toJS;
    final onDismiss = (([JSAny? _]) {
      _emit(UpshotEvents.webScreenDidDismiss, {'screen': screen});
    }).toJS;
    if (!await _has(method)) {
      await _call(method); // logs why
      return;
    }
    await _call(method, [onAction, onDismiss]);
    // The JS SDK has no appear callback; the screen opens on this call.
    _emit(UpshotEvents.webScreenDidAppear, {'screen': screen});
  }

  // ---------------------------------------------------------- window events

  // Activity names the JS SDK reports (its Constants keys) and their types.
  static const _activityTypes = {
    'UpshotActivityTypeAny': UpshotActivityType.any,
    'UpshotActivityTypeSurvey': UpshotActivityType.survey,
    'UpshotActivityTypeRating': UpshotActivityType.rating,
    'UpshotActivityTypeOpinionPoll': UpshotActivityType.opinionPoll,
    'UpshotActivityTypeTutorial': UpshotActivityType.tutorials,
    'UpshotActivityTypeInAppMessage': UpshotActivityType.inAppMessage,
    'UpshotActivityTypeBadges': UpshotActivityType.badges,
    'UpshotActivityTypeScreenTip': UpshotActivityType.screenTips,
    'UpshotActivityTypeTrivia': UpshotActivityType.trivia,
    'UpshotActivityTypeCustom': UpshotActivityType.webComponent,
    'UpshotActivityTypeWheel': UpshotActivityType.miniGame,
    'UpshotActivityTypeStreak': 17,
    'UpshotActivityTypeScratchCard': UpshotActivityType.scratchCard,
  };

  // The JS SDK's string error codes, as the numeric codes the native SDKs use.
  static const _errorCodes = {
    'NOT_INITIALISED': UpshotActivityErrorCode.notAuthenticated,
    'DATA_NOT_READY': UpshotActivityErrorCode.notAuthenticated,
    'NOT_FOUND': UpshotActivityErrorCode.notFound,
    'REPEAT_LIMIT_REACHED': UpshotActivityErrorCode.alreadyResponded,
    'BADGE_ALREADY_AWARDED': UpshotActivityErrorCode.alreadyResponded,
    'DO_NOT_SHOW_AGAIN': UpshotActivityErrorCode.alreadySkipped,
    'ALREADY_SHOWING': UpshotActivityErrorCode.alreadyShowing,
    'BADGE_ALREADY_QUEUED': UpshotActivityErrorCode.alreadyShowing,
    'ALREADY_SHOWN_THIS_SESSION': UpshotActivityErrorCode.shownThisSession,
    'EXPIRED': UpshotActivityErrorCode.expired,
    'TARGETING_NOT_MATCHED': UpshotActivityErrorCode.targetingNotMatched,
    'FETCH_FAILED': UpshotActivityErrorCode.loadFailed,
    'LOAD_FAILED': UpshotActivityErrorCode.loadFailed,
  };

  static int _activityTypeOf(Map detail) =>
      _activityTypes[detail['activityName']] ?? UpshotActivityType.any;

  /// The JS SDK reports activities through window CustomEvents; they are
  /// forwarded as the same [UpshotEvents] the native plugins send.
  void _addWindowListeners() {
    if (_windowListenersAdded) return;
    _windowListenersAdded = true;

    void listen(String jsEvent, void Function(Map detail) handler) {
      globalContext.callMethod(
          'addEventListener'.toJS,
          jsEvent.toJS,
          ((JSObject event) {
            final detail = _dart(event['detail']);
            handler(detail is Map ? detail : const {});
          }).toJS);
    }

    void lifecycle(String jsEvent, String event) {
      listen(jsEvent, (detail) {
        _emit(event, {'activityType': _activityTypeOf(detail)});
      });
    }

    lifecycle('UpshotActivityWillAppear', UpshotEvents.activityWillAppear);
    lifecycle('UpshotActivityDidAppear', UpshotEvents.activityDidAppear);
    lifecycle('UpshotActivityDidDismiss', UpshotEvents.activityDidDismiss);
    lifecycle('UpshotActivitySkipped', UpshotEvents.activitySkip);

    listen('UpshotActivityError', (detail) {
      final webCode = '${detail['code'] ?? ''}';
      String? orNull(Object? value) =>
          value is String && value.isNotEmpty ? value : null;
      _emit(UpshotEvents.activityError, {
        'code': _errorCodes[webCode] ?? UpshotActivityErrorCode.notFound,
        'error': '${detail['message'] ?? webCode}',
        'activityType': _activityTypeOf(detail),
        'tag': orNull(detail['tag']),
        'activityId': orNull(detail['activityId']),
        // The JS SDK's own code, e.g. REPEAT_LIMIT_REACHED (web only).
        'webCode': webCode,
      });
    });

    // Deep links: {deeplink} or {deeplink_keyvalue}, in the native shape.
    void deepLink(Map detail) {
      final body = <String, Object?>{'activityType': _activityTypeOf(detail)};
      if (detail['deeplink'] != null) {
        body['deepLink'] = detail['deeplink'];
      }
      if (detail['deeplink_keyvalue'] != null) {
        body['deepLink_keyValue'] = detail['deeplink_keyvalue'];
      }
      if (body.length > 1) {
        _emit(UpshotEvents.deepLink, body);
      }
    }

    listen('UpshotActivityDeeplinkCallback', deepLink);
    listen('UpshotActivityRedirectionCallback', deepLink);
    listen('UpshotActivityCarouselDeeplinkCallback', deepLink);

    // Web push taps: upshot-service-worker.js posts {message, action} to the
    // page, live or (for the tap that opened it) once the SDK has initialised.
    // The JS SDK reports the click itself; the plugin only tells Dart.
    final navigator = globalContext['navigator'];
    final serviceWorker =
        navigator != null && navigator.typeofEquals('object')
            ? (navigator as JSObject)['serviceWorker']
            : null;
    if (serviceWorker != null && serviceWorker.typeofEquals('object')) {
      (serviceWorker as JSObject).callMethod(
          'addEventListener'.toJS,
          'message'.toJS,
          ((JSObject event) {
            final data = _dart(event['data']);
            final message = data is Map ? data['message'] : null;
            if (message is Map) {
              final payload = message.map((key, value) => MapEntry('$key', value));
              _lastPushClickPayload = payload;
              _emit(UpshotEvents.pushPayload, {'payload': payload});
            }
          }).toJS);
    }
  }

  // -------------------------------------------------------------- JS calls

  static JSObject? _sdkObject() {
    final sdk = globalContext['upshot'];
    return sdk != null && sdk.typeofEquals('object') ? sdk as JSObject : null;
  }

  /// `window.upshot`, waiting for the SDK script to load if it has not yet.
  Future<JSObject?> _sdk() async {
    final sdk = _sdkObject();
    if (sdk != null) return sdk;
    final loaded = Completer<JSObject?>();
    final listener = (([JSAny? _]) {
      final value = _sdkObject();
      if (!loaded.isCompleted && value != null) loaded.complete(value);
    }).toJS;
    globalContext.callMethod(
        'addEventListener'.toJS, 'upshotLoaded'.toJS, listener);
    try {
      return await loaded.future
          .timeout(_sdkLoadTimeout, onTimeout: _sdkObject);
    } finally {
      globalContext.callMethod(
          'removeEventListener'.toJS, 'upshotLoaded'.toJS, listener);
    }
  }

  Future<bool> _has(String method) async {
    final sdk = await _sdk();
    return sdk != null && sdk.has(method);
  }

  // Every callback handed to the JS SDK takes optional positional parameters:
  // the SDK calls some with fewer arguments than others (init: cb(true) or
  // cb(false, message)), and a dart2js-converted function must accept the
  // argument count it is called with.

  /// Calls `upshot.<method>(...args)` and returns its result. When the SDK or
  /// the method is not available it logs, runs [onMissing] and returns null.
  Future<JSAny?> _call(String method,
      [List<JSAny?> args = const [], void Function()? onMissing]) async {
    final sdk = await _sdk();
    if (sdk == null || !sdk.has(method)) {
      debugPrint(sdk == null
          ? '[Upshot] $method: the Upshot JS SDK is not loaded'
          : '[Upshot] $method is not available in this version of the '
              'Upshot JS SDK');
      onMissing?.call();
      return null;
    }
    return sdk.callMethodVarArgs<JSAny?>(method.toJS, args);
  }

  /// Calls a JS method whose result arrives through a callback. [arguments]
  /// builds the argument list around the `complete` function it is given.
  Future<T> _callback<T>(
      String method, List<JSAny?> Function(void Function(T) complete) arguments,
      {required T fallback}) {
    final completer = Completer<T>();
    void complete(T value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    _call(method, arguments(complete), () => complete(fallback));
    return completer.future
        .timeout(_callbackTimeout, onTimeout: () => fallback);
  }

  // ------------------------------------------------------------ conversion

  static JSAny? _jsify(Object? value) => value?.jsify();

  static Object? _dart(JSAny? value) => value?.dartify();

  static Map _dartMap(JSAny? value) {
    final result = _dart(value);
    return result is Map ? result : <String, Object?>{};
  }

  static String? _string(JSAny? value) {
    final result = _dart(value);
    if (result == null || result == false) return null;
    return result is String ? result : '$result';
  }

  static int? _int(Object? value) => value is num ? value.toInt() : null;

  static double? _double(Object? value) =>
      value is num ? value.toDouble() : null;

  /// The JS SDK's getActivity takes the type's constant name (it looks it up
  /// as `Constants[activityType]`), e.g. 'UpshotActivityTypeSurvey' - not
  /// the number, and not 'any'. Anything else matches no campaign.
  static JSAny _jsActivityType(int type) {
    for (final entry in _activityTypes.entries) {
      if (entry.value == type) return entry.key.toJS;
    }
    return type.toJS; // unknown type: the SDK reports NOT_FOUND
  }

  /// The SDK stores the rules engine's payload; return its streak list.
  static List<Object?> _streakList(JSAny? data) {
    final value = _dart(data);
    if (value is List) return value;
    if (value is Map && value['streakData'] is List) {
      return value['streakData'] as List<Object?>;
    }
    return const [];
  }
}
