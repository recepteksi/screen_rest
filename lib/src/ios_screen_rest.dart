import 'package:flutter/services.dart';

import 'platform.dart';
import 'timed_screen_rest.dart';

/// iOS lets no app switch the screen off or on. The backlight goes to its
/// lowest and the device is kept from locking, or the rest could not end.
final class IosScreenRest extends TimedScreenRest {
  /// Called by Flutter.
  static void registerWith() => ScreenRestPlatform.instance = IosScreenRest();

  static const MethodChannel _channel = MethodChannel('screen_rest');

  @override
  Future<void> screenOff() => _channel.invokeMethod<void>('dim');

  @override
  Future<void> screenOn() => _channel.invokeMethod<void>('undim');
}
