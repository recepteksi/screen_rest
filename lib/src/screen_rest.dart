import 'platform.dart';

/// Rests the screen for a while.
///
/// ```dart
/// await ScreenRest.rest(const Duration(hours: 6));
/// ```
abstract final class ScreenRest {
  static ScreenRestPlatform get _p => ScreenRestPlatform.instance;

  /// What this device can do. It changes when a permission is given.
  static Future<RestSupport> support() => _p.support();

  /// Switches the screen off after [screenOffAfter] (time to read a last word
  /// on it) and on again after [duration]. Replaces a rest already running.
  static Future<void> rest(
    Duration duration, {
    Duration screenOffAfter = const Duration(seconds: 5),
  }) {
    if (duration <= Duration.zero) {
      throw ArgumentError.value(duration, 'duration', 'must be positive');
    }
    if (screenOffAfter.isNegative || screenOffAfter >= duration) {
      throw ArgumentError.value(
        screenOffAfter,
        'screenOffAfter',
        'must be shorter than the rest',
      );
    }
    return _p.rest(duration, screenOffAfter);
  }

  /// Somebody uses the device: the picture comes back now, and **the wake
  /// stays set**, so a screen switched off again by hand still comes on.
  static Future<void> interrupt() => _p.interrupt();

  /// Ends the rest and its wake.
  static Future<void> cancel() => _p.cancel();

  /// How rests end, while the app is running.
  static Stream<RestEvent> get events => _p.events;

  /// Android: opens the system's page where the user lets this app lock the
  /// screen, with your [explanation] on it; true when it opened. Elsewhere
  /// nothing has to be allowed and the answer is false.
  static Future<bool> requestScreenOff({required String explanation}) =>
      _p.requestScreenOff(explanation);

  /// Android: gives that power back. An app that holds it cannot be
  /// uninstalled, so call this when the user turns the rest off for good.
  static Future<void> releaseScreenOff() => _p.releaseScreenOff();

  /// Android 10 and later: opens the page for "display over other apps",
  /// needed to come back to the front; true when it opened.
  static Future<bool> requestWake() => _p.requestWake();
}
