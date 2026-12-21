import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads_platform_interface/method_channel_gamepads_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('xyz.luan/gamepads');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final platform = MethodChannelGamepadsPlatformInterface();

  test('forwards the requested system gesture state', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    expect(await platform.setSystemGesturesEnabled(enabled: false), isTrue);
    expect(calls.single.method, 'setSystemGesturesEnabled');
    expect(calls.single.arguments, {'enabled': false});
  });

  test('reports false on platforms without system gestures', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await platform.setSystemGesturesEnabled(enabled: false), isFalse);
  });
}
