# screen_rest

Let a TV, kiosk or wall board rest: the screen goes **really off** for a while, not just black, and
comes back at a set time with your app in front. Less heat, less power, longer life.

## Install
```sh
flutter pub add screen_rest
```
```dart
import 'package:screen_rest/screen_rest.dart';
```

## Quick start
```dart
await ScreenRest.rest(const Duration(hours: 6));  // off after 5 s, back in 6 h
await ScreenRest.interrupt();                     // somebody is there: picture back, wake kept
await ScreenRest.cancel();                        // no wake either

ScreenRest.events.listen((e) => setState(() => resting = false)); // woke, interrupted
```
Wrap the app in a `RestCurtain`: black until the screen is off, and all there is on a platform that
cannot switch it off. The first key or touch only ends the rest.
```dart
RestCurtain(
  resting: resting,
  onUse: ScreenRest.interrupt,
  note: const Text('Back at 05:12'),
  child: const Board(),
)
```

## Platforms
Ask `ScreenRest.support()` what the device at hand can do.

| | Screen off | Screen back on | App must keep running |
|---|---|---|---|
| Android, Android TV | yes, once allowed | yes, app in front | no |
| macOS | yes | yes | yes |
| Windows | yes | yes | yes |
| Linux: X11, KDE, GNOME, Sway | yes | yes | yes |
| Linux: other Wayland desktops | curtain only | – | yes |
| iOS, iPadOS | curtain, backlight at its lowest | curtain opens | yes, in front |
| Web | curtain only | curtain opens | yes |

- **After the wake** the system's own sleep timer counts again. A board that must stay lit holds the
  screen on itself, for example with `wakelock_plus`.
- **iOS and web cannot** switch a screen off; no app is allowed to.
- A computer that locks with its screen shows its lock screen after the rest, and a locked Mac was
  seen going dark again after half a minute. Turn the lock off on a board.
- GNOME shows its screen saver, which may lock too.
- A Windows laptop with "modern standby" sleeps as soon as its screen is off; the wake is then late.
- Sleep chosen by hand, a closed lid or a TV that cuts its own power cannot be undone by an app.

## Android setup
Without any of this a rest is a dark picture with an inexact wake. In your
`AndroidManifest.xml`, take what you need:
```xml
<!-- Come back to the front (Android 10+); ask with ScreenRest.requestWake(). -->
<uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
<!-- Wake on the minute. Google Play allows the first one only for alarm clocks and calendars. -->
<uses-permission android:name="android.permission.USE_EXACT_ALARM" />
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32" />

<application>
  <!-- Switch the screen off; ask with ScreenRest.requestScreenOff(). -->
  <receiver
      android:name="dev.recepteksi.screen_rest.ScreenOffAdmin"
      android:exported="true"
      android:permission="android.permission.BIND_DEVICE_ADMIN">
    <meta-data android:name="android.app.device_admin" android:resource="@xml/screen_rest_admin" />
    <intent-filter><action android:name="android.app.action.DEVICE_ADMIN_ENABLED" /></intent-filter>
  </receiver>
</application>
```
Switching the screen off makes the app a *device administrator* with one power, locking the screen.
The user allows it on Android's own page, and the app cannot be uninstalled until it is given back:
call `ScreenRest.releaseScreenOff()` when the user turns the rest off for good.

Some TVs have no device administrators (Google's Android 16 TV image is one): `support().screenOff`
is `no`. The rest is then a dark picture, held there if the TV would start its screensaver, else the
TV's own screen timeout switches it off. The wake works in every case.

The wake is an alarm clock where exact alarms are allowed, else an inexact alarm that Doze lets
through, and always a timer too, for TVs that drop alarms. It survives a restart of the device.

## Tested
Every push runs all tests on Linux, Windows, macOS, a browser and Android 7 to 16 and an iPhone simulator, and fails when a line of
Dart, Kotlin or Swift was not run. (Browser code cannot be measured; it has a test for each way through it.)
Also by hand: TV emulators with Android 7 to 17 (off and back on time, on Android 16 with a dark picture), macOS and web.
The commands that switch a real Linux or Windows screen, and an iPhone's backlight, are still to be seen on real devices.

## Example
[`example/`](example) is a small app to run and copy from.

## Licence
MIT
