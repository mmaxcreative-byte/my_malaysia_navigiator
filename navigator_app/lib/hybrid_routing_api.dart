import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Perbandingan OpenStreetMap/OSRM untuk tujuan ujian sahaja.
///
/// Tidak digunakan bagi navigasi aktif, pemilihan tanpa tol, ETA trafik
/// langsung, paparan lorong, atau pengiraan caj tol. Permintaan ke server
/// demonstrasi dibuat *hanya* selepas pengguna menekan butang.
class HybridRouteEstimate {
  const HybridRouteEstimate({
    required this.distanceMeters,
    required this.durationSeconds,
    this.provider = 'OpenStreetMap / OSRM',
  });

  final double distanceMeters;
  final double durationSeconds;
  final String provider;
}

class HybridRoutingException implements Exception {
  const HybridRoutingException(this.message);
  final String message;

  @override
  String toString() => message;
}

class HybridRoutingApi {
  const HybridRoutingApi();

  // Demo umum, untuk penggunaan peribadi sekali-sekala sahaja.
  // Boleh digantikan dengan perkhidmatan OSRM kendiri/berlesen.
  static const String endpoint = String.fromEnvironment(
    'OSRM_BASE_URL',
    defaultValue: 'https://router.project-osrm.org',
  );

  static Uri buildUri(List<LatLng> points, {String baseUrl = endpoint}) {
    if (points.length < 2 || points.length > 8) {
      throw const HybridRoutingException('Perlu 2 hingga 8 titik laluan.');
    }
    for (final point in points) {
      if (!point.lat.isFinite || !point.lng.isFinite ||
          point.lat < -90 || point.lat > 90 ||
          point.lng < -180 || point.lng > 180) {
        throw const HybridRoutingException('Koordinat laluan tidak sah.');
      }
    }
    final origin = Uri.tryParse(baseUrl);
    if (origin == null || origin.scheme != 'https' ||
        origin.host.isEmpty || origin.userInfo.isNotEmpty ||
        origin.query.isNotEmpty || origin.fragment.isNotEmpty) {
      throw const HybridRoutingException('Alamat pelayan OSRM tidak selamat.');
    }
    final coords = points
        .map((p) => '${p.lng.toStringAsFixed(6)},${p.lat.toStringAsFixed(6)}')
        .join(';');
    final prefix = origin.path.replaceAll(RegExp(r'/+$'), '');
    return origin.replace(
      path: '$prefix/route/v1/driving/$coords',
      queryParameters: {
        'overview': 'false',
        'steps': 'false',
        'alternatives': 'false',
      },
    );
  }

  static HybridRouteEstimate parseEstimate(Map<String, dynamic> json) {
    if (json['code'] != 'Ok' || json['routes'] is! List ||
        (json['routes'] as List).isEmpty) {
      throw const HybridRoutingException(
        'OSRM tidak menemui laluan yang sesuai.',
      );
    }
    final route = (json['routes'] as List).first;
    if (route is! Map || route['distance'] is! num ||
        route['duration'] is! num) {
      throw const HybridRoutingException('Data laluan OSRM tidak lengkap.');
    }
    final distance = (route['distance'] as num).toDouble();
    final duration = (route['duration'] as num).toDouble();
    if (!distance.isFinite || !duration.isFinite ||
        distance <= 0 || duration <= 0) {
      throw const HybridRoutingException('Anggaran OSRM tidak sah.');
    }
    return HybridRouteEstimate(
      distanceMeters: distance,
      durationSeconds: duration,
    );
  }


  /// Geometri laluan OSM untuk paparan MapLibre sahaja. Jangan gunakan
  /// respons Mapbox Directions pada peta bukan Mapbox.
  Future<List<LatLng>> routeGeometry(List<LatLng> points) async {
    final original = buildUri(points);
    final query = Map<String, String>.from(original.queryParameters)
      ..['overview'] = 'full'
      ..['geometries'] = 'geojson';
    final uri = original.replace(queryParameters: query);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.userAgentHeader,
          'MyMalaysiaNavigator/9 personal OSM route preview');
      final response = await request.close()
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        throw const HybridRoutingException('Pelayan OSRM tidak tersedia.');
      }
      final body = await response.transform(utf8.decoder).join()
          .timeout(const Duration(seconds: 12));
      if (body.length > 2500000) {
        throw const HybridRoutingException('Respons OSRM terlalu besar.');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const HybridRoutingException('Respons OSRM tidak sah.');
      }
      return parseGeometry(decoded);
    } on HybridRoutingException {
      rethrow;
    } on TimeoutException {
      throw const HybridRoutingException('OSRM tidak memberi respons.');
    } catch (_) {
      throw const HybridRoutingException(
          'Gagal memuatkan laluan OSM. Cuba Mapbox untuk navigasi.');
    } finally {
      client.close(force: true);
    }
  }

  static List<LatLng> parseGeometry(Map<String, dynamic> json) {
    if (json['code'] != 'Ok' || json['routes'] is! List ||
        (json['routes'] as List).isEmpty) {
      throw const HybridRoutingException('Tiada laluan OSM ditemukan.');
    }
    final first = (json['routes'] as List).first;
    if (first is! Map || first['geometry'] is! Map ||
        first['geometry']['coordinates'] is! List) {
      throw const HybridRoutingException('Geometri laluan tidak lengkap.');
    }
    final coords = first['geometry']['coordinates'] as List;
    if (coords.length < 2 || coords.length > 50000) {
      throw const HybridRoutingException('Panjang geometri tidak sah.');
    }
    return coords.map((pair) {
      if (pair is! List || pair.length < 2 ||
          pair[0] is! num || pair[1] is! num) {
        throw const HybridRoutingException('Koordinat OSM tidak sah.');
      }
      final lng = (pair[0] as num).toDouble();
      final lat = (pair[1] as num).toDouble();
      if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
        throw const HybridRoutingException('Koordinat OSM di luar julat.');
      }
      return LatLng(lat, lng);
    }).toList(growable: false);
  }

  Future<HybridRouteEstimate> compare(List<LatLng> points) async {
    final uri = buildUri(points);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.userAgentHeader,
          'MyMalaysiaNavigator/8.0 personal-beta (OSM route comparison)');
      final response = await request.close()
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        throw const HybridRoutingException(
          'Pelayan OSM tidak tersedia buat masa ini.',
        );
      }
      final text = await response.transform(utf8.decoder).join()
          .timeout(const Duration(seconds: 12));
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic>) {
        throw const HybridRoutingException('Respons OSRM tidak sah.');
      }
      return parseEstimate(json);
    } on HybridRoutingException {
      rethrow;
    } on TimeoutException {
      throw const HybridRoutingException(
          'OSRM mengambil masa terlalu lama. Cuba semula kemudian.');
    } catch (_) {
      throw const HybridRoutingException(
          'Tidak dapat mendapatkan laluan OSM. Laluan Mapbox masih tersedia.');
    } finally {
      client.close(force: true);
    }
  }
}
