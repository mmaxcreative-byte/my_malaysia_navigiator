import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navigator_app/pages.dart';
import 'package:navigator_app/v6_ui.dart';

void main() {
  testWidgets('V7 hero uses current version and Malaysia tagline',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: HomeHeader()),
    ));
    expect(find.textContaining('V7'), findsOneWidget);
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
