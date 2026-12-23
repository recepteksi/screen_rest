import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_rest/screen_rest.dart';
import 'package:screen_rest/src/android_screen_rest.dart';
import 'package:screen_rest/src/ios_screen_rest.dart';
import 'package:screen_rest/src/linux_screen_rest.dart';
import 'package:screen_rest/src/macos_screen_rest.dart';
import 'package:screen_rest/src/timed_screen_rest.dart';
import 'package:screen_rest/src/windows_screen_rest.dart';

const Duration _off = Duration(milliseconds: 20);
const Duration _rest = Duration(milliseconds: 80);

final class _Process extends Fake implements Process {
  bool killed = false;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => killed = true;
}

final class _Power extends WindowsPower {
  final List<String> calls = <String>[];

  @override
  void off() => calls.add('off');

  @override
  void on() => calls.add('on');

  @override
  void hold(bool on) => calls.add(on ? 'hold' : 'release');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> ran;
  late _Process holder;
  late List<String> held;

  Future<ProcessResult> run(String p, List<String> a) async {
    ran.add('$p ${a.join(' ')}');
    return ProcessResult(1, 0, a.contains('q') ? 'DPMS is Disabled' : '', '');
  }

  Future<Process> hold(String p, List<String> a) async {
    held.add('$p ${a.join(' ')}');
    return holder;
  }

  setUp(() {
    ran = <String>[];
    held = <String>[];
    holder = _Process();
  });

  test('macOS: off, on, and the system may sleep again after it', () async {
    final MacosScreenRest m = MacosScreenRest(run: run, hold: hold);
    final Future<RestEvent> event = m.events.first;
    await m.rest(_rest, _off);
    expect(ran, isEmpty, reason: 'time to read the last word');
    expect(holder.killed, isFalse);
    expect(await event, RestEvent.woke);
    expect(ran, <String>['/usr/bin/pmset displaysleepnow']);
    // Lit for a minute: with two seconds a Mac nobody had touched for an hour
    // went dark again right after the wake.
    expect(held, <String>[
      '/usr/bin/caffeinate -i -w $pid',
      '/usr/bin/caffeinate -u -t 60',
    ]);
    expect(holder.killed, isTrue);
  });

  test('a tool that fails still lets the rest end on time', () async {
    final MacosScreenRest m = MacosScreenRest(
      run: (String p, List<String> a) async => ProcessResult(1, 1, '', 'no'),
      hold: (String p, List<String> a) => throw ProcessException(p, a),
    );
    final Future<RestEvent> event = m.events.first;
    await m.rest(_rest, _off);
    expect(await event, RestEvent.woke);
  });

  // The screen tool failed once: the curtain stayed closed because no event
  // came, and the computer was never allowed to sleep again (2026-12-23).
  test('a screen that refuses to come on ends the rest all the same', () async {
    MacosScreenRest refusing() => MacosScreenRest(
          run: run,
          hold: (String p, List<String> a) async => a.contains('-u')
              ? throw ProcessException(p, a, 'refused')
              : holder,
        );
    final MacosScreenRest used = refusing();
    final Future<RestEvent> event = used.events.first;
    await used.rest(const Duration(minutes: 1), _off);
    await used.interrupt();
    expect(await event, RestEvent.interrupted);
    await used.cancel();
    expect(holder.killed, isTrue);

    holder = _Process();
    final MacosScreenRest cancelled = refusing();
    await cancelled.rest(const Duration(minutes: 1), _off);
    await cancelled.cancel();
    expect(holder.killed, isTrue, reason: 'the system may sleep again');
  });

  test('used before the screen goes off: it stays on, the wake comes',
      () async {
    final _Power power = _Power();
    final WindowsScreenRest w = WindowsScreenRest(power: power);
    final Future<List<RestEvent>> events = w.events.take(2).toList();
    await w.rest(_rest, _off);
    await w.interrupt();
    await w.interrupt();
    expect(await events, <RestEvent>[RestEvent.interrupted, RestEvent.woke]);
    expect(power.calls, <String>['hold', 'on', 'on', 'release']);
  });

  test('a cancelled rest neither goes dark nor wakes', () async {
    final _Power power = _Power();
    final WindowsScreenRest w = WindowsScreenRest(power: power);
    final List<RestEvent> events = <RestEvent>[];
    w.events.listen(events.add);
    await w.rest(_rest, _off);
    await w.cancel();
    await Future<void>.delayed(_rest * 2);
    expect(events, isEmpty);
    expect(power.calls, <String>['hold', 'on', 'release']);
  });

  test('a second rest replaces the first', () async {
    final _Power power = _Power();
    final WindowsScreenRest w = WindowsScreenRest(power: power);
    final List<RestEvent> events = <RestEvent>[];
    w.events.listen(events.add);
    await w.rest(_rest, _off);
    await w.rest(_rest * 3, _off);
    await Future<void>.delayed(_rest * 2);
    expect(events, isEmpty);
    await Future<void>.delayed(_rest * 2);
    expect(events, <RestEvent>[RestEvent.woke]);
  });

  group('Linux', () {
    LinuxScreenRest linux(Map<String, String> env) =>
        LinuxScreenRest(run: run, hold: hold, environment: env);

    test('X11: power saving is enabled for the rest only', () async {
      final LinuxScreenRest l = linux(<String, String>{'DISPLAY': ':0'});
      expect((await l.support()).screenOff, RestAbility.yes);
      final Future<RestEvent> event = l.events.first;
      await l.rest(_rest, _off);
      await event;
      expect(ran, <String>[
        'which xset',
        'xset q',
        'xset +dpms',
        'xset dpms force off',
        'xset dpms force on',
        'xset s reset',
        'xset -dpms',
      ]);
    });

    test('Wayland: the way of each desktop, or an honest no', () async {
      for (final (String desktop, String off) in <(String, String)>[
        ('KDE', 'kscreen-doctor --dpms off'),
        (
          'ubuntu:GNOME',
          'gdbus call --session --dest=org.gnome.ScreenSaver '
              '--object-path=/org/gnome/ScreenSaver '
              '--method=org.gnome.ScreenSaver.SetActive true'
        ),
        ('sway', 'swaymsg output * power off'),
      ]) {
        ran.clear();
        await linux(<String, String>{
          'XDG_SESSION_TYPE': 'wayland',
          'DISPLAY': ':0', // Xwayland: xset would do nothing.
          'XDG_CURRENT_DESKTOP': desktop,
        }).screenOff();
        expect(ran.last, off);
      }
      final LinuxScreenRest other = linux(<String, String>{
        'WAYLAND_DISPLAY': 'wayland-0',
        'XDG_CURRENT_DESKTOP': 'weston',
      });
      expect((await other.support()).screenOff, RestAbility.no);
    });

    test('a missing tool is an honest no', () async {
      final LinuxScreenRest l = LinuxScreenRest(
        run: (String p, List<String> a) async => ProcessResult(1, 1, '', ''),
        environment: <String, String>{'DISPLAY': ':0'},
      );
      expect((await l.support()).screenOff, RestAbility.no);
    });
  });

  group('channel', () {
    const MethodChannel channel = MethodChannel('screen_rest');
    final List<MethodCall> calls = <MethodCall>[];
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (MethodCall c) async {
        calls.add(c);
        return switch (c.method) {
          'support' => <String, Object>{
              'screenOff': 'needsPermission',
              'wake': 'yes',
              'exactWake': false,
            },
          'requestScreenOff' => true,
          _ => null,
        };
      });
    });

    test('Android: calls and events', () async {
      ScreenRestPlatform.instance = AndroidScreenRest();
      final RestSupport s = await ScreenRest.support();
      expect(s.screenOff, RestAbility.needsPermission);
      expect(s.exactWake, isFalse);
      await ScreenRest.rest(const Duration(minutes: 1));
      expect(calls.last.arguments,
          <String, Object?>{'ms': 60000, 'offAfterMs': 5000});
      expect(await ScreenRest.requestScreenOff(explanation: 'why'), isTrue);
      expect(calls.last.arguments, 'why');
      final Future<RestEvent> event = ScreenRest.events.first;
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('woke')),
        (_) {},
      );
      expect(await event, RestEvent.woke);
    });

    test('iOS: dims, and gives the light back', () async {
      final IosScreenRest i = IosScreenRest();
      final Future<RestEvent> event = i.events.first;
      await i.rest(_rest, _off);
      await event;
      expect(calls.map((MethodCall c) => c.method), <String>['dim', 'undim']);
    });
  });

  test('a rest of no length is refused', () {
    expect(() => ScreenRest.rest(Duration.zero), throwsArgumentError);
    expect(
        () => ScreenRest.rest(const Duration(seconds: 3)), throwsArgumentError);
  });

  test('Android: touching, cancelling and the pages reach the system',
      () async {
    const MethodChannel channel = MethodChannel('screen_rest');
    final List<String> asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall c) async {
      asked.add(c.method);
      return null;
    });
    AndroidScreenRest.registerWith();
    await ScreenRest.interrupt();
    await ScreenRest.cancel();
    await ScreenRest.releaseScreenOff();
    expect(await ScreenRest.requestWake(), isFalse);
    expect(await ScreenRest.requestScreenOff(explanation: ''), isFalse);
    expect(asked, <String>[
      'interrupt',
      'cancel',
      'releaseScreenOff',
      'requestWake',
      'requestScreenOff',
    ]);
  });

  test('without a platform the time runs, and nothing has to be allowed',
      () async {
    ScreenRestPlatform.instance = TimedScreenRest();
    expect(
      '${await ScreenRest.support()}',
      'RestSupport(screenOff: no, wake: no, exactWake: true)',
    );
    expect(await ScreenRest.requestWake(), isFalse);
    expect(await ScreenRest.requestScreenOff(explanation: 'why'), isFalse);
    await ScreenRest.releaseScreenOff();
    final Future<RestEvent> event = ScreenRest.events.first;
    await ScreenRest.rest(_rest, screenOffAfter: _off);
    expect(await event, RestEvent.woke);
  });

  test('Flutter registers it, and every computer says what it can', () async {
    for (final (void Function() register, Matcher type)
        in <(void Function(), Matcher)>[
      (MacosScreenRest.registerWith, isA<MacosScreenRest>()),
      (LinuxScreenRest.registerWith, isA<LinuxScreenRest>()),
      (WindowsScreenRest.registerWith, isA<WindowsScreenRest>()),
      (IosScreenRest.registerWith, isA<IosScreenRest>()),
    ]) {
      register();
      expect(ScreenRestPlatform.instance, type);
    }
    for (final ScreenRestPlatform p in <ScreenRestPlatform>[
      MacosScreenRest(run: run, hold: hold),
      WindowsScreenRest(power: _Power()),
    ]) {
      expect((await p.support()).screenOff, RestAbility.yes);
    }
  });

  test('Linux: on again the way it went off', () async {
    for (final (String desktop, String on) in <(String, String)>[
      ('KDE', 'kscreen-doctor --dpms on'),
      (
        'GNOME',
        'gdbus call --session --dest=org.gnome.ScreenSaver '
            '--object-path=/org/gnome/ScreenSaver '
            '--method=org.gnome.ScreenSaver.SetActive false'
      ),
      ('sway', 'swaymsg output * power on'),
    ]) {
      await LinuxScreenRest(run: run, hold: hold, environment: <String, String>{
        'XDG_SESSION_TYPE': 'wayland',
        'XDG_CURRENT_DESKTOP': desktop,
      }).screenOn();
      expect(ran.last, on);
    }
    ran.clear();
    final LinuxScreenRest none =
        LinuxScreenRest(run: run, hold: hold, environment: <String, String>{});
    final Future<RestEvent> event = none.events.first;
    await none.rest(_rest, _off);
    expect(await event, RestEvent.woke, reason: 'the curtain still opens');
    expect(ran, isEmpty);
  });

  test('a computer without the tool "which" is an honest no', () async {
    final LinuxScreenRest l = LinuxScreenRest(
      run: (String p, List<String> a) => throw ProcessException(p, a),
      environment: <String, String>{'DISPLAY': ':0'},
    );
    expect((await l.support()).screenOff, RestAbility.no);
  });

  test('the clock is looked at again and again, and the wake is on time', () {
    fakeAsync((FakeAsync time) {
      final _Power power = _Power();
      final WindowsScreenRest w = WindowsScreenRest(power: power);
      final List<RestEvent> events = <RestEvent>[];
      w.events.listen(events.add);
      w.now = () => DateTime(2026).add(time.elapsed);
      unawaited(w.rest(const Duration(minutes: 2), _off));
      time.elapse(const Duration(seconds: 119));
      expect(events, isEmpty);
      time.elapse(const Duration(seconds: 2));
      expect(events, <RestEvent>[RestEvent.woke]);
      expect(power.calls, <String>['hold', 'off', 'on', 'release']);
    });
  });

  test('the real calls: off, on, and the computer may sleep', testOn: 'windows',
      () {
    WindowsPower()
      ..hold(true)
      ..off()
      ..on()
      ..hold(false);
  });

  test('the real tools answer', testOn: 'mac-os || linux', () async {
    // ignore: invalid_use_of_protected_member
    final Future<bool> Function(String) has = LinuxScreenRest().has;
    expect(await has('sh'), isTrue);
    expect(await has('no-such-tool'), isFalse);
  });
}
