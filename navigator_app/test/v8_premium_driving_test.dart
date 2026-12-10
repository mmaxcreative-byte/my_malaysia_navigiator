import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navigator_app/models.dart';
import 'package:navigator_app/widgets.dart';

void main() {
  testWidgets('V8.1 maneuver uses premium blue banner and shows next turn', (tester) async {
    const first = NavStep(
      type: 'turn',
      modifier: 'left',
      name: 'Jalan 6C/6',
      distance: 70,
      duration: 10,
      location: LatLng(3.2, 101.6),
    );
    const second = NavStep(
      type: 'turn',
      modifier: 'right',
      name: 'Jalan 6B/11',
      distance: 100,
      duration: 20,
      location: LatLng(3.2, 101.61),
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(child: ManeuverBanner(
          step: first,
          distance: 70,
          next: second,
        )),
      ),
    ));
    expect(find.text('70 m'), findsOneWidget);
    expect(find.textContaining('Belok kiri'), findsWidgets);
    expect(find.textContaining('Kemudian'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('V8.1 premium trip bar actions remain functional', (tester) async {
    var menu = 0;
    var overview = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TripBar(
        remainingDuration: 1980,
        remainingDistance: 32000,
        onMenu: () => menu++,
        onOverview: () => overview++,
      )),
    ));
    expect(find.textContaining('33 min'), findsOneWidget);
    await tester.tap(find.byTooltip('Menu navigasi'));
    await tester.tap(find.byTooltip('Gambaran laluan'));
    expect(menu, 1);
    expect(overview, 1);
    expect(tester.takeException(), isNull);
  });
}
