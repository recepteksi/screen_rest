import 'dart:async';

import 'package:flutter/services.dart';

import 'platform.dart';

/// Android: everything happens on the native side, which also works while the
/// app is not running.
final class AndroidScreenRest extends ScreenRestPlatform {
  /// Called by Flutter before `main`, when no channel can be used yet.
  static void registerWith() =>
      ScreenRestPlatform.instance = AndroidScreenRest();

  static const MethodChannel _channel = MethodChannel('screen_rest');
  late final StreamController<RestEvent> _events =
      StreamController<RestEvent>.broadcast(onListen: _hear);

  void _hear() => _channel.setMethodCallHandler((MethodCall c) async {
        for (final RestEvent e in RestEvent.values) {
          if (e.name == c.method) _events.add(e);
        }
      });

  @override
  Stream<RestEvent> get events => _events.stream;

  @override
  Future<RestSupport> support() async {
    final Map<String, Object?> m =
        (await _channel.invokeMapMethod<String, Object?>('support'))!;
    return RestSupport(
      screenOff: RestAbility.values.byName(m['screenOff']! as String),
      wake: RestAbility.values.byName(m['wake']! as String),
      exactWake: m['exactWake']! as bool,
    );
  }

  @override
  Future<void> rest(Duration duration, Duration screenOffAfter) =>
      _channel.invokeMethod<void>('rest', <String, Object?>{
        'ms': duration.inMilliseconds,
        'offAfterMs': screenOffAfter.inMilliseconds,
      });

  @override
  Future<void> interrupt() => _channel.invokeMethod<void>('interrupt');

  @override
  Future<void> cancel() => _channel.invokeMethod<void>('cancel');

  @override
  Future<bool> requestScreenOff(String explanation) async =>
      await _channel.invokeMethod<bool>('requestScreenOff', explanation) ??
      false;

  @override
  Future<void> releaseScreenOff() =>
      _channel.invokeMethod<void>('releaseScreenOff');

  @override
  Future<bool> requestWake() async =>
      await _channel.invokeMethod<bool>('requestWake') ?? false;
}
