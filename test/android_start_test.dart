import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_rest/screen_rest.dart';
import 'package:screen_rest/src/android_screen_rest.dart';

void main() {
  // Flutter registers plugins before main(), when there is no binding yet: a
  // constructor that touched the channel threw, and the rest of a TV was only
  // a dark picture (2026-12-23).
  test('it can be registered before the app has started', () async {
    AndroidScreenRest.registerWith();
    expect(ScreenRestPlatform.instance, isA<AndroidScreenRest>());

    TestWidgetsFlutterBinding.ensureInitialized();
    final List<RestEvent> heard = <RestEvent>[];
    final StreamSubscription<RestEvent> s = ScreenRest.events.listen(heard.add);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'screen_rest',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('woke'),
          ),
          (_) {},
        );
    expect(heard, <RestEvent>[RestEvent.woke]);
    await s.cancel();
  });
}
