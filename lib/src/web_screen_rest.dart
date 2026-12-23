import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'platform.dart';
import 'timed_screen_rest.dart';

/// A page has no power over the screen: only the timer runs here.
final class WebScreenRest extends TimedScreenRest {
  /// Called by Flutter.
  static void registerWith(Registrar registrar) =>
      ScreenRestPlatform.instance = WebScreenRest();
}
