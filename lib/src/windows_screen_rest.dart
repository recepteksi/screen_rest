import 'dart:ffi';

import 'platform.dart';
import 'timed_screen_rest.dart';

typedef _PostC = Int32 Function(IntPtr, Uint32, UintPtr, IntPtr);
typedef _PostDart = int Function(int, int, int, int);
typedef _StateC = Uint32 Function(Uint32);
typedef _StateDart = int Function(int);
typedef _MouseC = Void Function(Uint32, Int32, Int32, Uint32, UintPtr);
typedef _MouseDart = void Function(int, int, int, int, int);

/// The Win32 calls; replaced in tests.
class WindowsPower {
  late final DynamicLibrary _user = DynamicLibrary.open('user32.dll');
  late final _PostDart _post =
      _user.lookupFunction<_PostC, _PostDart>('PostMessageW');
  late final _MouseDart _mouse =
      _user.lookupFunction<_MouseC, _MouseDart>('mouse_event');
  late final _StateDart _state = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<_StateC, _StateDart>('SetThreadExecutionState');

  static const int _everyWindow = 0xffff; // HWND_BROADCAST
  static const int _systemCommand = 0x0112; // WM_SYSCOMMAND
  static const int _monitorPower = 0xf170; // SC_MONITORPOWER
  static const int _powerOff = 2;
  static const int _mouseMove = 0x0001; // MOUSEEVENTF_MOVE
  static const int _continuous = 0x80000000; // ES_CONTINUOUS
  static const int _system = 0x00000001; // ES_SYSTEM_REQUIRED
  static const int _display = 0x00000002; // ES_DISPLAY_REQUIRED

  /// Switches the monitors off.
  void off() => _post(_everyWindow, _systemCommand, _monitorPower, _powerOff);

  /// Since Windows 8 only input switches a monitor on, so the mouse is moved
  /// there and back.
  void on() {
    _state(_system | _display);
    _mouse(_mouseMove, 1, 0, 0, 0);
    _mouse(_mouseMove, -1, 0, 0, 0);
  }

  /// Keeps the computer from sleeping, or lets it sleep again.
  void hold(bool on) => _state(on ? _continuous | _system : _continuous);
}

/// Windows, by calls into the system's own libraries.
final class WindowsScreenRest extends TimedScreenRest {
  /// [power] is for tests.
  WindowsScreenRest({WindowsPower? power}) : _power = power ?? WindowsPower();

  /// Called by Flutter.
  static void registerWith() =>
      ScreenRestPlatform.instance = WindowsScreenRest();

  final WindowsPower _power;

  @override
  Future<RestSupport> support() async => const RestSupport(
        screenOff: RestAbility.yes,
        wake: RestAbility.yes,
        exactWake: true,
      );

  @override
  Future<void> screenOff() async => _power.off();

  @override
  Future<void> screenOn() async => _power.on();

  @override
  Future<void> holdSystem() async => _power.hold(true);

  @override
  Future<void> releaseSystem() async => _power.hold(false);
}
