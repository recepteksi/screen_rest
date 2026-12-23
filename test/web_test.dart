@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:screen_rest/screen_rest.dart';
import 'package:screen_rest/src/web_screen_rest.dart';

void main() {
  test('in a browser the time runs; the screen is not in our hands', () async {
    WebScreenRest.registerWith(webPluginRegistrar);
    expect((await ScreenRest.support()).screenOff, RestAbility.no);
    final Future<RestEvent> event = ScreenRest.events.first;
    await ScreenRest.rest(
      const Duration(milliseconds: 60),
      screenOffAfter: const Duration(milliseconds: 10),
    );
    expect(await event, RestEvent.woke);
  });
}
