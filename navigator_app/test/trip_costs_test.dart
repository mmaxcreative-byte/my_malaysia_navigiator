import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navigator_app/instructions_ms.dart';
import 'package:navigator_app/mapbox_api.dart';
import 'package:navigator_app/models.dart';
import 'package:navigator_app/toll_api.dart';
import 'package:navigator_app/trip_costs.dart';
import 'package:navigator_app/widgets.dart';

void main() {
  final body = {
    'routes': [
      {
        'entryPlaza': 'AYER HITAM',
        'exitPlaza': 'TELUK PANGLIMA GARANG',
        'rates': [
          {'vehicleClass': 1, 'rateRM': 3.4},
          {'vehicleClass': 2, 'rateRM': 6.8},
          {'vehicleClass': 4, 'rateRM': 1.7},
          {'vehicleClass': 9, 'rateRM': 99},
        ],
      },
    ],
  };

  test('jadual tol dibaca untuk setiap kelas kenderaan 1–5', () {
    final tables = TollRates.parseTables(body);
    expect(tables.keys.toSet(), {1, 2, 4});
    expect(TollRates.parseTable(body), tables[1]);
    expect(TollRates.parseTable(body, vehicleClass: 2)
        [('AYER HITAM', 'TELUK PANGLIMA GARANG')], 680);
    expect(TollRates.quote('Ayer Hitam', 'Teluk Panglima Garang',
        [tables[4]!], vehicleClass: 4), 1.7);
  });

  test('pecahan tol: kadar rata MEX hanya diketahui untuk Kelas 1', () {
    final tables = TollRates.parseTables(body);
    const plazas = [
      'Plaza Tol MEX Seri Kembangan',
      'Tol Plaza Ayer Hitam',
      'Plaza Tol Teluk Panglima Garang',
    ];
    final segs = TollRates.segments(plazas, [tables[1]!])!;
    expect(segs, hasLength(2));
    expect(segs.first.isClosedSystem, isFalse);
    expect(segs.first.amountSen, 220);
    expect(segs.last.exit, 'TELUK PANGLIMA GARANG');
    expect(TollBreakdown(segs).totalRm, 5.6);
    expect(TollRates.totalSen(plazas, [tables[2]!], vehicleClass: 2), isNull);
    expect(
      TollRates.totalSen(plazas.sublist(1), [tables[2]!], vehicleClass: 2),
      680,
    );
    expect(TollRates.displayName('PLAZA TOL AYER HITAM'), 'Ayer Hitam');
    expect(TollRates.displayName('MEX PUTRAJAYA'), 'MEX Putrajaya');
  });

  test('kos minyak sehala dan pilihan kelas', () {
    const settings = TripCostSettings(litresPer100Km: 7, fuelPriceRm: 2);
    expect(settings.fuelCostRm(100000), closeTo(14, 0.0001));
    expect(VehicleClass.fromCode(5), VehicleClass.kelas5);
    expect(VehicleClass.fromCode(42), VehicleClass.kelas1);
    expect(TripCostSettings.validLitres(1), isFalse);
    expect(TripCostSettings.validPrice(1.99), isTrue);
  });

  test('hasil Nominatim ditukar kepada tempat', () {
    final list = MapboxApi.parseNominatim([
      {
        'lat': '2.8260',
        'lon': '101.5040',
        'name': 'Surau Al-Hidayah',
        'display_name': 'Surau Al-Hidayah, Jalan Sultan Abdul Samad, '
            'Banting, Selangor, 42700, Malaysia',
      },
      {'lat': 'x', 'lon': '1', 'name': 'Rosak'},
      {
        'lat': '3.1',
        'lon': '101.6',
        'name': '',
        'display_name': 'Taman Melawati, Kuala Lumpur, Malaysia',
      },
    ]);
    expect(list, hasLength(2));
    expect(list.first.name, 'Surau Al-Hidayah');
    expect(list.first.address, contains('Banting'));
    expect(list.first.address, isNot(contains('Malaysia')));
    expect(list.last.name, 'Taman Melawati');
    expect(MapboxApi.parseNominatim({'error': 'x'}), isEmpty);
  });

  test('papan tanda hijau untuk lebuh raya, biru untuk jalan lain', () {
    NavStep step({String dest = '', String ref = '', bool motorway = false}) =>
        NavStep(
          type: 'off ramp',
          modifier: 'left',
          name: '',
          distance: 0,
          duration: 0,
          location: const LatLng(3, 101),
          destinations: dest,
          ref: ref,
          motorway: motorway,
        );
    expect(isExpresswayStep(step(dest: 'E2: Skudai')), isTrue);
    expect(isExpresswayStep(step(ref: 'E1; AH2')), isTrue);
    expect(isExpresswayStep(step(motorway: true)), isTrue);
    expect(isExpresswayStep(step(ref: 'FT1')), isFalse);
    expect(routeRef(step(ref: 'E1; AH2')), 'E1');
  });

  testWidgets('banner lebuh raya berwarna hijau dengan EXIT dan kod jalan',
      (tester) async {
    const step = NavStep(
      type: 'off ramp',
      modifier: 'slight left',
      name: 'Lebuhraya Utara-Selatan',
      distance: 900,
      duration: 40,
      location: LatLng(3, 101),
      destinations: 'E2: Seremban, Melaka',
      exitNumber: '214',
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ManeuverBanner(step: step, distance: 900)),
    ));
    expect(find.byKey(const ValueKey('sign-expressway')), findsOneWidget);
    expect(find.text('EXIT 214'), findsOneWidget);
    expect(find.text('E2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('helaian kos trip: pecahan tol, minyak dan tukar kelas',
      (tester) async {
    final route = NavRoute(
      distance: 20000,
      duration: 1200,
      coordinates: const [],
      steps: const [],
      hasToll: true,
      tollPlazas: const ['Plaza Tol MEX Putrajaya'],
    );
    TripCostSettings? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TripCostSheet(
          route: route,
          rates: TollRates(),
          settings: const TripCostSettings(
              litresPer100Km: 7, fuelPriceRm: 1.99),
          onSettingsChanged: (s) => changed = s,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Pecahan Tol & Kos Trip'), findsOneWidget);
    expect(find.byKey(const ValueKey('toll-segment-0')), findsOneWidget);
    expect(find.text('Plaza Tol MEX Putrajaya'), findsOneWidget);
    // RM3.50 tol + 20 km × 7 L/100km × RM1.99 = RM6.29
    expect(find.text('RM 6.29'), findsOneWidget);
    expect(find.text('RM 7.00'), findsOneWidget); // pergi-balik
    expect(find.byKey(const ValueKey('tng-balance-tip')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('vehicle-class-2')));
    await tester.pumpAndSettle();
    expect(changed?.vehicleClass, VehicleClass.kelas2);
    expect(find.text('Kadar Kelas 2 tidak tersedia'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kad laluan memaparkan lencana Paling Pantas dan Bebas Tol',
      (tester) async {
    final toll = NavRoute(
      distance: 30000,
      duration: 1500,
      coordinates: const [],
      steps: const [],
      hasToll: true,
    );
    final free = NavRoute(
      distance: 25000,
      duration: 2100,
      coordinates: const [],
      steps: const [],
      avoidTolls: true,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RouteOptionsSheet(
          options: [toll, free],
          selected: toll,
          quotes: {toll: Future.value(4.5)},
          vehicleLabel: 'Kelas 2',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Paling Pantas'), findsOneWidget);
    expect(find.text('Bebas Tol'), findsOneWidget);
    expect(find.text('Paling Dekat'), findsOneWidget);
    expect(find.text('Anggaran tol Kelas 2 • RM 4.50'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
