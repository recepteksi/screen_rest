import 'dart:async';

import 'package:flutter/foundation.dart';

import 'platform.dart';

/// A rest kept by a timer in the app: every platform but Android. Subclasses
/// fill in what their system can do.
class TimedScreenRest extends ScreenRestPlatform {
  /// A timer that ran while the computer slept is late: the clock is looked
  /// at this often instead.
  static const Duration _look = Duration(seconds: 30);

  final StreamController<RestEvent> _events =
      StreamController<RestEvent>.broadcast();
  Timer? _off;
  Timer? _wake;
  DateTime? _until;
  bool _resting = false;

  /// The clock; replaced in tests.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  @override
  Stream<RestEvent> get events => _events.stream;

  @override
  Future<RestSupport> support() async => const RestSupport(
        screenOff: RestAbility.no,
        wake: RestAbility.no,
        exactWake: true,
      );

  /// Switches the screen off.
  @protected
  Future<void> screenOff() async {}

  /// Switches the screen on.
  @protected
  Future<void> screenOn() async {}

  /// Keeps the system itself from sleeping, or the wake would never come.
  @protected
  Future<void> holdSystem() async {}

  /// Lets it sleep again.
  @protected
  Future<void> releaseSystem() async {}

  @override
  Future<void> rest(Duration duration, Duration screenOffAfter) async {
    await cancel();
    _resting = true;
    _until = now().add(duration);
    await holdSystem();
    _off = Timer(screenOffAfter, () => unawaited(_quietly(screenOff)));
    _arm();
  }

  void _arm() {
    final DateTime? until = _until;
    if (until == null) return;
    final Duration left = until.difference(now());
    if (left <= Duration.zero) {
      unawaited(_wakeUp());
    } else {
      _wake = Timer(left < _look ? left : _look, _arm);
    }
  }

  Future<void> _wakeUp() async {
    _stop();
    _resting = false;
    await _quietly(screenOn);
    await _quietly(releaseSystem);
    _events.add(RestEvent.woke);
  }

  void _stop() {
    _off?.cancel();
    _wake?.cancel();
    _until = null;
  }

  @override
  Future<void> interrupt() async {
    _off?.cancel();
    if (!_resting) return;
    _resting = false;
    await _quietly(screenOn);
    _events.add(RestEvent.interrupted);
  }

  @override
  Future<void> cancel() async {
    if (_until == null) return;
    _stop();
    final bool dark = _resting;
    _resting = false;
    if (dark) await _quietly(screenOn);
    await _quietly(releaseSystem);
  }

  // A system that refuses leaves the curtain. The rest still ends, says so and
  // lets the system sleep again; the error is in the log.
  static Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } on Object catch (e) {
      debugPrint('screen_rest: $e');
    }
  }
}
