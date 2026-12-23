import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_rest/screen_rest.dart';
import 'package:screen_rest/src/android_screen_rest.dart';
import 'package:screen_rest/src/ios_screen_rest.dart';
import 'package:screen_rest/src/linux_screen_rest.dart';
import 'package:screen_rest/src/macos_screen_rest.dart';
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
}
