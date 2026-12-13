import 'package:flutter_test/flutter_test.dart';
import 'package:navigator_app/geo_utils.dart';
import 'package:navigator_app/mapbox_api.dart';
import 'package:navigator_app/models.dart';

void main() {
  const route = [LatLng(3.139, 101.687), LatLng(3.149, 101.687)];

  test('OSM category uses the route corridor without any key', () {
    final uri = MapboxApi.routeStopSearchUri('mosque', route)!;
    expect(uri.host, 'overpass-api.de');
    expect(uri.queryParameters.keys, ['data']);
    final query = uri.queryParameters['data']!;
    expect(query, contains('around:1200,3.13900,101.68700,3.14900,101.68700'));
    expect(query, contains('["amenity"="place_of_worship"]["religion"="muslim"]'));
    for (final category in ['gas_station', 'restaurant', 'charging_station']) {
      expect(MapboxApi.routeStopSearchUri(category, route), isNotNull);
    }
    expect(MapboxApi.routeStopSearchUri('mosque', [route.first]), isNull);
    expect(MapboxApi.routeStopSearchUri('unrelated', route), isNull);
  });

  test('corridor is limited to 40 km ahead', () {
    const origin = LatLng(3.0, 101.7);
    final corridor = MapboxApi.routeStopCorridor(
        [origin, const LatLng(4.1, 101.7)]);
    expect(distanceBetween(origin, corridor.last), closeTo(40000, 1));
  });

  test('named nodes and way centres are ordered and distant places excluded', () {
    final result = MapboxApi.parseRouteStops({
      'elements': [
        {'center': {'lat': 3.148, 'lon': 101.687}, 'tags': {'name': 'Second'}},
        {'lat': 3.141, 'lon': 101.687, 'tags': {'name': 'First'}},
        {'lat': 3.140, 'lon': 101.71, 'tags': {'name': 'Off route'}},
      ],
    }, route);
    expect(result.map((p) => p.name).toList(), ['First', 'Second']);
  });
}
