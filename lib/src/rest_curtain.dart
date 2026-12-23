import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Black over [child] while [resting]: all there is on a phone or a web page,
/// and what is seen elsewhere until the screen goes off.
///
/// The child is not painted under it and its animations stand still. The
/// first key or touch only calls [onUse] and does not reach the child.
class RestCurtain extends StatefulWidget {
  /// A curtain over [child].
  const RestCurtain({
    super.key,
    required this.resting,
    required this.onUse,
    required this.child,
    this.note,
  });

  /// Whether the curtain is closed.
  final bool resting;

  /// Somebody touched the screen or pressed a key during the rest; usually
  /// calls `ScreenRest.interrupt()` and opens the curtain.
  final VoidCallback onUse;

  /// The app.
  final Widget child;

  /// Something small to show on the black, like "Back at 05:12".
  final Widget? note;

  @override
  State<RestCurtain> createState() => _RestCurtainState();
}

class _RestCurtainState extends State<RestCurtain> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  bool _key(KeyEvent e) {
    if (!widget.resting) return false;
    if (e is KeyDownEvent) widget.onUse();
    return true;
  }

  @override
  Widget build(BuildContext context) => Stack(
        textDirection: TextDirection.ltr,
        fit: StackFit.passthrough,
        children: <Widget>[
          Offstage(
            offstage: widget.resting,
            child: TickerMode(
              enabled: !widget.resting,
              child: ExcludeFocus(
                excluding: widget.resting,
                child: widget.child,
              ),
            ),
          ),
          if (widget.resting)
            Positioned.fill(
              child: MouseRegion(
                cursor: SystemMouseCursors.none,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => widget.onUse(),
                  child: ColoredBox(
                    color: const Color(0xFF000000),
                    child: Center(child: widget.note),
                  ),
                ),
              ),
            ),
        ],
      );
}
