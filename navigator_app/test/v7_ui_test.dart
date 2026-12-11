import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navigator_app/pages.dart';
import 'package:navigator_app/v6_ui.dart';
import 'package:navigator_app/widgets.dart';
import 'package:navigator_app/models.dart';

void main() {
  testWidgets('Home header keeps brand and small V9 note',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: HomeHeader()),
    ));
    expect(find.text('V9'), findsOneWidget);
    expect(find.textContaining('My Malaysia'), findsOneWidget);
    expect(find.text('Navigasi Pintar untuk Malaysia'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('V7 bottom tabs trigger real callbacks', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: V7BottomNav(
            onHome: () => tapped.add('home'),
            onMap: () => tapped.add('map'),
            onTrips: () => tapped.add('trips'),
            onSettings: () => tapped.add('settings'),
          ),
        ),
      ),
    ));
    for (final label in const ['Utama', 'Peta', 'Perjalanan', 'Tetapan']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(tapped, ['home', 'map', 'trips', 'settings']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Route filter changes the actual visible route cards',
      (tester) async {
    NavRoute route({bool toll = false}) => NavRoute(
      distance: 10000,
      duration: 900,
      coordinates: const [],
      steps: const [],
      hasToll: toll,
      avoidTolls: !toll,
    );
    final toll = route(toll: true);
    final free = route();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RouteOptionsSheet(
          options: [toll, free],
          selected: toll,
          quotes: const {},
          destinationName: 'Bank Islam Putra Heights',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('route-option-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('route-option-1')), findsOneWidget);
    expect(find.textContaining('Bank Islam Putra Heights'), findsOneWidget);

    await tester.tap(find.text('Tanpa Tol'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('route-option-0')), findsNothing);
    expect(find.byKey(const ValueKey('route-option-1')), findsOneWidget);

    await tester.tap(find.text('Bertol'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('route-option-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('route-option-1')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Premium category tile is interactive', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 110,
          width: 100,
          child: V6Tile(
            icon: Icons.home_rounded,
            label: 'Rumah',
            color: const Color(0xFF124EAC),
            onTap: () => tapped = true,
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Rumah'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
