import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_rest/screen_rest.dart';

void main() {
  int used = 0;
  int taps = 0;

  Widget app({required bool resting}) => Directionality(
        textDirection: TextDirection.ltr,
        child: RestCurtain(
          resting: resting,
          onUse: () => used++,
          note: const Text('Back at 05:12'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(child: Text('board')),
          ),
        ),
      );

  setUp(() => used = taps = 0);

  testWidgets('open: the app is used as usual', (WidgetTester t) async {
    await t.pumpWidget(app(resting: false));
    expect(find.text('Back at 05:12'), findsNothing);
    await t.tapAt(const Offset(50, 50));
    expect(await t.sendKeyEvent(LogicalKeyboardKey.enter), isFalse,
        reason: 'the app gets its keys');
    expect((used, taps), (0, 1));
  });

  testWidgets('closed: black, and the first touch or key only ends the rest',
      (WidgetTester t) async {
    await t.pumpWidget(app(resting: true));
    expect(find.text('board'), findsNothing, reason: 'not painted');
    expect(find.text('Back at 05:12'), findsOneWidget);
    await t.tapAt(const Offset(50, 50));
    expect((used, taps), (1, 0));
    expect(await t.sendKeyEvent(LogicalKeyboardKey.enter), isTrue);
    expect(used, 2);
  });

  testWidgets('the app keeps its state under the curtain',
      (WidgetTester t) async {
    await t.pumpWidget(app(resting: false));
    final Element before = t.element(find.text('board'));
    await t.pumpWidget(app(resting: true));
    await t.pumpWidget(app(resting: false));
    expect(t.element(find.text('board')), same(before));
  });

  testWidgets('animations stand still under it, and go on after it',
      (WidgetTester t) async {
    for (final bool resting in <bool>[false, true, false]) {
      await t.pumpWidget(app(resting: resting));
      final BuildContext c = t.element(find.text('board', skipOffstage: false));
      expect(TickerMode.valuesOf(c).enabled, !resting);
    }
  });
}
