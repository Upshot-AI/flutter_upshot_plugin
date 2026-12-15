import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// Page view, custom (timed) and attribution events, and dispatch.
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> with Controllers {
  late final _pageName = controller('Home');
  late final _eventName = controller('test_event');
  late final _keys = [controller('city'), controller('state'), controller('visits'), controller()];
  late final _values = [controller('Bengaluru'), controller('Karnataka'), controller('20'), controller()];
  late final _attribution = [
    controller('google'),
    controller('newsletter'),
    controller('email'),
    controller('spring_sale'),
  ];
  bool _isTimed = false;
  bool _dispatchTimed = true;
  String? _customEventId;

  /// Pairs 1–2 are strings, 3–4 numbers, as in the native sample.
  Map<String, Object> _payload() {
    final data = <String, Object>{};
    for (var i = 0; i < _keys.length; i++) {
      final key = _keys[i].text.trim();
      final value = _values[i].text.trim();
      if (key.isEmpty || value.isEmpty) continue;
      data[key] = i < 2 ? value : (num.tryParse(value) ?? value);
    }
    return data;
  }

  Future<void> _createPageView() async {
    if (_pageName.text.trim().isEmpty) return;
    final id = await FlutterUpshotPlugin.createPageViewEvent(_pageName.text.trim());
    showMessage(_pageName.text, id != null ? 'Created Successfully\n$id' : 'Unable to Create Event');
  }

  Future<void> _createCustomEvent() async {
    final id = await FlutterUpshotPlugin.createCustomEvent(
        _eventName.text.trim(), _payload(), _isTimed);
    setState(() => _customEventId = id);
    showMessage(_eventName.text, id != null ? 'Created Successfully\n$id' : 'Unable to Create Event');
  }

  void _setValueAndClose() {
    final id = _customEventId;
    if (id == null) return toast('Create a timed custom event first');
    FlutterUpshotPlugin.setValueAndClose(id, _payload());
    toast('setValueAndClose sent for $id');
  }

  void _closeEvent() {
    final id = _customEventId;
    if (id == null) return toast('Create a timed custom event first');
    FlutterUpshotPlugin.closeEventForId(id);
    toast('closeEventForId sent for $id');
  }

  Future<void> _dispatch() async {
    final ok = await FlutterUpshotPlugin.dispatchEvents(_dispatchTimed);
    toast('dispatchEvents($_dispatchTimed): $ok');
  }

  Future<void> _createAttribution() async {
    final id = await FlutterUpshotPlugin.createAttributionEvent({
      UpshotAttribution.attributionSource: _attribution[0].text,
      UpshotAttribution.utmSource: _attribution[1].text,
      UpshotAttribution.utmMedium: _attribution[2].text,
      UpshotAttribution.utmCampaign: _attribution[3].text,
    });
    showMessage('Attribution', id != null ? 'Created Successfully\n$id' : 'Unable to Create Event');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PageView And Custom Events')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader('Page view'),
          Field('Page name', _pageName),
          ActionButton('Create Page View Event', _createPageView),
          const SectionHeader('Custom event'),
          Field('Event name', _eventName),
          for (var i = 0; i < _keys.length; i++)
            Row(children: [
              Expanded(child: Field('Key ${i + 1}', _keys[i])),
              const SizedBox(width: 8),
              Expanded(
                  child: Field(i < 2 ? 'Value ${i + 1}' : 'Value ${i + 1} (number)', _values[i],
                      numeric: i >= 2)),
            ]),
          SwitchListTile(
            title: const Text('Timed event'),
            value: _isTimed,
            onChanged: (v) => setState(() => _isTimed = v),
          ),
          ActionButton('Create Custom Event', _createCustomEvent),
          if (_customEventId != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SelectableText('Last event id: $_customEventId'),
            ),
          ActionButton('Set Value And Close (last event)', _setValueAndClose),
          ActionButton('Close Event (last event)', _closeEvent),
          const SectionHeader('Dispatch'),
          SwitchListTile(
            title: const Text('Include timed events'),
            value: _dispatchTimed,
            onChanged: (v) => setState(() => _dispatchTimed = v),
          ),
          ActionButton('Dispatch Events', _dispatch),
          const SectionHeader('Attribution'),
          Field('Attribution source', _attribution[0]),
          Field('utm_source', _attribution[1]),
          Field('utm_medium', _attribution[2]),
          Field('utm_campaign', _attribution[3]),
          ActionButton('Create Attribution Event', _createAttribution),
        ],
      ),
    );
  }
}
