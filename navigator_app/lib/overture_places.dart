import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';

class OverturePlace {
  const OverturePlace({required this.name, required this.location});
  final String name;
  final LatLng location;
}

/// Pembaca cache Overture Places sebenar; tidak meneka POI yang tiada.
/// Asset contoh kosong sehingga eksport GeoParquet Malaysia dijalankan.
class OverturePlaces {
  const OverturePlaces();

  static List<OverturePlace> parse(String geojson, {int maxItems = 2000}) {
    final value = jsonDecode(geojson);
    if (value is! Map || value['type'] != 'FeatureCollection' ||
        value['features'] is! List) {
      throw const FormatException('Format Overture bukan GeoJSON.');
    }
    final results = <OverturePlace>[];
    if (maxItems < 1) return results;
    for (final feature in value['features'] as List) {
      if (feature is! Map) continue;
      final geometry = feature['geometry'];
      final properties = feature['properties'];
      if (geometry is! Map || geometry['type'] != 'Point' ||
          geometry['coordinates'] is! List || properties is! Map) {
        continue;
      }
      final coords = geometry['coordinates'] as List;
      if (coords.length < 2 || coords[0] is! num || coords[1] is! num) {
        continue;
      }
      final lng = (coords[0] as num).toDouble();
      final lat = (coords[1] as num).toDouble();
      if (!lng.isFinite || !lat.isFinite ||
          lng.abs() > 180 || lat.abs() > 90) {
        continue;
      }
      // Overture Maps 2026 names.primary (the older local exports used name).
      final names = properties['names'];
      final name = properties['name'] ??
          (names is Map ? names['primary'] : null);
      if (name is! String || name.trim().isEmpty) continue;
      results.add(OverturePlace(
          name: name.trim(), location: LatLng(lat, lng)));
      if (results.length >= maxItems) break;
    }
    return results;
  }

  Future<List<OverturePlace>> load() async {
    final raw = await rootBundle.loadString(
        'assets/overture_places.geojson');
    return parse(raw);
  }
}
