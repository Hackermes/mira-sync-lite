import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mira_sync_lite/core/storage/local_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getApplicationSupportDirectory') {
          return '/tmp/mira_support';
        }
        if (methodCall.method == 'getDownloadsDirectory') {
          return '/tmp/mira_downloads';
        }
        return null;
      },
    );
  });

  test('Path Provider Resolution Mock Diagnostic', () async {
    await LocalStorage.instance.initialize();
    final deviceId = LocalStorage.instance.deviceId;
    print('>>> Diagnostic Passed. Device ID: $deviceId');
    expect(deviceId.isNotEmpty, true);
  });
}
