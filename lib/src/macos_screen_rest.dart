import 'dart:io';

import 'platform.dart';
import 'process_screen_rest.dart';

/// `pmset` switches the displays off, `caffeinate` on.
final class MacosScreenRest extends ProcessScreenRest {
  /// The arguments are for tests.
  MacosScreenRest({super.run, super.hold});

  /// Called by Flutter.
  static void registerWith() => ScreenRestPlatform.instance = MacosScreenRest();

  @override
  Future<RestSupport> support() async => const RestSupport(
        screenOff: RestAbility.yes,
        wake: RestAbility.yes,
        exactWake: true,
      );

  // -w: ends with this app, even when it is killed.
  @override
  List<String> get holdCommand =>
      <String>['/usr/bin/caffeinate', '-i', '-w', '$pid'];

  @override
  Future<void> screenOff() {
    unlight();
    return run(<String>['/usr/bin/pmset', 'displaysleepnow']);
  }

  // -u: as if somebody had touched the keyboard, for a minute. Nobody has for
  // hours, so with less the display goes off again a second later; the app has
  // this long to hold it on by itself.
  @override
  Future<void> screenOn() =>
      light(<String>['/usr/bin/caffeinate', '-u', '-t', '60']);
}
