import 'dart:io';

import 'package:flutter/foundation.dart';

import 'timed_screen_rest.dart';

/// Starts a program; replaced in tests.
typedef Run = Future<ProcessResult> Function(String program, List<String> args);

/// Starts a program that keeps running; replaced in tests.
typedef Hold = Future<Process> Function(String program, List<String> args);

/// macOS and Linux: the system's own command line tools do the work.
abstract class ProcessScreenRest extends TimedScreenRest {
  /// The arguments are for tests.
  ProcessScreenRest({Run? run, Hold? hold})
      : _run = run ?? Process.run,
        _hold = hold ?? Process.start;

  final Run _run;
  final Hold _hold;
  Process? _holder;
  Process? _lamp;

  /// The command that keeps the system awake while it runs; null: none.
  List<String>? get holdCommand;

  /// Runs [command] and answers its output. Throws a [ProcessException] when
  /// it fails.
  @protected
  Future<String> run(List<String> command) async {
    final List<String> args = command.sublist(1);
    final ProcessResult r = await _run(command.first, args);
    if (r.exitCode != 0) {
      throw ProcessException(
          command.first, args, '${r.stderr}'.trim(), r.exitCode);
    }
    return '${r.stdout}';
  }

  /// Starts [command], which keeps the screen lit while it runs.
  @protected
  Future<void> light(List<String> command) async {
    _lamp?.kill();
    _lamp = await _hold(command.first, command.sublist(1));
  }

  /// Ends [light].
  @protected
  void unlight() {
    _lamp?.kill();
    _lamp = null;
  }

  /// Whether [program] is there.
  @protected
  Future<bool> has(String program) async {
    try {
      return (await _run('which', <String>[program])).exitCode == 0;
    } on ProcessException catch (e) {
      debugPrint('screen_rest: cannot look for $program: $e');
      return false;
    }
  }

  @override
  Future<void> holdSystem() async {
    final List<String>? c = holdCommand;
    if (c == null) return;
    try {
      _holder = await _hold(c.first, c.sublist(1));
    } on ProcessException catch (e) {
      // The rest still works on a system that never sleeps.
      debugPrint('screen_rest: the system may sleep during the rest: $e');
      _holder = null;
    }
  }

  @override
  Future<void> releaseSystem() async {
    _holder?.kill();
    _holder = null;
  }
}
