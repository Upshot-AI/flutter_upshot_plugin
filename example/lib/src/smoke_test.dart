import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'upshot_setup.dart';

/// Set by scripts/run_smoke_test.sh: starts the smoke test on launch, and nobody is there to tap.
const smokeTestUnattended = bool.fromEnvironment('SMOKE_TEST');

enum SmokeStatus { passed, failed, skipped }

typedef SmokeResult = ({String group, String name, SmokeStatus status, String detail});

/// Ends a check as skipped: it could not be tried here (no push token, no reward program…).
class _Skip implements Exception {
  _Skip(this.reason);
  final String reason;
}

/// Calls every public method of the plugin and checks what comes back, then checks when a session
/// is kept and when a new one starts. test/smoke_test_test.dart fails if a public method is missing.
///
/// It sends real events, overwrites the current user's profile, disables a throwaway user, and
/// ends signed out with all local Upshot data reset.
class SmokeTest extends ChangeNotifier with WidgetsBindingObserver {
  static const _native = MethodChannel('upshot_example/session');
  static const _sessionTimeout = Duration(seconds: 30);

  final results = <SmokeResult>[];
  bool running = false;

  /// What the tester has to do now, if anything.
  String? instruction;

  String _group = '';
  DateTime? _leftAt;
  Completer<Duration>? _returned;

  int count(SmokeStatus status) => results.where((r) => r.status == status).length;

  String get summary => '${count(SmokeStatus.passed)} passed, '
      '${count(SmokeStatus.failed)} failed, ${count(SmokeStatus.skipped)} skipped';

  Future<void> run(BuildContext context, {bool backgroundTests = true}) async {
    if (running) return;
    results.clear();
    running = true;
    quietUpshotHandlers = true;
    notifyListeners();
    WidgetsBinding.instance.addObserver(this);
    try {
      // Everything else needs a logged-in SDK; without it the results would mean nothing.
      if (await _setup()) {
        await _events();
        await _user();
        if (context.mounted) await _activities(context);
        await _webScreens();
        await _notificationsAndRewards();
        await _push();
        await _listeners();
        await _sessions(backgroundTests);
        await _userSwitchAndReset();
        await _pushPermission();
      }
    } finally {
      WidgetsBinding.instance.removeObserver(this);
      quietUpshotHandlers = false;
      instruction = null;
      running = false;
      debugPrint('[SMOKE] DONE $summary');
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ checks

  Future<bool> _setup() async {
    _group = 'Setup';
    final loggedIn = await _check('initialiseUpshotUsingOptions logs in', () async {
      initialiseUpshot();
      await _waitForLogin();
      return 'authenticated';
    });
    if (!loggedIn) return false;
    await _check('isAuthenticated', () async {
      _expect(await FlutterUpshotPlugin.isAuthenticated(), 'returned false after login');
      return 'true';
    });
    await _check('upshotSDKVersion', () async => _notEmpty(await FlutterUpshotPlugin.upshotSDKVersion()));
    await _check('upshotUserId', () async => _notEmpty(await FlutterUpshotPlugin.upshotUserId()));
    await _check('dispatchIntervalInSeconds',
        () => _call(() => FlutterUpshotPlugin.dispatchIntervalInSeconds(60)));
    await _check('setSessionTimeout',
        () => _call(() => FlutterUpshotPlugin.setSessionTimeout(_sessionTimeout.inMilliseconds)));
    return true;
  }

  Future<void> _events() async {
    _group = 'Events';
    await _check('createPageViewEvent',
        () async => _notEmpty(await FlutterUpshotPlugin.createPageViewEvent('SmokeTestScreen')));
    await _check('createCustomEvent (nested data)', () async => _notEmpty(
        await FlutterUpshotPlugin.createCustomEvent('flutter_smoke',
            {'sku': 'A1', 'price': 9.99, 'qty': 2, 'tags': ['x', 'y'], 'nested': {'ok': true}}, false)));
    await _check('setValueAndClose (timed event)', () async {
      final id = _notEmpty(
          await FlutterUpshotPlugin.createCustomEvent('flutter_smoke_timed', {'step': 1}, true));
      return _call(() => FlutterUpshotPlugin.setValueAndClose(id, {'closed': true}));
    });
    await _check('closeEventForId (timed event)', () async {
      final id = _notEmpty(
          await FlutterUpshotPlugin.createCustomEvent('flutter_smoke_close', {'step': 1}, true));
      return _call(() => FlutterUpshotPlugin.closeEventForId(id));
    });
    await _check('createAttributionEvent', () async => _notEmpty(
        await FlutterUpshotPlugin.createAttributionEvent({
          UpshotAttribution.attributionSource: 'flutter-example',
          UpshotAttribution.utmSource: 'smoke',
          UpshotAttribution.utmMedium: 'test',
          UpshotAttribution.utmCampaign: 'v2',
        })));
    await _check('createLocationEvent',
        () => _call(() => FlutterUpshotPlugin.createLocationEvent(17.385044, 78.486671)));
    await _check('setLocation', () => _call(() => FlutterUpshotPlugin.setLocation(17.385044, 78.486671,
        city: 'Hyderabad', state: 'Telangana', country: 'India')));
    await _check('dispatchEvents', () async {
      _expect(await FlutterUpshotPlugin.dispatchEvents(true), 'events were not sent');
      return 'sent';
    });
  }

  Future<void> _user() async {
    _group = 'User';
    final firstName = 'Smoke${DateTime.now().millisecondsSinceEpoch}';
    await _check('sendUserDetails', () async {
      _expect(
          await FlutterUpshotPlugin.sendUserDetails({
            UpshotProfileAttributes.firstName: firstName,
            UpshotProfileAttributes.lastName: 'Flutter',
            UpshotProfileAttributes.age: 30,
            UpshotProfileAttributes.gender: UpshotGender.other,
            'plan': 'gold',
          }),
          'returned false');
      return firstName;
    });
    await _check('currentUserDetails returns the saved name', () async {
      final watch = Stopwatch()..start();
      while (!'${await FlutterUpshotPlugin.currentUserDetails()}'.contains(firstName)) {
        _expect(watch.elapsed.inSeconds < 5, 'the saved name is still missing after 5 s');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      // The SDK may store the profile shortly after it reports success.
      return '$firstName after ${watch.elapsedMilliseconds} ms';
    });
  }

  /// Real campaigns depend on the dashboard, so these ask for ones that cannot exist: the request
  /// must reach the SDK and come back as an activityError. Showing a real action is a manual test.
  Future<void> _activities(BuildContext context) async {
    _group = 'Actions';
    const types = {
      'any': UpshotActivityType.any,
      'survey': UpshotActivityType.survey,
      'rating': UpshotActivityType.rating,
      'opinionPoll': UpshotActivityType.opinionPoll,
      'tutorials': UpshotActivityType.tutorials,
      'inAppMessage': UpshotActivityType.inAppMessage,
      'badges': UpshotActivityType.badges,
      'screenTips': UpshotActivityType.screenTips,
      'trivia': UpshotActivityType.trivia,
      'webComponent': UpshotActivityType.webComponent,
      'miniGame': UpshotActivityType.miniGame,
      'scratchCard': UpshotActivityType.scratchCard,
    };
    await _check('setCurrentBuildContext',
        () => _call(() => FlutterUpshotPlugin.setCurrentBuildContext(context)));
    for (final MapEntry(key: name, value: type) in types.entries) {
      final tag = 'smoke_missing_$name';
      await _check('showActivity($name), unknown tag', () => _expectNotFound(
          () => FlutterUpshotPlugin.showActivity(type, tag), (error) => error['tag'] == tag));
    }
    await _check('showActivityWithId, unknown id', () => _expectNotFound(
        () => FlutterUpshotPlugin.showActivityWithId('smoke-missing-id'), (_) => true));
    await _check('removeTutorial', () => _call(FlutterUpshotPlugin.removeTutorial));
    await _check('fetchInboxDetails', () async => _response(await FlutterUpshotPlugin.fetchInboxDetails()));
    await _check('fetchUserBadges', () async => _response(await FlutterUpshotPlugin.fetchUserBadges()));
  }

  Future<void> _webScreens() async {
    _group = 'Web screens';
    await _webScreen(
        'showUserBadgesScreen', UpshotWebScreen.userBadges, FlutterUpshotPlugin.showUserBadgesScreen);
    await _webScreen('showNotificationListScreen', UpshotWebScreen.notificationList,
        FlutterUpshotPlugin.showNotificationListScreen);
    await _webScreen('showFunzoneScreen', UpshotWebScreen.funzone, FlutterUpshotPlugin.showFunzoneScreen);
  }

  Future<void> _webScreen(String name, String screen, void Function() show) async {
    bool isScreen(Map<String, dynamic> event) => event['screen'] == screen;
    final appeared = await _check('$name opens', () async {
      await _eventAfter(show, UpshotEvents.webScreenDidAppear, isScreen, const Duration(seconds: 20));
      return 'webScreenDidAppear';
    });
    if (!appeared) return;
    await _check('$name closes', () async {
      final dismissed = _next(UpshotEvents.webScreenDidDismiss, isScreen, const Duration(seconds: 20));
      await Future<void>.delayed(const Duration(seconds: 3)); // let the page load
      _expect(await _native.invokeMethod<bool>('closeWebScreen') ?? false, 'no web page on screen');
      await dismissed;
      return 'webScreenDidDismiss';
    });
  }

  Future<void> _notificationsAndRewards() async {
    _group = 'Notifications';
    Future<String> list(Future<List<Map<String, dynamic>>?> request) async {
      final items = await request;
      if (items == null) throw 'request failed';
      return '${items.length} notifications';
    }

    await _check('getNotifications', () => list(FlutterUpshotPlugin.getNotifications(false, 5, 30)));
    await _check('getNotifications (load more)',
        () => list(FlutterUpshotPlugin.getNotifications(true, 5, 30)));
    await _check('getNotifications (filter and search)', () => list(
        FlutterUpshotPlugin.getNotifications(false, 5, 30, filter: 'unread', search: 'smoke')));
    await _check('getUnreadNotificationsCount', () async {
      final unread =
          await FlutterUpshotPlugin.getUnreadNotificationsCount(UpshotInboxType.both, 30);
      _expect(unread >= 0, 'returned $unread');
      return '$unread';
    });
    await _check('updateNotificationReadStatus, unknown id', () async {
      final result =
          await FlutterUpshotPlugin.updateNotificationReadStatus('smoke-missing-id');
      _expect(result['status'] is bool, 'no status: $result');
      return _short(result);
    });

    _group = 'Streaks and rewards';
    await _check('fetchStreaks', () async => _response(await FlutterUpshotPlugin.fetchStreaks()));
    String? programId;
    await _check('fetchRewards', () async {
      final rewards = await FlutterUpshotPlugin.fetchRewards();
      // The plugin returns null for every failure, including "not enabled for this app".
      // On Android the SDK answers that with an empty map.
      if (rewards == null || rewards.isEmpty) throw _Skip('no data: rewards may be off for this app');
      programId = _findProgramId(rewards);
      return _response(rewards);
    });
    Future<String> forProgram(Future<Map<String, dynamic>?> Function(String id) request) async {
      final id = programId;
      if (id == null) {
        await request('smoke-missing-program'); // must complete, whatever the answer
        throw _Skip('no reward program for this user; the call completed for an unknown one');
      }
      return _response(await request(id));
    }

    await _check('fetchRewardHistory', () => forProgram(
        (id) => FlutterUpshotPlugin.fetchRewardHistory(id, UpshotRewardHistory.entire)));
    await _check('fetchRewardRules', () => forProgram(FlutterUpshotPlugin.fetchRewardRules));
    await _check('redeemRewards, unknown program', () async {
      // Never a real program: that would spend the user's points.
      final result =
          await FlutterUpshotPlugin.redeemRewards('smoke-missing-program', 1, 1, 'smoke');
      return 'completed: ${_short(result)}';
    });
  }

  Future<void> _push() async {
    _group = 'Push';
    final payload = {'smoke': '${DateTime.now().millisecondsSinceEpoch}'};
    // Android raises pushPayload (and keeps the payload) only for a real tap, not for a reported one.
    final android = defaultTargetPlatform == TargetPlatform.android;
    await _check('sendPushClickDetails raises pushPayload', () async {
      if (android) {
        FlutterUpshotPlugin.sendPushClickDetails(payload);
        throw _Skip('accepted; Android raises it only when a real push is tapped');
      }
      await _eventAfter(() => FlutterUpshotPlugin.sendPushClickDetails(payload),
          UpshotEvents.pushPayload, (event) => '$event'.contains(payload['smoke']!));
      return 'received';
    });
    await _check('getPushClickPayload returns the tap once', () async {
      final first = await FlutterUpshotPlugin.getPushClickPayload();
      if (android) throw _Skip('completed; Android keeps a payload only when a real push is tapped');
      _expect(first?['smoke'] == payload['smoke'], 'returned $first');
      _expect(await FlutterUpshotPlugin.getPushClickPayload() == null, 'not cleared after reading');
      return 'returned, then cleared';
    });
    await _check('displayNotification (not an Upshot push)',
        () => _call(() => FlutterUpshotPlugin.displayNotification(payload)));
    await _check('sendDeviceToken', () async {
      // A made-up token would replace the real one on the server and stop pushes.
      final token = UpshotEventLog.instance.pushToken;
      if (token == null) throw _Skip('no push token on this device');
      return _call(() => FlutterUpshotPlugin.sendDeviceToken(token));
    });
  }

  Future<void> _pushPermission() async {
    _group = 'Push';
    // Last: the permission dialog would interrupt the checks above.
    await _check('registerForPushNotifications',
        () => _call(FlutterUpshotPlugin.registerForPushNotifications));
  }

  Future<void> _listeners() async {
    _group = 'Listeners';
    await _check('addListener, on and removeEventListener', () async {
      const name = 'UpshotSmokeTest'; // nothing else listens to it
      final added = Completer<void>();
      final on = Completer<void>();
      FlutterUpshotPlugin.addListener(name, (_) {}).onDone(added.complete);
      FlutterUpshotPlugin.on(name).listen((_) {}, onDone: on.complete);
      FlutterUpshotPlugin.removeEventListener(name);
      await Future.wait([added.future, on.future]).timeout(const Duration(seconds: 2),
          onTimeout: () => throw 'removeEventListener left a listener attached');
      return 'both ended';
    });
  }

  // ---------------------------------------------------------------- sessions

  Future<void> _sessions(bool backgroundTests) async {
    _group = 'Sessions';
    await _check('Initialising again in the foreground keeps the session', () async {
      final before = await _sessionId();
      initialiseUpshot();
      await Future<void>.delayed(const Duration(seconds: 3));
      return _expectSameSession(before);
    });
    if (backgroundTests) {
      await _check('Back within the 30 s timeout keeps the session', () async {
        FlutterUpshotPlugin.setSessionTimeout(_sessionTimeout.inMilliseconds);
        final before = await _sessionId();
        final away = await _background(const Duration(seconds: 10), max: const Duration(seconds: 25));
        await Future<void>.delayed(const Duration(seconds: 3));
        return '${await _expectSameSession(before)} after ${away.inSeconds} s';
      });
      await _check('Back after the 30 s timeout starts one new session', () async {
        final before = await _sessionId();
        final away = await _background(const Duration(seconds: 35));
        final renewed = await _expectNewSession(before);
        await Future<void>.delayed(const Duration(seconds: 4));
        await _expectSameSession(renewed); // renewed once, not twice
        return 'new session after ${away.inSeconds} s';
      });
      await _check('setSessionTimeout(60 s): 35 s away keeps the session', () async {
        FlutterUpshotPlugin.setSessionTimeout(60000);
        try {
          final before = await _sessionId();
          final away =
              await _background(const Duration(seconds: 35), max: const Duration(seconds: 55));
          await Future<void>.delayed(const Duration(seconds: 3));
          return '${await _expectSameSession(before)} after ${away.inSeconds} s';
        } finally {
          FlutterUpshotPlugin.setSessionTimeout(_sessionTimeout.inMilliseconds);
        }
      });
    }
    await _check('terminate, then initialise, starts a new session', () async {
      final before = await _sessionId();
      FlutterUpshotPlugin.terminate();
      await Future<void>.delayed(const Duration(seconds: 1));
      initialiseUpshot();
      await _expectNewSession(before);
      return 'new session';
    });
  }

  Future<void> _userSwitchAndReset() async {
    _group = 'User switch and reset';
    // Unique, so disableUser only ever deletes a user this run created.
    final appuid = 'flutter_smoke_${DateTime.now().millisecondsSinceEpoch}';
    Future<String> signIn() async {
      final before = await _sessionId();
      _expect(await FlutterUpshotPlugin.sendUserDetails({UpshotProfileAttributes.appuID: appuid}),
          'sendUserDetails returned false');
      await _expectNewSession(before);
      return 'new session';
    }

    var signedIn = await _check('Signing in (appuID) starts a new session', signIn);
    if (signedIn) {
      await _check('sendLogoutDetails starts a new session', () async {
        final before = await _sessionId();
        _expect(await FlutterUpshotPlugin.sendLogoutDetails(), 'returned false');
        await _expectNewSession(before);
        return 'new session';
      });
      signedIn = await _check('Signing in again', signIn);
    }
    await _check('disableUser (throwaway user)', () async {
      if (!signedIn) throw _Skip('not signed in as the throwaway user');
      _expect(await FlutterUpshotPlugin.disableUser(), 'returned false');
      return appuid;
    });
    await _check('resetData, then initialise, starts as a new install', () async {
      final before = await _sessionId();
      FlutterUpshotPlugin.resetData();
      await Future<void>.delayed(const Duration(seconds: 1));
      initialiseUpshot();
      await _expectNewSession(before);
      final details = await FlutterUpshotPlugin.currentUserDetails();
      _expect(!'$details'.contains(appuid), 'the old user is still stored');
      return 'new session, old user gone';
    });
  }

  // ----------------------------------------------------------------- helpers

  Future<bool> _check(String name, Future<String> Function() body) async {
    SmokeStatus status;
    String detail;
    try {
      detail = await body().timeout(const Duration(minutes: 6), onTimeout: () => throw 'timed out');
      status = SmokeStatus.passed;
    } on _Skip catch (skip) {
      detail = skip.reason;
      status = SmokeStatus.skipped;
    } catch (error) {
      detail = '$error';
      status = SmokeStatus.failed;
    }
    results.add((group: _group, name: name, status: status, detail: detail));
    debugPrint('[SMOKE] ${status.name.toUpperCase()} $_group: $name → $detail');
    notifyListeners();
    return status == SmokeStatus.passed;
  }

  void _tell(String? text) {
    instruction = text;
    notifyListeners();
  }

  void _expect(bool condition, String otherwise) {
    if (!condition) throw otherwise;
  }

  String _notEmpty(String? value) {
    _expect(value != null && value.isNotEmpty, 'returned nothing');
    return value!;
  }

  String _response(Map<String, dynamic>? value) {
    if (value == null) throw 'request failed';
    _expect(value.isNotEmpty, 'returned an empty response');
    return _short(value);
  }

  String _short(Object? value) {
    final text = '$value';
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  /// For methods that return nothing: their platform errors would otherwise go unnoticed.
  Future<String> _call(void Function() method) async {
    Object? failure;
    runZonedGuarded(method, (error, _) => failure ??= error);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (failure != null) throw failure!;
    return 'accepted';
  }

  Future<Map<String, dynamic>> _next(
      String event, bool Function(Map<String, dynamic>) where, Duration timeout) {
    final future = FlutterUpshotPlugin.on(event)
        .firstWhere(where)
        .timeout(timeout, onTimeout: () => throw 'no $event within ${timeout.inSeconds} s');
    future.ignore(); // awaited later, or not at all
    return future;
  }

  Future<Map<String, dynamic>> _eventAfter(void Function() trigger, String event,
      bool Function(Map<String, dynamic>) where,
      [Duration timeout = const Duration(seconds: 10)]) async {
    final next = _next(event, where, timeout);
    await _call(trigger);
    return next;
  }

  Future<String> _expectNotFound(
      void Function() show, bool Function(Map<String, dynamic>) where) async {
    final error = await _eventAfter(show, UpshotEvents.activityError, where);
    _expect(error['code'] == UpshotActivityErrorCode.notFound,
        'expected notFound, got ${error['code']}: ${error['error']}');
    return 'notFound';
  }

  Future<void> _waitForLogin() async {
    for (var i = 0; i < 40; i++) {
      if (await FlutterUpshotPlugin.isAuthenticated()) return;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw 'not authenticated after 20 s: check the network and the ids in upshot_setup.dart';
  }

  static String? _findProgramId(Object? value) {
    if (value is Map) {
      final id = value['programId'] ?? value['program_id'];
      if (id != null && '$id'.isNotEmpty) return '$id';
      return value.values.map(_findProgramId).whereType<String>().firstOrNull;
    }
    if (value is List) return value.map(_findProgramId).whereType<String>().firstOrNull;
    return null;
  }

  /// The SDK's stored session id, read by the example's own native code (AppDelegate.swift,
  /// MainActivity.kt); the plugin has no API for it.
  Future<String> _sessionId() async {
    try {
      final id = await _native.invokeMethod<String>('sessionId');
      return id == null || id.isEmpty ? throw 'the SDK has no session' : id;
    } on MissingPluginException {
      throw _Skip('the session id cannot be read on this platform');
    }
  }

  Future<String> _expectSameSession(String before) async {
    _expect(await _sessionId() == before, 'a new session started');
    return 'same session';
  }

  Future<String> _expectNewSession(String before) async {
    for (var i = 0; i < 40; i++) {
      final id = await _native.invokeMethod<String>('sessionId');
      if (id != null && id.isNotEmpty && id != before) {
        await _waitForLogin();
        return _sessionId();
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw 'still the old session after 20 s';
  }

  /// Waits until the app has been in the background for [min] to [max]; asks again otherwise.
  Future<Duration> _background(Duration min, {Duration? max}) async {
    final range = max == null
        ? 'at least ${min.inSeconds} seconds'
        : '${min.inSeconds} to ${max.inSeconds} seconds';
    var note = '';
    try {
      while (true) {
        final returned = _returned = Completer<Duration>();
        _tell('${note}Go to the home screen, wait $range, then come back to this app.');
        debugPrint('[SMOKE] BACKGROUND ${min.inSeconds + 2}');
        final away = await returned.future;
        if (away >= min && (max == null || away <= max)) return away;
        note = 'That was ${away.inSeconds} seconds. ';
      }
    } finally {
      _returned = null;
      _tell(null);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _leftAt != null) {
      final away = DateTime.now().difference(_leftAt!);
      _leftAt = null;
      final returned = _returned;
      if (returned != null && !returned.isCompleted) returned.complete(away);
    }
  }
}
