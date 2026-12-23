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

/// A system that needs a moment for everything.
final class _Slow extends TimedScreenRest {
  final Completer<void> lighting = Completer<void>();
  bool held = false;
  bool lit = true;

  Future<void> _moment() => Future<void>.delayed(_off);

  @override
  Future<void> screenOff() async {
    await _moment();
    lit = false;
  }

  @override
  Future<void> screenOn() async {
    if (!lighting.isCompleted) lighting.complete();
    await _moment();
    lit = true;
  }

  @override
  Future<void> holdSystem() async {
    await _moment();
    held = true;
  }

  @override
  Future<void> releaseSystem() async {
    await _moment();
    held = false;
  }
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
      final RestSupport s = await l.support();
      expect((s.screenOff, s.exactWake), (RestAbility.yes, true));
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
    expect(
        () => ScreenRest.rest(const Duration(seconds: 5)), throwsArgumentError);
    expect(
        () => ScreenRest.rest(Duration.zero, screenOffAfter: -_off),
        throwsA(isA<ArgumentError>()
            .having((ArgumentError e) => e.name, 'name', 'duration')));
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
      final RestSupport s = await p.support();
      expect((s.screenOff, s.wake, s.exactWake),
          (RestAbility.yes, RestAbility.yes, true));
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

  // Starting takes a moment (a program is started that keeps the computer
  // awake). What was asked in that moment was lost: the screen went off after
  // a cancel, with no wake to bring it back (2026-12-23).
  group('asked while a rest is still starting', () {
    late List<_Process> holders;

    MacosScreenRest slow() => MacosScreenRest(
          run: run,
          hold: (String p, List<String> a) async {
            await Future<void>.delayed(_off);
            if (a.contains('-u')) return _Process();
            holders.add(_Process());
            return holders.last;
          },
        );

    setUp(() => holders = <_Process>[]);

    test('a cancel ends it: never dark, and the computer may sleep', () async {
      final MacosScreenRest m = slow();
      final List<RestEvent> events = <RestEvent>[];
      m.events.listen(events.add);
      unawaited(m.rest(_rest, _off));
      await m.cancel();
      await Future<void>.delayed(_rest * 2);
      expect(ran, isEmpty, reason: 'the screen stays on');
      expect(events, isEmpty);
      expect(holders.every((_Process p) => p.killed), isTrue);
    });

    test('a touch keeps the screen on, and the wake still comes', () async {
      final MacosScreenRest m = slow();
      final Future<List<RestEvent>> events = m.events.take(2).toList();
      unawaited(m.rest(_rest, _off));
      await m.interrupt();
      expect(await events, <RestEvent>[RestEvent.interrupted, RestEvent.woke]);
      expect(ran, isEmpty, reason: 'the screen stays on');
    });

    test('a second rest replaces it whole', () async {
      final MacosScreenRest m = slow();
      final List<RestEvent> events = <RestEvent>[];
      m.events.listen(events.add);
      unawaited(m.rest(_rest * 20, _rest));
      await m.rest(_rest * 20, _rest);
      await m.cancel();
      await Future<void>.delayed(_rest * 3);
      expect(ran, isEmpty, reason: 'nothing is left of either');
      expect(events, isEmpty);
      expect(holders.every((_Process p) => p.killed), isTrue);
    });

    test('a touch while the screen is going off leaves it on', () async {
      final List<String> order = <String>[];
      final MacosScreenRest m = MacosScreenRest(
        run: (String p, List<String> a) async {
          await Future<void>.delayed(_off);
          order.add('off');
          return ProcessResult(1, 0, '', '');
        },
        hold: (String p, List<String> a) async {
          if (a.contains('-u')) order.add('on');
          return _Process();
        },
      );
      await m.rest(_rest * 20, Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await m.interrupt();
      await m.cancel();
      expect(order, <String>['off', 'on']);
    });

    test('a new rest while the wake is still lighting the screen', () async {
      final _Slow s = _Slow();
      await s.rest(_off, Duration.zero);
      await s.lighting.future;
      await s.rest(_rest * 20, _rest);
      expect(s.held, isTrue, reason: 'the wake let go of the new rest');
      await s.cancel();
      expect(s.held, isFalse);
    });
  });

  test('a touch without a rest, or after one, is told to nobody', () async {
    final _Power power = _Power();
    final WindowsScreenRest w = WindowsScreenRest(power: power);
    final List<RestEvent> events = <RestEvent>[];
    w.events.listen(events.add);
    await w.interrupt();
    await w.rest(_rest, _off);
    await w.cancel();
    await w.interrupt();
    await w.rest(_off, Duration.zero);
    await Future<void>.delayed(_rest);
    await w.interrupt();
    expect(events, <RestEvent>[RestEvent.woke]);
  });

  test('when Dart hears of the end, everything is done', () async {
    final _Slow s = _Slow();
    final Future<void> woke = s.events.first.then((RestEvent _) {
      expect((s.lit, s.held), (true, false));
    });
    await s.rest(_off, Duration.zero);
    await woke;
    await s.rest(_rest, Duration.zero);
    s.lit = false;
    await s.cancel();
    expect((s.lit, s.held), (true, false));
  });

  test('X11: power saving that was on stays on', () async {
    final LinuxScreenRest l = LinuxScreenRest(
      run: (String p, List<String> a) async {
        ran.add('$p ${a.join(' ')}');
        return ProcessResult(1, 0, 'DPMS is Enabled', '');
      },
      hold: hold,
      environment: <String, String>{'DISPLAY': ':0'},
    );
    await l.screenOn();
    await l.screenOff();
    await l.screenOn();
    expect(ran.where((String r) => r.endsWith('dpms')), isEmpty);
  });

  test('X11: disabled by the user later, it is left alone', () async {
    final LinuxScreenRest l = LinuxScreenRest(
        run: run, hold: hold, environment: <String, String>{'DISPLAY': ':0'});
    await l.screenOff();
    await l.screenOn();
    ran.clear();
    await l.screenOn();
    expect(ran, isNot(contains('xset -dpms')));
  });
}
