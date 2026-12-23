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

  Future<void> _last = Future<void>.value();

  /// One thing at a time, in the order it was asked for. Starting a rest or
  /// switching a screen takes a moment, and a cancel or a touch in it was lost:
  /// the screen went off afterwards, with nothing left to bring it back.
  Future<void> _inTurn(Future<void> Function() work) =>
      _last = _last.then((_) => work());

  @override
  Future<void> rest(Duration duration, Duration screenOffAfter) =>
      _inTurn(() async {
        await _end();
        _resting = true;
        final DateTime until = _until = now().add(duration);
        await _quietly(holdSystem);
        _off = Timer(screenOffAfter, () {
          unawaited(_inTurn(() async {
            if (_resting && _until == until) await _quietly(screenOff);
          }));
        });
        _arm(until);
      });

  void _arm(DateTime until) {
    final Duration left = until.difference(now());
    if (left <= Duration.zero) {
      unawaited(_inTurn(() => _wakeUp(until)));
    } else {
      _wake = Timer(left < _look ? left : _look, () => _arm(until));
    }
  }

  Future<void> _wakeUp(DateTime until) async {
    if (_until != until) return; // Ended or replaced just before.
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
  Future<void> interrupt() => _inTurn(() async {
        _off?.cancel();
        if (!_resting) return;
        _resting = false;
        await _quietly(screenOn);
        _events.add(RestEvent.interrupted);
      });

  @override
  Future<void> cancel() => _inTurn(_end);

  Future<void> _end() async {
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
