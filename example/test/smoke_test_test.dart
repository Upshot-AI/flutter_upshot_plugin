import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the smoke test uses every public method of the plugin', () {
    final plugin = File('../lib/flutter_upshot_plugin.dart').readAsStringSync();
    final methods = RegExp(r'^  static (?!const|final)[^=;{]*?\b([a-z]\w*)\(', multiLine: true)
        .allMatches(plugin)
        .map((m) => m.group(1)!)
        .toSet();
    expect(methods.length, greaterThan(40), reason: 'the method pattern no longer matches');

    final smokeTest = File('lib/src/smoke_test.dart').readAsStringSync() +
        File('lib/src/upshot_setup.dart').readAsStringSync();
    expect(methods.where((m) => !smokeTest.contains(RegExp('FlutterUpshotPlugin\\s*\\.$m\\b'))),
        isEmpty);
  });
}
