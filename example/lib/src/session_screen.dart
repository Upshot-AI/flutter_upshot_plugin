import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';
import 'upshot_setup.dart';

/// Initialise / terminate, auth state, ids, dispatch interval, session timeout,
/// location and reset.
class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key});

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> with Controllers {
  late final _appuid = controller();
  late final _interval = controller('60');
  late final _timeout = controller('30000');
  bool? _authenticated;
  String? _userId;
  String? _version;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final results = await Future.wait<Object?>([
      FlutterUpshotPlugin.isAuthenticated(),
      FlutterUpshotPlugin.upshotUserId(),
      FlutterUpshotPlugin.upshotSDKVersion(),
    ]);
    if (!mounted) return;
    setState(() {
      _authenticated = results[0] as bool?;
      _userId = results[1] as String?;
      _version = results[2] as String?;
    });
  }

  Future<void> _locationEvent() async {
    final input = await prompt(context, 'Location', ['Enter Lat', 'Enter Longitude'],
        message: 'Provide Latitude and Longitude Values', numeric: {0, 1});
    if (input == null) return;
    final lat = double.tryParse(input.values[0]);
    final lng = double.tryParse(input.values[1]);
    if (lat == null || lng == null) return toast('Invalid coordinates');
    FlutterUpshotPlugin.createLocationEvent(lat, lng);
    toast('createLocationEvent($lat, $lng) sent');
  }

  Future<void> _setLocation() async {
    final input = await prompt(context, 'setLocation',
        ['Latitude', 'Longitude', 'City (optional)', 'State (optional)', 'Country (optional)'],
        numeric: {0, 1});
    if (input == null) return;
    final lat = double.tryParse(input.values[0]);
    final lng = double.tryParse(input.values[1]);
    if (lat == null || lng == null) return toast('Invalid coordinates');
    String? opt(String v) => v.isEmpty ? null : v;
    FlutterUpshotPlugin.setLocation(lat, lng,
        city: opt(input.values[2]), state: opt(input.values[3]), country: opt(input.values[4]));
    toast('setLocation sent');
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset'),
        content: const Text('Clears all Upshot data stored on this device and stops the SDK. '
            'It initialises again as a fresh install.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    FlutterUpshotPlugin.resetData();
    initialiseUpshot();
    toast('resetData sent, initialised again');
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Session & SDK'),
        actions: [IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SelectableText('SDK version: ${_version ?? '…'}\n'
              'Authenticated: ${_authenticated ?? '…'}\n'
              'User id: ${_userId ?? '…'}\n'
              'App id: $upshotAppId'),
          const SectionHeader('Initialise'),
          Field('appuid (optional)', _appuid),
          ActionButton('Initialise', () {
            initialiseUpshot(appuid: _appuid.text.trim());
            toast('Initialising… the result arrives as UpshotEvents.authStatus');
          }),
          ActionButton('Terminate', () {
            FlutterUpshotPlugin.terminate();
            toast('terminate sent');
            _refresh();
          }),
          const SectionHeader('Dispatch & session'),
          Row(children: [
            Expanded(child: Field('Dispatch interval (s)', _interval, numeric: true)),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () {
                FlutterUpshotPlugin.dispatchIntervalInSeconds(int.tryParse(_interval.text) ?? 60);
                toast('dispatchIntervalInSeconds sent');
              },
              child: const Text('Set'),
            ),
          ]),
          Row(children: [
            Expanded(child: Field('Session timeout (ms)', _timeout, numeric: true)),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () {
                FlutterUpshotPlugin.setSessionTimeout(int.tryParse(_timeout.text) ?? 30000);
                toast('setSessionTimeout sent');
              },
              child: const Text('Set'),
            ),
          ]),
          const SectionHeader('Location'),
          ActionButton('Location Event', _locationEvent),
          ActionButton('Set Location', _setLocation),
          const SectionHeader('Data'),
          ActionButton('Reset', _reset),
        ],
      ),
    );
  }
}
