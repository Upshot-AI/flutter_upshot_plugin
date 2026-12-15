import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// Profile, date of birth, external ids and custom attributes (sendUserDetails),
/// and logout (sendLogoutDetails).
class UserInfoScreen extends StatefulWidget {
  const UserInfoScreen({super.key});

  @override
  State<UserInfoScreen> createState() => _UserInfoScreenState();
}

class _UserInfoScreenState extends State<UserInfoScreen> with Controllers {
  static const _profileKeys = [
    UpshotProfileAttributes.firstName,
    UpshotProfileAttributes.middleName,
    UpshotProfileAttributes.lastName,
    UpshotProfileAttributes.userName,
    UpshotProfileAttributes.email,
    UpshotProfileAttributes.phone,
    UpshotProfileAttributes.language,
    UpshotProfileAttributes.localeCode,
    UpshotProfileAttributes.occupation,
    UpshotProfileAttributes.qualification,
  ];
  static const _numericKeys = [
    UpshotProfileAttributes.age,
    UpshotProfileAttributes.day,
    UpshotProfileAttributes.month,
    UpshotProfileAttributes.year,
  ];
  static const _externalIdKeys = [
    UpshotProfileAttributes.appuID,
    UpshotProfileAttributes.enterpriseUID,
    UpshotProfileAttributes.advertisingID,
    UpshotProfileAttributes.facebookID,
    UpshotProfileAttributes.twitterID,
    UpshotProfileAttributes.foursquareID,
    UpshotProfileAttributes.linkedinID,
    UpshotProfileAttributes.googleplusID,
    UpshotProfileAttributes.instagramID,
    UpshotProfileAttributes.pinterest,
  ];
  static const _genders = {
    'Not set': null,
    'Male': UpshotGender.male,
    'Female': UpshotGender.female,
    'Other': UpshotGender.other,
    'Reset': UpshotGender.reset,
  };
  static const _maritalStatuses = {
    'Not set': null,
    'Single': UpshotMaritalStatus.single,
    'Engaged': UpshotMaritalStatus.engaged,
    'Married': UpshotMaritalStatus.married,
    'Widowed': UpshotMaritalStatus.widow,
    'Divorced': UpshotMaritalStatus.divorced,
    'Reset': UpshotMaritalStatus.reset,
  };

  late final _fields = {
    for (final key in [..._profileKeys, ..._numericKeys, ..._externalIdKeys]) key: controller(),
  };
  late final _otherKeys = [for (var i = 0; i < 4; i++) controller()];
  late final _otherValues = [for (var i = 0; i < 4; i++) controller()];
  int? _gender;
  int? _maritalStatus;

  Future<void> _submit() async {
    final data = <String, Object>{};
    _fields.forEach((key, c) {
      final text = c.text.trim();
      if (text.isEmpty) return;
      data[key] = _numericKeys.contains(key) ? (int.tryParse(text) ?? text) : text;
    });
    if (_gender != null) data[UpshotProfileAttributes.gender] = _gender!;
    if (_maritalStatus != null) {
      data[UpshotProfileAttributes.maritalStatus] = _maritalStatus!;
    }
    // Any key that is not an Upshot attribute is a custom attribute.
    // Pairs 1–2 are strings, 3–4 numbers, as in the native sample.
    for (var i = 0; i < _otherKeys.length; i++) {
      final key = _otherKeys[i].text.trim();
      final value = _otherValues[i].text.trim();
      if (key.isEmpty || value.isEmpty) continue;
      data[key] = i < 2 ? value : (num.tryParse(value) ?? value);
    }
    final ok = await FlutterUpshotPlugin.sendUserDetails(data);
    showResult('UserInfo', data, summary: 'Userinfo Status $ok');
  }

  Future<void> _logout() async {
    final ok = await FlutterUpshotPlugin.sendLogoutDetails();
    showMessage('UserInfo', 'Logout Status $ok');
  }

  Widget _dropdown(String label, Map<String, int?> options, int? value,
      ValueChanged<int?> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DropdownButtonFormField<int?>(
        value: value,
        decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.value, child: Text(entry.key)),
        ],
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('UserInfo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader('Profile'),
          for (final key in _profileKeys) Field(key, _fields[key]!),
          Field(UpshotProfileAttributes.age, _fields[UpshotProfileAttributes.age]!, numeric: true),
          _dropdown('gender', _genders, _gender, (v) => setState(() => _gender = v)),
          _dropdown('maritalStatus', _maritalStatuses, _maritalStatus,
              (v) => setState(() => _maritalStatus = v)),
          const SectionHeader('Date of birth'),
          Row(children: [
            for (final key in [
              UpshotProfileAttributes.day,
              UpshotProfileAttributes.month,
              UpshotProfileAttributes.year,
            ]) ...[
              Expanded(child: Field(key, _fields[key]!, numeric: true)),
              if (key != UpshotProfileAttributes.year) const SizedBox(width: 8),
            ],
          ]),
          const SectionHeader('External ids'),
          for (final key in _externalIdKeys) Field(key, _fields[key]!),
          const SectionHeader('Custom attributes'),
          for (var i = 0; i < _otherKeys.length; i++)
            Row(children: [
              Expanded(child: Field('Key ${i + 1}', _otherKeys[i])),
              const SizedBox(width: 8),
              Expanded(
                  child: Field(i < 2 ? 'Value ${i + 1}' : 'Value ${i + 1} (number)', _otherValues[i],
                      numeric: i >= 2)),
            ]),
          const SizedBox(height: 12),
          ActionButton('Submit', _submit),
          ActionButton('Logout', _logout),
        ],
      ),
    );
  }
}
