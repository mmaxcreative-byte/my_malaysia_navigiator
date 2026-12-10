import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:navigator_app/driving_camera.dart';
import 'package:navigator_app/hybrid_routing_api.dart';
import 'package:navigator_app/models.dart';
import 'package:navigator_app/widgets.dart';

void main() {
  test('V8 OSRM request preserves Malaysian coordinate order and no traffic claim', () {
    final uri = HybridRoutingApi.buildUri(const [
      LatLng(3.003, 101.800),
      LatLng(2.995, 101.580),
    ]);
    expect(uri.scheme, 'https');
    expect(uri.host, 'router.project-osrm.org');
    expect(uri.path, contains('101.800000,3.003000;101.580000,2.995000'));
    expect(uri.queryParameters['overview'], 'false');
    expect(uri.queryParameters['steps'], 'false');
    expect(uri.queryParameters['alternatives'], 'false');
    expect(() => HybridRoutingApi.buildUri(const [LatLng(3, 101)]),
        throwsA(isA<HybridRoutingException>()));
    expect(() => HybridRoutingApi.buildUri(
      const [LatLng(3, 101), LatLng(3, 102)],
      baseUrl: 'http://example.org',
    ), throwsA(isA<HybridRoutingException>()));
  });

  test('V8 OSRM parser rejects malformed or zero estimates', () {
    final estimate = HybridRoutingApi.parseEstimate({
      'code': 'Ok',
      'routes': [
        {'distance': 12000.5, 'duration': 950.0},
      ],
    });
    expect(estimate.distanceMeters, 12000.5);
    expect(estimate.durationSeconds, 950);
    expect(() => HybridRoutingApi.parseEstimate({
      'code': 'NoRoute',
      'routes': [],
    }), throwsA(isA<HybridRoutingException>()));
    expect(() => HybridRoutingApi.parseEstimate({
      'code': 'Ok',
      'routes': [{'distance': 0, 'duration': 20}],
    }), throwsA(isA<HybridRoutingException>()));
  });

  test('V8 driving camera adapts to speed and approaching maneuvers', () {
    final highway = DrivingCameraPolicy.zoom(
        speedKmh: 110, maneuverMeters: 2500);
    final junction = DrivingCameraPolicy.zoom(
        speedKmh: 35, maneuverMeters: 90);
    expect(junction, greaterThan(highway));
    expect(DrivingCameraPolicy.pitch(
      show3d: true,
      maneuverMeters: 100,
    ), 48);
    expect(DrivingCameraPolicy.pitch(
      show3d: false,
      maneuverMeters: 100,
    ), 0);
    expect(DrivingCameraPolicy.zoom(
      speedKmh: double.nan,
      maneuverMeters: double.infinity,
    ), inInclusiveRange(14.5, 18.2));
  });

  testWidgets('OSM comparison only starts after explicit tap',
      (tester) async {
    var calls = 0;
    final route = NavRoute(
      distance: 14000,
      duration: 1000,
      coordinates: const [],
      steps: const [],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RouteOptionsSheet(
          options: [route],
          selected: route,
          quotes: const {},
          destinationName: 'Bank Islam Putra Heights',
          compareOsm: () async {
            calls++;
            return const HybridRouteEstimate(
              distanceMeters: 15500,
              durationSeconds: 1200,
            );
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(calls, 0);
    final button = find.byKey(const ValueKey('compare-osm-v8'));
    await tester.scrollUntilVisible(button, 180);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byKey(const ValueKey('osm-estimate-v8')), findsOneWidget);
    expect(find.textContaining('status tol tidak diketahui'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
