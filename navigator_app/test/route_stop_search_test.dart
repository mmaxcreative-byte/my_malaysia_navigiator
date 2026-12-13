import 'package:flutter_test/flutter_test.dart';
import 'package:navigator_app/geo_utils.dart';
import 'package:navigator_app/mapbox_api.dart';
import 'package:navigator_app/models.dart';

void main() {
  final api = MapboxApi('test-token');
  const route = [LatLng(3.139, 101.687), LatLng(3.146, 101.690)];

  test('all four stops use the remaining route in Malaysia', () {
    for (final category in ['gas_station', 'restaurant', 'mosque', 'charging_station']) {
      final uri = api.routeStopSearchUri(category, route)!;
      expect(uri.host, 'api.mapbox.com');
      expect(uri.path, '/search/searchbox/v1/category/$category');
      expect(uri.queryParameters['country'], 'MY');
      expect(uri.queryParameters['route'], encodePolyline(route));
      expect(uri.queryParameters['route_geometry'], 'polyline');
      expect(uri.queryParameters['time_deviation'], '5');
      expect(uri.queryParameters['sar_type'], 'isochrone');
      expect(uri.queryParameters.containsKey('proximity'), isFalse);
    }
  });

  test('no route or unsupported category does not make a request', () {
    expect(api.routeStopSearchUri('mosque', [route.first]), isNull);
    expect(api.routeStopSearchUri('unrelated', route), isNull);
  });
}
