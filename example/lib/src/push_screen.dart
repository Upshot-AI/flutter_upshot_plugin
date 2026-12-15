import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';
import 'upshot_setup.dart';

/// Push permission, device token, tapped-push payload and push events.
class PushScreen extends StatefulWidget {
  const PushScreen({super.key});

  @override
  State<PushScreen> createState() => _PushScreenState();
}

class _PushScreenState extends State<PushScreen> with Controllers {
  static const _pushEvents = {
    UpshotEvents.pushToken,
    UpshotEvents.pushPayload,
    UpshotEvents.onPushClickInfo,
  };

  late final _token = controller();
  final _log = UpshotEventLog.instance;

  @override
  void initState() {
    super.initState();
    _log.addListener(_refresh);
  }

  @override
  void dispose() {
    _log.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  Future<void> _lastPayload() async {
    final payload = await FlutterUpshotPlugin.getPushClickPayload();
    showResult('getPushClickPayload', payload,
        summary: payload == null ? 'No tapped push since the last read' : null);
  }

  Future<void> _sendClick() async {
    final input = await prompt(context, 'sendPushClickDetails',
        ['Payload key', 'Payload value'],
        message: 'Reports a tap on a push you displayed yourself. Upshot pushes '
            'are reported by the plugin; reporting them again double-counts on Android.');
    if (input == null || input.values[0].isEmpty) return;
    FlutterUpshotPlugin.sendPushClickDetails({input.values[0]: input.values[1]});
    toast('sendPushClickDetails sent');
  }

  @override
  Widget build(BuildContext context) {
    final token = _log.pushToken;
    final events = _log.entries.where((e) => _pushEvents.contains(e.name)).toList();
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: const Text('Push')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ActionButton('Register For Push Notifications', () {
            FlutterUpshotPlugin.registerForPushNotifications();
            toast(isAndroid ? 'Asks for POST_NOTIFICATIONS on Android 13+' : 'Asked for permission');
          }),
          const SectionHeader('Device token (UpshotEvents.pushToken)'),
          SelectableText(token ?? 'Not received yet', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          const SizedBox(height: 8),
          Field('Token to send', _token),
          ActionButton('Send Device Token', () {
            final value = _token.text.trim().isNotEmpty ? _token.text.trim() : token;
            if (value == null || value.isEmpty) return toast('No token');
            FlutterUpshotPlugin.sendDeviceToken(value);
            toast('sendDeviceToken sent');
          }),
          const SectionHeader('Taps'),
          ActionButton('Get Push Click Payload', _lastPayload),
          ActionButton('Send Push Click Details', _sendClick),
          if (isAndroid)
            ActionButton('Display Notification (test payload)', () {
              FlutterUpshotPlugin.displayNotification({
                'bk': '1',
                'title': 'Upshot test',
                'message': 'Shown with displayNotification',
              });
            }),
          SectionHeader('Push events (${events.length})'),
          for (final e in events)
            ListTile(
              dense: true,
              title: Text(e.name),
              subtitle: Text(prettyJson(e.body), maxLines: 4, overflow: TextOverflow.ellipsis),
              onTap: () => showResult(e.name, e.body),
            ),
        ],
      ),
    );
  }
}
