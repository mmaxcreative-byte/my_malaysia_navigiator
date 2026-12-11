import 'package:flutter_test/flutter_test.dart';
import 'package:navigator_app/hybrid_routing_api.dart';
import 'package:navigator_app/hybrid_sources.dart';
import 'package:navigator_app/models.dart';
import 'package:navigator_app/overture_places.dart';

void main() {
  test('Real Overture POIs are packaged inside the Android app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final places = await const OverturePlaces().load();
    expect(places.length, greaterThan(1000));
    expect(places.first.name.trim(), isNotEmpty);
    expect(places.every((p) => p.location.lat >= 0.8 &&
        p.location.lat <= 7.7 &&
        p.location.lng >= 99 &&
        p.location.lng <= 119.6), isTrue);
  });

  test('OSRM route geometry must be GeoJSON and real coordinates', () {
    final pts = HybridRoutingApi.parseGeometry({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [101.71, 3.13],
              [101.72, 3.14],
            ],
          },
        },
      ],
    });
    expect(pts.length, 2);
    expect(pts.first.lat, 3.13);
    expect(pts.first.lng, 101.71);
    expect(
      () => HybridRoutingApi.parseGeometry({
        'code': 'NoRoute',
        'routes': [],
      }),
      throwsA(isA<HybridRoutingException>()),
    );
  });

  test('Valhalla request and summary only show data actually returned', () {
    final body = ValhallaEstimateApi.requestBody(const [
      LatLng(3.1, 101.7),
      LatLng(3.3, 101.8),
    ]);
    expect(body['costing'], 'auto');
    expect(body['shape_format'], 'no_shape');
    final estimate = ValhallaEstimateApi.parse({
      'trip': {
        'summary': {'length': 21.2, 'time': 1550}
      }
    });
    expect(estimate.distanceMeters, 21200);
    expect(estimate.durationSeconds, 1550);
    expect(
      () => ValhallaEstimateApi.parse({'trip': {}}),
      throwsA(isA<HybridRoutingException>()),
    );
  });

  test('TomTom count uses present incidents only, no fake zero', () {
    final uri = TomTomTrafficApi.buildUri(
        const LatLng(3.15, 101.74), 'dummy');
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.tomtom.com');
    expect(uri.path, '/traffic/services/5/incidentDetails');
    expect(uri.queryParameters['timeValidityFilter'], 'present');
    expect(TomTomTrafficApi.parseCount({'incidents': [{}, {}]}), 2);
    expect(
      () => TomTomTrafficApi.parseCount({}),
      throwsA(isA<HybridRoutingException>()),
    );
  });

  test('Overture import reads only legitimate points, not sample pins', () {
    final places = OverturePlaces.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature","properties":{"name":"Contoh A"},
         "geometry":{"type":"Point","coordinates":[101.71,3.14]}},
        {"type":"Feature","properties":{"name":"Tidak sah"},
         "geometry":{"type":"Point","coordinates":[300,300]}},
        {"type":"Feature","properties":{"name":""},
         "geometry":{"type":"Point","coordinates":[101.72,3.15]}}
      ]}
    ''');
    expect(places.length, 1);
    expect(places.single.name, 'Contoh A');
    expect(OverturePlaces.parse('{"type":"FeatureCollection","features":[]}'),
        isEmpty);

    // Official 2026 Overture schema has names.primary, not always name.
    final actualSchema = OverturePlaces.parse('''
      {"type":"FeatureCollection","features":[
        {"type":"Feature","properties":{"names":{"primary":"Bank Overture"}},
         "geometry":{"type":"Point","coordinates":[101.6,3.1]}}
      ]}
    ''');
    expect(actualSchema.single.name, 'Bank Overture');
    expect(OverturePlaces.parse('{"type":"FeatureCollection","features":[]}',
      maxItems: 0), isEmpty);
  });

  test('TomTom supports session-only API key, no secret bundled', () {
    const api = TomTomTrafficApi(runtimeKey: 'test-session-key');
    expect(api.configured, isTrue);
    expect(api.effectiveKey, 'test-session-key');
    expect(TomTomTrafficApi.buildUri(
      const LatLng(3.15, 101.74), api.effectiveKey,
    ).queryParameters['key'], 'test-session-key');
  });
}
