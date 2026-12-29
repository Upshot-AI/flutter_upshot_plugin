import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// Test application credentials.
const upshotAppId = '1fc19cc5-c501-49f7-b87b-861397d6446a';
const upshotOwnerId = '169b91dc-5813-44ef-9348-954d05739ecd';

/// Every [UpshotEvents] event, as it arrives.
class UpshotEventLog extends ChangeNotifier {
  UpshotEventLog._();

  static final instance = UpshotEventLog._();

  final entries = <({DateTime at, String name, Map<String, dynamic> body})>[];
  String? pushToken;

  void add(String name, Map<String, dynamic> body) {
    entries.insert(0, (at: DateTime.now(), name: name, body: body));
    if (name == UpshotEvents.pushToken) {
      pushToken = body['token'] as String?;
    }
    notifyListeners();
  }

  void clear() {
    entries.clear();
    notifyListeners();
  }
}

const allUpshotEvents = [
  UpshotEvents.authStatus,
  UpshotEvents.activityWillAppear,
  UpshotEvents.activityDidAppear,
  UpshotEvents.activityDidDismiss,
  UpshotEvents.activitySkip,
  UpshotEvents.activityError,
  UpshotEvents.deepLink,
  UpshotEvents.campaignDetailsLoaded,
  UpshotEvents.pushToken,
  UpshotEvents.pushPayload,
  UpshotEvents.onPushClickInfo,
  UpshotEvents.webScreenDidAppear,
  UpshotEvents.webScreenDidDismiss,
  UpshotEvents.webScreenAction,
];

final _subscriptions = <StreamSubscription<Map<String, dynamic>>>[];

/// While the smoke test runs, events are only logged: no dialogs, no campaign requests.
bool quietUpshotHandlers = false;

/// What the app does with an event besides logging it.
final Map<String, void Function(Map<String, dynamic>)> _handlers = {
  UpshotEvents.authStatus: (body) {
    toast('Authentication: ${body['status']} ${body['error'] ?? ''}');
    if (body['status'] == true) {
      FlutterUpshotPlugin.showActivity(
          UpshotActivityType.any, 'Upshot_Authenticated');
    }
  },
  UpshotEvents.campaignDetailsLoaded: (_) =>
      FlutterUpshotPlugin.showActivity(UpshotActivityType.any, 'Upshot_Loaded'),
  UpshotEvents.deepLink: (body) => showResult('Deeplink', body),
  UpshotEvents.pushPayload: (body) =>
      showResult('Push Payload', body['payload']),
  UpshotEvents.onPushClickInfo: (body) =>
      showResult('Push Click Info', body['payload']),
  UpshotEvents.activityError: (body) =>
      toast('Activity error ${body['code']}: ${body['error']}'),
};

/// Listens to every event, then initialises the SDK. One listener per event:
/// events raised before it was added (the auth result, the push tap that
/// launched the app) go only to the first listener.
void startUpshot({bool unattended = false}) {
  quietUpshotHandlers = unattended;
  if (_subscriptions.isEmpty) {
    for (final event in allUpshotEvents) {
      _subscriptions.add(FlutterUpshotPlugin.addListener(event, (body) {
        debugPrint('Upshot event $event: $body');
        UpshotEventLog.instance.add(event, body);
        if (!quietUpshotHandlers) _handlers[event]?.call(body);
      }));
    }
  }
  initialiseUpshot();
  if (unattended) return; // the permission dialog and campaigns would block the smoke test
  FlutterUpshotPlugin.registerForPushNotifications();
  FlutterUpshotPlugin.showActivity(UpshotActivityType.any, 'Upshot_AppLaunch');
}

void initialiseUpshot({String? appuid}) {
  FlutterUpshotPlugin.initialiseUpshotUsingOptions({
    UpshotInitOptions.appId: upshotAppId,
    UpshotInitOptions.ownerId: upshotOwnerId,
    UpshotInitOptions.enableDebuglogs: kDebugMode,
    UpshotInitOptions.enableCrashlogs: true,
    UpshotInitOptions.enableExternalStorage: false,
    // Web push: the JS SDK registers web/upshot-service-worker.js.
    if (kIsWeb) 'subscribePush': true,
    if (appuid != null && appuid.isNotEmpty) UpshotInitOptions.appuId: appuid,
  });
}
