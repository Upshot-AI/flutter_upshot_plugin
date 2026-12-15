import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_upshot_plugin_example/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];

  setUp(() {
    calls.clear();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_upshot_plugin'), (call) async {
      calls.add(call.method);
      return call.method == 'getSDKVersion' ? '2.0.0' : null;
    });
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter_upshot_plugin/events'), (_) async => null);
  });

  testWidgets('initialises Upshot and lists the sample features', (tester) async {
    await tester.pumpWidget(const UpshotSampleApp());
    await tester.pumpAndSettle();

    expect(calls, containsAll(['initializeUpshotUsingOptions', 'registerForPush']));
    expect(find.text('SDK = 2.0.0'), findsOneWidget);
    expect(find.text('Survey'), findsOneWidget);

    await tester.tap(find.text('Survey'));
    expect(calls.last, 'showActivityWithType');
  });
}
