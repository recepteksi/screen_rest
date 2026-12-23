import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:screen_rest/screen_rest.dart';

/// `--dart-define=AUTO=true` starts one short rest by itself and prints what
/// happens.
const bool _auto = bool.fromEnvironment('AUTO');

void main() => runApp(const MaterialApp(home: Board()));

/// A board that can rest for 20 seconds.
class Board extends StatefulWidget {
  /// The only screen.
  const Board({super.key});

  @override
  State<Board> createState() => _BoardState();
}

class _BoardState extends State<Board> {
  late final StreamSubscription<RestEvent> _events;
  RestSupport? _support;
  bool _resting = false;
  String _last = 'nothing yet';

  @override
  void initState() {
    super.initState();
    _events = ScreenRest.events.listen((RestEvent e) {
      debugPrint('screen_rest: ${e.name}');
      setState(() {
        _resting = false;
        _last = e.name;
      });
    });
    unawaited(_look().then((_) => _auto ? _rest() : null));
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    super.dispose();
  }

  Future<void> _look() async {
    final RestSupport s = await ScreenRest.support();
    debugPrint('screen_rest: $s');
    if (mounted) setState(() => _support = s);
  }

  Future<void> _rest() async {
    setState(() => _resting = true);
    debugPrint('screen_rest: rest');
    await ScreenRest.rest(
      const Duration(seconds: 20),
      screenOffAfter: const Duration(seconds: 3),
    );
  }

  @override
  Widget build(BuildContext context) => RestCurtain(
    resting: _resting,
    onUse: () => unawaited(ScreenRest.interrupt()),
    note: const Text(
      'Back in 20 seconds',
      style: TextStyle(color: Colors.white24, fontSize: 16),
    ),
    child: Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: <Widget>[
            Text('Screen off: ${_support?.screenOff.name}'),
            Text('Wake: ${_support?.wake.name}'),
            Text('Last rest ended: $_last'),
            FilledButton(
              autofocus: true,
              onPressed: _rest,
              child: const Text('Rest for 20 seconds'),
            ),
            if (_support?.screenOff == RestAbility.needsPermission)
              TextButton(
                onPressed: () => ScreenRest.requestScreenOff(
                  explanation: 'Lets this board switch the screen off.',
                ),
                child: const Text('Allow switching the screen off'),
              ),
            if (_support?.wake == RestAbility.needsPermission)
              const TextButton(
                onPressed: ScreenRest.requestWake,
                child: Text('Allow coming back by itself'),
              ),
            TextButton(onPressed: _look, child: const Text('Look again')),
          ],
        ),
      ),
    ),
  );
}
