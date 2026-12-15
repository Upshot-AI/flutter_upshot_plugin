import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_upshot_plugin');
  const events = EventChannel('flutter_upshot_plugin/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final calls = <MethodCall>[];
  Object? Function(MethodCall call) reply = (_) => null;
  MockStreamHandlerEventSink? sink;

  // The plugin subscribes to native events once, on first use.
  setUpAll(() {
    messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
            onListen: (arguments, events) => sink = events));
  });

  setUp(() {
    calls.clear();
    reply = (_) => null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply(call);
    });
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter_upshot_plugin_internal'), (_) async => null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('init accepts the pre-2.0 option keys and drops enableLocation', () async {
    FlutterUpshotPlugin.initialiseUpshotUsingOptions({
      UpshotInitOptions.appId: 'app',
      UpshotInitOptions.ownerId: 'owner',
      UpshotInitOptions.enableLocation: true,
      UpshotInitOptions.enableDebuglogs: true,
      UpshotInitOptions.appuId: 'user-1',
    });
    await Future<void>.delayed(Duration.zero);

    expect(calls.single.method, 'initializeUpshotUsingOptions');
    expect(calls.single.arguments, {
      'bkApplicationID': 'app',
      'bkApplicationOwnerID': 'owner',
      'bkEnableDebugLogs': true,
      'appuid': 'user-1',
    });
  });

  test('getNotifications sends its arguments and returns typed maps', () async {
    reply = (_) => [
          {'id': 'n1', 'meta': {'read': true}}
        ];

    final list = await FlutterUpshotPlugin.getNotifications(false, 5, 0,
        filter: 'unread');

    expect(calls.single.method, 'getNotificationList');
    expect(calls.single.arguments, {
      'limit': 5,
      'loadMore': false,
      'fromLastDays': 0,
      'filter': 'unread',
      'search': '',
    });
    expect(list!.single['meta'], isA<Map<String, dynamic>>());
  });

  test('reward errors are swallowed and return null', () async {
    reply = (_) => throw PlatformException(code: 'E_UPSHOT', message: 'nope');

    expect(await FlutterUpshotPlugin.fetchRewards(), isNull);
  });

  test('redeemRewards keeps its 1.x argument order', () async {
    reply = (_) => {'status': 'ok'};

    await FlutterUpshotPlugin.redeemRewards('p1', 10, 200, 'tag');

    expect(calls.single.arguments, {
      'programId': 'p1',
      'transactionValue': 200,
      'redeemValue': 10,
      'tag': 'tag',
    });
  });

  test('events raised before a listener are delivered to it', () async {
    FlutterUpshotPlugin.initialiseUpshotUsingOptions({
      UpshotInitOptions.appId: 'app',
      UpshotInitOptions.ownerId: 'owner',
    });
    await Future<void>.delayed(Duration.zero);
    expect(sink, isNotNull);

    sink!.success({
      'event': UpshotEvents.authStatus,
      'body': {'status': true, 'error': ''}
    });
    for (var i = 0; i < 25; i++) {
      sink!.success({
        'event': UpshotEvents.deepLink,
        'body': {'deepLink': 'link$i'}
      });
    }
    await Future<void>.delayed(Duration.zero);

    final auth = <Map<String, dynamic>>[];
    final links = <Map<String, dynamic>>[];
    final authSub =
        FlutterUpshotPlugin.addListener(UpshotEvents.authStatus, auth.add);
    final linkSub =
        FlutterUpshotPlugin.addListener(UpshotEvents.deepLink, links.add);
    await Future<void>.delayed(Duration.zero);

    expect(auth, [
      {'status': true, 'error': ''}
    ]);
    // At most 20 queued per event; the oldest are dropped.
    expect(links.length, 20);
    expect(links.first['deepLink'], 'link5');

    sink!.success({
      'event': UpshotEvents.deepLink,
      'body': {'deepLink': 'live'}
    });
    await Future<void>.delayed(Duration.zero);
    expect(links.last['deepLink'], 'live');

    await authSub.cancel();
    await linkSub.cancel();
  });
}
