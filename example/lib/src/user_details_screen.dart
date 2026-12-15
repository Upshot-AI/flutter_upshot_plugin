import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// The stored profile (currentUserDetails), privacy opt-outs and disableUser.
class UserDetailsScreen extends StatefulWidget {
  const UserDetailsScreen({super.key});

  @override
  State<UserDetailsScreen> createState() => _UserDetailsScreenState();
}

class _UserDetailsScreenState extends State<UserDetailsScreen> {
  static const _optKeys = {
    UpshotProfileAttributes.emailOpt: 'Email opt-out',
    UpshotProfileAttributes.smsOpt: 'SMS opt-out',
    UpshotProfileAttributes.pushOpt: 'Push opt-out',
    UpshotProfileAttributes.dataOpt: 'Data opt-out',
    UpshotProfileAttributes.ipOpt: 'IP opt-out',
    UpshotProfileAttributes.processingOpt: 'Processing opt-out',
  };

  Map<String, dynamic> _details = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final details = await FlutterUpshotPlugin.currentUserDetails();
    if (!mounted) return;
    setState(() {
      _details = details;
      _loading = false;
    });
  }

  bool _isOn(String key) => _details[key] == true || _details[key] == 1;

  Future<void> _setOpt(String key, bool value) async {
    setState(() => _details[key] = value);
    final ok = await FlutterUpshotPlugin.sendUserDetails({key: value});
    toast('$key = $value: $ok');
  }

  Future<void> _disable() async {
    final ok = await FlutterUpshotPlugin.disableUser();
    showMessage('Account State', 'disableUser: $ok');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _details.isNotEmpty && _details['enabled'] == false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('User Details'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(disabled ? 'Your Account was disabled' : 'Your Account was enabled'),
                const SectionHeader('Privacy'),
                for (final entry in _optKeys.entries)
                  SwitchListTile(
                    title: Text(entry.value),
                    subtitle: Text(entry.key),
                    value: _isOn(entry.key),
                    onChanged: (v) => _setOpt(entry.key, v),
                  ),
                const SectionHeader('Account'),
                ActionButton('Disable User', _disable),
                const SectionHeader('currentUserDetails()'),
                SelectableText(_details.isEmpty ? 'NoData' : prettyJson(_details),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ],
            ),
    );
  }
}
