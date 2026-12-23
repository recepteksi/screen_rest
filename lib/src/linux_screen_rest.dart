import 'dart:io';

import 'platform.dart';
import 'process_screen_rest.dart';

enum _Tool { x11, kde, gnome, sway, none }

/// Linux has no single way: X11 (`xset`), and on Wayland the desktop's own
/// (KDE, GNOME, Sway). Anything else keeps the curtain.
final class LinuxScreenRest extends ProcessScreenRest {
  /// The arguments are for tests.
  LinuxScreenRest({super.run, super.hold, Map<String, String>? environment})
      : _env = environment ?? Platform.environment;

  /// Called by Flutter.
  static void registerWith() => ScreenRestPlatform.instance = LinuxScreenRest();

  final Map<String, String> _env;
  late final Future<_Tool> _tool = _find();
  bool _dpmsWasOff = false;

  Future<_Tool> _find() async {
    final String desktop = (_env['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase();
    final bool wayland = _env['XDG_SESSION_TYPE'] == 'wayland' ||
        (_env['WAYLAND_DISPLAY'] ?? '').isNotEmpty;
    final (_Tool tool, String program) = switch (wayland) {
      false when (_env['DISPLAY'] ?? '').isNotEmpty => (_Tool.x11, 'xset'),
      true when desktop.contains('kde') => (_Tool.kde, 'kscreen-doctor'),
      true when desktop.contains('gnome') => (_Tool.gnome, 'gdbus'),
      true when desktop.contains('sway') => (_Tool.sway, 'swaymsg'),
      _ => (_Tool.none, ''),
    };
    return tool != _Tool.none && await has(program) ? tool : _Tool.none;
  }

  @override
  Future<RestSupport> support() async {
    final RestAbility a =
        await _tool == _Tool.none ? RestAbility.no : RestAbility.yes;
    return RestSupport(screenOff: a, wake: a, exactWake: true);
  }

  @override
  List<String> get holdCommand => <String>[
        'systemd-inhibit',
        '--what=idle:sleep',
        '--who=screen_rest',
        '--why=The screen comes back at a set time',
        // Ends with this app, even when it is killed.
        'tail',
        '--pid=$pid',
        '-f',
        '/dev/null',
      ];

  @override
  Future<void> screenOff() async {
    switch (await _tool) {
      case _Tool.x11:
        // A board often has the display's power saving disabled; "force" needs
        // it, so it is enabled for the rest only.
        _dpmsWasOff = (await run(<String>['xset', 'q'])).contains(
          'DPMS is Disabled',
        );
        if (_dpmsWasOff) await run(<String>['xset', '+dpms']);
        await run(<String>['xset', 'dpms', 'force', 'off']);
      case _Tool.kde:
        await run(<String>['kscreen-doctor', '--dpms', 'off']);
      case _Tool.gnome:
        await run(_gnome(true));
      case _Tool.sway:
        await run(<String>['swaymsg', 'output * power off']);
      case _Tool.none:
        break;
    }
  }

  @override
  Future<void> screenOn() async {
    switch (await _tool) {
      case _Tool.x11:
        await run(<String>['xset', 'dpms', 'force', 'on']);
        // Counts the idle time from now, or it may go off again at once.
        await run(<String>['xset', 's', 'reset']);
        if (_dpmsWasOff) await run(<String>['xset', '-dpms']);
        _dpmsWasOff = false;
      case _Tool.kde:
        await run(<String>['kscreen-doctor', '--dpms', 'on']);
      case _Tool.gnome:
        await run(_gnome(false));
      case _Tool.sway:
        await run(<String>['swaymsg', 'output * power on']);
      case _Tool.none:
        break;
    }
  }

  static List<String> _gnome(bool on) => <String>[
        'gdbus',
        'call',
        '--session',
        '--dest=org.gnome.ScreenSaver',
        '--object-path=/org/gnome/ScreenSaver',
        '--method=org.gnome.ScreenSaver.SetActive',
        '$on',
      ];
}
