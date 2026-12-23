import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'timed_screen_rest.dart';

/// Whether a device can do something.
enum RestAbility {
  /// Now.
  yes,

  /// Once somebody allows it.
  needsPermission,

  /// Never, or not in this build.
  no,
}

/// What this device can do during a rest.
final class RestSupport {
  /// Made by the platform.
  const RestSupport({
    required this.screenOff,
    required this.wake,
    required this.exactWake,
  });

  /// Switching the screen really off. Without it, show a `RestCurtain`.
  final RestAbility screenOff;

  /// Bringing the screen back, with the app in front, after it was off.
  final RestAbility wake;

  /// Whether the wake comes on time; else it may be some minutes late.
  final bool exactWake;

  @override
  String toString() => 'RestSupport(screenOff: ${screenOff.name}, '
      'wake: ${wake.name}, exactWake: $exactWake)';
}

/// How a rest ends while the app is running.
enum RestEvent {
  /// The time was over and the screen was asked to come on.
  woke,

  /// Somebody switched the screen on, or opened another app, before that. The
  /// wake is still set.
  interrupted,
}

/// What a platform implements.
abstract class ScreenRestPlatform extends PlatformInterface {
  /// For implementations.
  ScreenRestPlatform() : super(token: _token);

  static final Object _token = Object();
  static ScreenRestPlatform _instance = TimedScreenRest();

  /// The implementation in use. Without a platform (widget tests) it only
  /// keeps the time.
  static ScreenRestPlatform get instance => _instance;

  static set instance(ScreenRestPlatform i) {
    PlatformInterface.verifyToken(i, _token);
    _instance = i;
  }

  /// See `ScreenRest.events`.
  Stream<RestEvent> get events;

  /// See `ScreenRest.support`.
  Future<RestSupport> support();

  /// See `ScreenRest.rest`.
  Future<void> rest(Duration duration, Duration screenOffAfter);

  /// See `ScreenRest.interrupt`.
  Future<void> interrupt();

  /// See `ScreenRest.cancel`.
  Future<void> cancel();

  /// See `ScreenRest.requestScreenOff`.
  Future<bool> requestScreenOff(String explanation) async => false;

  /// See `ScreenRest.releaseScreenOff`.
  Future<void> releaseScreenOff() async {}

  /// See `ScreenRest.requestWake`.
  Future<bool> requestWake() async => false;
}
