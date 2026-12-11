import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hybrid_routing_api.dart';
import 'models.dart';

/// Penyedia alternatif: hanya perbandingan, tidak menjadi panduan memandu
/// utama sehingga data belokan, tol, lesen dan ujian GPS disahkan.
class ValhallaEstimateApi {
  const ValhallaEstimateApi();

  static const endpoint = String.fromEnvironment(
    'VALHALLA_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de/route',
  );

  static Uri buildUri() {
    final uri = Uri.tryParse(endpoint);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const HybridRoutingException('URL Valhalla tidak sah.');
    }
    return uri;
  }

  static Map<String, dynamic> requestBody(List<LatLng> points) {
    if (points.length < 2 || points.length > 8) {
      throw const HybridRoutingException('Perlu 2 hingga 8 titik.');
    }
    for (final p in points) {
      if (!p.lat.isFinite || !p.lng.isFinite ||
          p.lat.abs() > 90 || p.lng.abs() > 180) {
        throw const HybridRoutingException('Koordinat tidak sah.');
      }
    }
    return {
      'locations': [
        for (final p in points) {'lat': p.lat, 'lon': p.lng},
      ],
      'costing': 'auto',
      'units': 'kilometers',
      'shape_format': 'no_shape',
    };
  }

  static HybridRouteEstimate parse(Map<String, dynamic> json) {
    final trip = json['trip'];
    if (trip is! Map || trip['summary'] is! Map) {
      throw const HybridRoutingException('Laluan Valhalla tiada.');
    }
    final summary = trip['summary'] as Map;
    if (summary['length'] is! num || summary['time'] is! num) {
      throw const HybridRoutingException('Anggaran Valhalla tidak lengkap.');
    }
    final lengthKm = (summary['length'] as num).toDouble();
    final time = (summary['time'] as num).toDouble();
    if (!lengthKm.isFinite || !time.isFinite || lengthKm <= 0 || time <= 0) {
      throw const HybridRoutingException('Anggaran Valhalla tidak sah.');
    }
    return HybridRouteEstimate(
      distanceMeters: lengthKm * 1000,
      durationSeconds: time,
      provider: 'Valhalla / OSM',
    );
  }

  Future<HybridRouteEstimate> compare(List<LatLng> points) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 9);
    try {
      final req = await client.postUrl(buildUri())
          .timeout(const Duration(seconds: 12));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.userAgentHeader,
          'MyMalaysiaNavigator/9 personal hybrid-preview');
      req.write(jsonEncode(requestBody(points)));
      final res = await req.close().timeout(const Duration(seconds: 14));
      if (res.statusCode != HttpStatus.ok) {
        throw const HybridRoutingException(
            'Pelayan Valhalla tidak dapat menjawab.');
      }
      final raw = await res.transform(utf8.decoder).join()
          .timeout(const Duration(seconds: 12));
      if (raw.length > 1500000) {
        throw const HybridRoutingException('Respons terlalu besar.');
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const HybridRoutingException('Respons Valhalla tidak sah.');
      }
      return parse(decoded);
    } on HybridRoutingException {
      rethrow;
    } catch (_) {
      throw const HybridRoutingException(
          'Anggaran Valhalla tidak tersedia. Cuba Mapbox/OSRM.');
    } finally {
      client.close(force: true);
    }
  }
}

/// TomTom incident counts: panggil secara manual sahaja, dan hanya apabila
/// kunci berlesen dibekalkan. Tiada panggilan ketika key kosong.
class TomTomTrafficApi {
  const TomTomTrafficApi({this.runtimeKey});

  /// Optional key entered in-app; not persisted or logged by the app.
  final String? runtimeKey;
  static const key = String.fromEnvironment('TOMTOM_API_KEY');
  String get effectiveKey => runtimeKey?.trim().isNotEmpty == true
      ? runtimeKey!.trim() : key;
  bool get configured => effectiveKey.trim().isNotEmpty;

  static Uri buildUri(LatLng center, String apiKey) {
    if (!center.lat.isFinite || !center.lng.isFinite ||
        center.lat.abs() > 89 || center.lng.abs() > 179 ||
        apiKey.trim().isEmpty) {
      throw const HybridRoutingException('Tetapan trafik tidak sah.');
    }
    // Petak kecil, ~2 km di sekeliling GPS; bukan liputan seluruh laluan.
    final south = (center.lat - 0.012).toStringAsFixed(6);
    final north = (center.lat + 0.012).toStringAsFixed(6);
    final west = (center.lng - 0.012).toStringAsFixed(6);
    final east = (center.lng + 0.012).toStringAsFixed(6);
    return Uri.https('api.tomtom.com',
        '/traffic/services/5/incidentDetails', {
      'key': apiKey,
      'bbox': '$west,$south,$east,$north',
      'fields': '{incidents{type,geometry{type,coordinates},properties{iconCategory}}}',
      'language': 'en-GB',
      'timeValidityFilter': 'present',
    });
  }

  static int parseCount(Map<String, dynamic> json) {
    final incidents = json['incidents'];
    if (incidents is! List) {
      throw const HybridRoutingException('Data trafik tidak lengkap.');
    }
    return incidents.length;
  }

  Future<int> incidentCount(LatLng center) async {
    if (!configured) {
      throw const HybridRoutingException('Kunci TomTom belum ditetapkan.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(buildUri(center, effectiveKey))
          .timeout(const Duration(seconds: 10));
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw const HybridRoutingException(
            'TomTom tidak tersedia atau kuota telah tamat.');
      }
      final raw = await res.transform(utf8.decoder).join()
          .timeout(const Duration(seconds: 12));
      if (raw.length > 2500000) {
        throw const HybridRoutingException('Respons trafik terlalu besar.');
      }
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) {
        throw const HybridRoutingException('Respons trafik tidak sah.');
      }
      return parseCount(json);
    } on HybridRoutingException {
      rethrow;
    } catch (_) {
      throw const HybridRoutingException('Tidak dapat mendapatkan trafik TomTom.');
    } finally {
      client.close(force: true);
    }
  }
}
