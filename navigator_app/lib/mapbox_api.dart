import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'geo_utils.dart';
import 'models.dart';

class MapboxApiException implements Exception {
  MapboxApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Panggilan ke API Mapbox: carian tempat, stesen minyak dan laluan.
class MapboxApi {
  MapboxApi(this.token, {this.googlePlacesKey = ''});

  final String token;

  /// Kunci Google Places API (kosong = tidak digunakan).
  /// Boleh ditukar semasa apps berjalan (kunci ditampal di Tetapan).
  String googlePlacesKey;

  /// Keputusan panggilan Google terakhir (untuk dipaparkan kepada pengguna).
  String? lastGoogleError;
  int lastGoogleCount = 0;

  /// Kawasan Malaysia untuk carian OpenStreetMap (minLon,minLat,maxLon,maxLat).
  static const String _malaysiaBbox = '99.6,0.8,119.3,7.4';

  static const String _host = 'api.mapbox.com';

  static String _lngLat(LatLng p) =>
      '${p.lng.toStringAsFixed(6)},${p.lat.toStringAsFixed(6)}';

  // -----------------------------------------------------------------------
  // Carian
  // -----------------------------------------------------------------------

  /// Cari tempat di Malaysia (termasuk POI seperti KLCC, Mid Valley).
  ///
  /// Cara kerja (lebih mirip Google):
  /// 1. Cari berhampiran anda DAN di seluruh Malaysia serentak.
  /// 2. Jika tiada hasil yang sepadan dengan SEMUA perkataan (contoh
  ///    "bank islam banting"), anggap perkataan terakhir ialah nama tempat
  ///    ("banting") dan cari "bank islam" di sekitar tempat itu.
  /// 3. Susun ikut berapa banyak perkataan yang sepadan, kemudian jarak.
  ///
  /// Google Places hanya dipanggil bila [useGoogle] true (pengguna tekan
  /// Cari / "Cari dengan Google") dan kunci ada — jimat kuota berbayar.
  ///
  /// [thorough] true (pengguna tekan Cari) turut bertanya OpenStreetMap
  /// Nominatim — kuat untuk taman perumahan, surau, sekolah dan kampung.
  /// Nominatim tidak dibenarkan untuk carian semasa menaip.
  Future<List<PlaceResult>> search(
    String query, {
    LatLng? near,
    bool useGoogle = false,
    bool thorough = false,
  }) async {
    final tokens = _tokens(query);
    if (tokens.isEmpty) return [];
    // Gunakan carian seluruh Malaysia sebagai sandaran jika cadangan
    // berhampiran gagal atau tidak mempunyai padanan yang cukup.
    // Tiga sumber serentak: Google Places (jika ada kunci), Mapbox dan
    // OpenStreetMap. Sumber yang gagal diabaikan.
    final withGoogle = useGoogle && googlePlacesKey.isNotEmpty;
    lastGoogleError = null;
    lastGoogleCount = 0;
    final batches = await Future.wait([
      if (withGoogle)
        _google(query, near: near).catchError((Object e) {
          lastGoogleError = e is TimeoutException
              ? 'Google tidak menjawab (internet perlahan?).'
              : 'Tidak dapat menghubungi Google.';
          return <PlaceResult>[];
        }),
      _forward(query, near: near).catchError((Object _) => <PlaceResult>[]),
      if (near != null)
        _forward(query).catchError((Object _) => <PlaceResult>[]),
      _photon(query, near: near).catchError((Object _) => <PlaceResult>[]),
      if (thorough)
        _nominatim(query, near: near)
            .catchError((Object _) => <PlaceResult>[]),
    ]);
    // Hasil kosong masih boleh diselamatkan oleh carian kawasan di bawah.
    final scores = <PlaceResult, double>{};
    void addAll(Iterable<PlaceResult> list,
        {double minScore = 0, double bonus = 0}) {
      for (final p in list) {
        final sc = _score(p, tokens);
        final base = sc < minScore ? minScore : sc;
        // Bonus kecil (contoh hasil Google) hanya untuk memecah seri.
        final score = base > 0 ? base + bonus : base;
        final duplicates = scores.keys.where((q) => _samePlace(p, q));
        if (duplicates.isNotEmpty) {
          final existing = duplicates.first;
          if (score > scores[existing]!) scores[existing] = score;
          continue;
        }
        scores[p] = score;
      }
    }

    for (var i = 0; i < batches.length; i++) {
      addAll(batches[i], bonus: withGoogle && i == 0 ? 0.5 : 0);
    }

    // Padanan penuh dalam alamat sahaja tidak cukup untuk carian premis:
    // "Bank Islam Banting" mesti memadankan nama bank, bukan hanya alamat.
    final fullMatch = scores.keys.any((p) {
      final words = {..._tokens(p.name), ..._tokens(p.address)};
      return tokens.every(words.contains) &&
          (tokens.length < 2 ||
              _tokens(p.name).any(tokens.contains));
    });
    if (tokens.length >= 2 && !fullMatch) {
      for (final split in const [1, 2, 3]) {
        if (tokens.length <= split) break;
        final where = tokens.sublist(tokens.length - split).join(' ');
        final what = tokens.sublist(0, tokens.length - split).join(' ');
        final area = await _locality(where);
        if (area == null) continue;
        // Nama premis mungkin tidak tersenarai di Mapbox tetapi ada
        // dalam OpenStreetMap. Cuba kedua-dua sumber di pusat kawasan.
        final areaBatches = await Future.wait([
          _forward(what, near: area.location)
              .catchError((Object _) => <PlaceResult>[]),
          _photon(what, near: area.location)
              .catchError((Object _) => <PlaceResult>[]),
        ]);
        final within = areaBatches.expand((batch) => batch)
            .where((p) => distanceBetween(p.location, area.location) < 25000 &&
                _tokens(what).every((word) =>
                    _tokens(p.name).contains(word)))
            .toList();
        if (within.isEmpty) continue;
        // Hasil di kawasan itu dianggap sepadan dengan nama tempat.
        addAll(within, minScore: _areaScore(tokens));
        break;
      }
    }

    // Senarai rasmi Bank Islam mengesahkan cawangan Putra Heights,
    // namun penyedia peta mungkin hanya mengindeks alamat premis.
    // Jangan cipta koordinat: terima pin hanya apabila geocoder memadankan
    // Jalan Putra Mahkota berdasarkan alamat rasmi.
    if (isPutraHeightsBankIslamQuery(query) &&
        !scores.keys.any(isPutraHeightsBankIslamPlace)) {
      final official = await _putraHeightsBankIslamAddress();
      if (official != null) {
        addAll([official], minScore: _areaScore(tokens) + 5);
      }
    }

    if (scores.isEmpty) return const [];
    // Jangan tunjuk hasil jauh dengan nama/alamat tidak berkaitan.
    // Sekurang-kurangnya satu token penuh mesti sepadan.
    scores.removeWhere((place, score) =>
        score <= 0 || !_tokens('${place.name} ${place.address}')
            .any(tokens.contains));
    if (scores.isEmpty) return const [];
    final list = scores.keys.toList()
      ..sort((a, b) {
        final byScore = scores[b]!.compareTo(scores[a]!);
        if (byScore != 0 || near == null) return byScore;
        return distanceBetween(near, a.location)
            .compareTo(distanceBetween(near, b.location));
      });
    return list.take(10).toList();
  }

  /// Alias khusus untuk cawangan yang disahkan melalui direktori bank.
  /// Tidak menyimpan sebarang koordinat tetap atau mengandaikan hasil peta.
  static bool isPutraHeightsBankIslamQuery(String query) {
    final words = _tokens(query).toSet();
    return words.containsAll({'bank', 'islam', 'putra', 'heights'});
  }

  static bool isPutraHeightsBankIslamPlace(PlaceResult p) {
    final name = _tokens(p.name).toSet();
    final address = _tokens(p.address).toSet();
    // Nama dan bandar sahaja boleh merujuk kepada POI yang salah.
    // Keutamaan diberikan pada nama cawangan yang lengkap atau jalan rasmi.
    return name.containsAll({'bank', 'islam'}) &&
        (name.containsAll({'putra', 'heights'}) ||
            address.containsAll({'putra', 'mahkota'}));
  }

  /// Lokasi anggaran berpandukan alamat rasmi. Hanya pulangkan hasil
  /// geokod jika jalan Putra Mahkota benar-benar sepadan; lokasi perlu
  /// disemak pengguna kerana geocoder bukan pin pintu masuk yang disahkan.
  static PlaceResult? putraHeightsBankIslamFromGeocode(
      Iterable<PlaceResult> candidates) {
    for (final place in candidates) {
      final words = _tokens('${place.name} ${place.address}').toSet();
      if (words.containsAll({'putra', 'mahkota'})) {
        return PlaceResult(
          name: 'Bank Islam Putra Heights (lokasi anggaran)',
          address: 'No. 42A, Jalan Putra Mahkota 7/7A, '
              'Putra Point Business Centre, 47650 Putra Heights, '
              'Subang Jaya, Selangor — semak pin sebelum memandu',
          location: place.location,
        );
      }
    }
    return null;
  }

  Future<PlaceResult?> _putraHeightsBankIslamAddress() async {
    const address =
        '42A Jalan Putra Mahkota 7/7A Putra Heights Subang Jaya Selangor';
    final results = await Future.wait([
      _geocodeAddress(address).catchError((Object _) => <PlaceResult>[]),
      _forward(address).catchError((Object _) => <PlaceResult>[]),
      _photon(address).catchError((Object _) => <PlaceResult>[]),
    ]);
    return putraHeightsBankIslamFromGeocode(
        results.expand((list) => list));
  }

  /// Geocoder alamat khas untuk nombor premis/jalan yang tidak muncul
  /// dalam indeks tempat Search Box.
  Future<List<PlaceResult>> _geocodeAddress(String address) async {
    final json = await _getJson(Uri.https(
      _host,
      '/search/geocode/v6/forward',
      {
        'q': address,
        'country': 'MY',
        'types': 'address,street',
        'limit': '5',
        'access_token': token,
      },
    ));
    return _parsePlaces(json);
  }

  /// Carian OpenStreetMap melalui Photon (percuma, tanpa kunci).
  Future<List<PlaceResult>> _photon(String query, {LatLng? near}) async {
    final params = <String, String>{
      'q': query,
      'limit': '10',
      'bbox': _malaysiaBbox,
    };
    if (near != null) {
      params['lat'] = near.lat.toStringAsFixed(5);
      params['lon'] = near.lng.toStringAsFixed(5);
    }
    final json = await _getJson(Uri.https('photon.komoot.io', '/api', params));
    return parsePhoton(json);
  }

  /// Tukar jawapan Photon (GeoJSON) kepada senarai tempat di Malaysia.
  static List<PlaceResult> parsePhoton(Map<String, dynamic> json) {
    final features = json['features'];
    if (features is! List) return [];
    final out = <PlaceResult>[];
    for (final f in features) {
      if (f is! Map) continue;
      final props = f['properties'];
      final geom = f['geometry'];
      if (props is! Map || geom is! Map) continue;
      final cc = props['countrycode'];
      if (cc is String && cc.toUpperCase() != 'MY') continue;
      final coords = geom['coordinates'];
      if (coords is! List ||
          coords.length < 2 ||
          coords[0] is! num ||
          coords[1] is! num) {
        continue;
      }
      String s(Object? v) => v is String ? v.trim() : '';
      final street = [s(props['housenumber']), s(props['street'])]
          .where((e) => e.isNotEmpty)
          .join(' ');
      final name = s(props['name']).isNotEmpty ? s(props['name']) : street;
      if (name.isEmpty) continue;
      final address = <String>{
        if (street.isNotEmpty && street != name) street,
        s(props['district']),
        s(props['city']),
        s(props['postcode']),
        s(props['state']),
      }.where((e) => e.isNotEmpty).join(', ');
      out.add(PlaceResult(
        name: name,
        address: address,
        location: LatLng(
          (coords[1] as num).toDouble(),
          (coords[0] as num).toDouble(),
        ),
      ));
    }
    return out;
  }

  /// Masa panggilan Nominatim terakhir (polisi: maksimum 1 permintaan/saat).
  static DateTime? _lastNominatim;

  /// Carian OpenStreetMap Nominatim — hanya bila pengguna tekan Cari.
  Future<List<PlaceResult>> _nominatim(String query, {LatLng? near}) async {
    final now = DateTime.now();
    final last = _lastNominatim;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return const [];
    }
    _lastNominatim = now;
    final params = <String, String>{
      'q': query,
      'format': 'jsonv2',
      'countrycodes': 'my',
      'limit': '8',
      'accept-language': 'ms,en',
    };
    if (near != null) {
      // Keutamaan ~50 km di sekeliling pengguna, tanpa menghadkan hasil.
      params['viewbox'] = '${(near.lng - 0.5).toStringAsFixed(4)},'
          '${(near.lat + 0.5).toStringAsFixed(4)},'
          '${(near.lng + 0.5).toStringAsFixed(4)},'
          '${(near.lat - 0.5).toStringAsFixed(4)}';
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'MyMalaysiaNavigator/1.0 '
          '(+https://github.com/mmaxcreative-byte/my_malaysia_navigiator)';
    try {
      final request = await client.getUrl(
          Uri.https('nominatim.openstreetmap.org', '/search', params));
      final response =
          await request.close().timeout(const Duration(seconds: 8));
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      return parseNominatim(jsonDecode(text));
    } finally {
      client.close(force: true);
    }
  }

  /// Tukar jawapan Nominatim (jsonv2) kepada senarai tempat.
  static List<PlaceResult> parseNominatim(Object? json) {
    if (json is! List) return const [];
    final out = <PlaceResult>[];
    for (final item in json) {
      if (item is! Map) continue;
      final lat = double.tryParse('${item['lat']}');
      final lng = double.tryParse('${item['lon']}');
      if (lat == null || lng == null) continue;
      final display = (item['display_name'] ?? '').toString().trim();
      final parts = display
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final rawName = (item['name'] ?? '').toString().trim();
      final name = rawName.isNotEmpty
          ? rawName
          : (parts.isEmpty ? '' : parts.first);
      if (name.isEmpty) continue;
      final address = parts
          .where((p) => p != name && p.toLowerCase() != 'malaysia')
          .join(', ');
      out.add(PlaceResult(
        name: name,
        address: address,
        location: LatLng(lat, lng),
      ));
    }
    return out;
  }

  /// Carian Google Places API (New) — hanya jika kunci diberi.
  Future<List<PlaceResult>> _google(String query, {LatLng? near}) async {
    final (status, text) =
        await _googleRequest(googlePlacesKey, query, near: near);
    if (status != 200) {
      lastGoogleError = googleErrorMessage(status, text);
      return [];
    }
    final decoded = jsonDecode(text);
    final list =
        decoded is Map<String, dynamic> ? parseGooglePlaces(decoded) : <PlaceResult>[];
    lastGoogleCount = list.length;
    return list;
  }

  /// Uji [key] dengan satu carian kecil. null = berjaya; jika tidak,
  /// mesej ralat dalam Bahasa Melayu.
  Future<String?> checkGoogleKey(String key) async {
    try {
      final (status, text) =
          await _googleRequest(key.trim(), 'Masjid Putrajaya', pageSize: 1);
      return status == 200 ? null : googleErrorMessage(status, text);
    } on TimeoutException {
      return 'Google tidak menjawab. Semak sambungan internet.';
    } on SocketException {
      return 'Tiada sambungan internet.';
    } catch (_) {
      return 'Tidak dapat menghubungi Google.';
    }
  }

  /// Terangkan ralat Google Places dengan bahasa mudah.
  static String googleErrorMessage(int status, String body) {
    final b = body.toLowerCase();
    if (b.contains('api_key_invalid') || b.contains('api key not valid')) {
      return 'Kunci tidak sah. Salin semula kunci penuh (bermula AIza).';
    }
    if (b.contains('has not been used') ||
        b.contains('is disabled') ||
        b.contains('service_disabled')) {
      return 'Places API (New) belum diaktifkan dalam projek Google Cloud.';
    }
    if (b.contains('billing')) {
      return 'Billing belum diaktifkan dalam projek Google Cloud.';
    }
    if (b.contains('api_key_service_blocked') ||
        b.contains('blocked') ||
        b.contains('referer') ||
        b.contains('android client')) {
      return 'Kunci disekat oleh sekatan API/aplikasi. Benarkan '
          '"Places API (New)" dan jangan hadkan kepada aplikasi Android.';
    }
    if (status == 429 || b.contains('quota') || b.contains('exhausted')) {
      return 'Had kuota harian dicapai. Cuba lagi esok.';
    }
    return 'Google menolak permintaan (kod $status).';
  }

  Future<(int, String)> _googleRequest(
    String key,
    String query, {
    LatLng? near,
    int pageSize = 10,
  }) async {
    final body = <String, Object>{
      'textQuery': query,
      'regionCode': 'MY',
      'languageCode': 'ms',
      'pageSize': pageSize,
      if (near != null)
        'locationBias': {
          'circle': {
            'center': {'latitude': near.lat, 'longitude': near.lng},
            'radius': 50000.0,
          },
        },
    };
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(
          Uri.https('places.googleapis.com', '/v1/places:searchText'));
      request.headers
        ..contentType = ContentType.json
        ..set('X-Goog-Api-Key', key)
        ..set('X-Goog-FieldMask',
            'places.displayName,places.formattedAddress,places.location');
      request.write(jsonEncode(body));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      return (response.statusCode, text);
    } finally {
      client.close(force: true);
    }
  }

  /// Tukar jawapan Google Places (New) kepada senarai tempat.
  static List<PlaceResult> parseGooglePlaces(Map<String, dynamic> json) {
    final places = json['places'];
    if (places is! List) return [];
    final out = <PlaceResult>[];
    for (final p in places) {
      if (p is! Map) continue;
      final display = p['displayName'];
      final name = display is Map && display['text'] is String
          ? (display['text'] as String).trim()
          : '';
      final loc = p['location'];
      if (name.isEmpty ||
          loc is! Map ||
          loc['latitude'] is! num ||
          loc['longitude'] is! num) {
        continue;
      }
      out.add(PlaceResult(
        name: name,
        address: (p['formattedAddress'] ?? '').toString(),
        location: LatLng(
          (loc['latitude'] as num).toDouble(),
          (loc['longitude'] as num).toDouble(),
        ),
        source: 'Google',
      ));
    }
    return out;
  }

  Future<List<PlaceResult>> _forward(String query, {LatLng? near}) async {
    final params = <String, String>{
      'q': query,
      'country': 'MY',
      'limit': '10',
      'access_token': token,
    };
    if (near != null) params['proximity'] = _lngLat(near);
    final json = await _getJson(
      Uri.https(_host, '/search/searchbox/v1/forward', params),
    );
    return _parsePlaces(json);
  }

  /// Cari bandar/kawasan (contoh "Banting") untuk dijadikan pusat carian.
  Future<PlaceResult?> _locality(String name) async {
    try {
      final json = await _getJson(Uri.https(_host, '/search/geocode/v6/forward', {
        'q': name,
        'country': 'MY',
        'types': 'place,locality,district,neighborhood',
        'limit': '1',
        'access_token': token,
      }));
      final list = _parsePlaces(json);
      return list.isEmpty ? null : list.first;
    } catch (_) {
      return null;
    }
  }

  /// Pemarkahan carian digunakan oleh ujian tanpa panggilan API langsung.
  static double scorePlace(PlaceResult p, String query) =>
      _score(p, _tokens(query));

  static List<String> _tokens(String q) => q
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((t) => t.length >= 2)
      .toList();

  /// Markah padanan:
  /// 1. Utama: berapa banyak perkataan carian dijumpai (nama ATAU alamat).
  ///    Hasil yang memadankan SEMUA perkataan sentiasa di atas — contohnya
  ///    "bank islam tanjung malim" mesti mengatasi cawangan Tanjung Karang
  ///    yang tiada perkataan "malim".
  /// 2. Kedua: berapa banyak perkataan itu ada dalam nama premis.
  /// Padanan serpihan perkataan ("bant" untuk "banting") tidak dikira.
  static double _score(PlaceResult p, List<String> tokens) {
    final nameTokens = _tokens(p.name).toSet();
    final addressTokens = _tokens(p.address).toSet();
    final wanted = tokens.toSet();
    final covered = wanted
        .where((t) => nameTokens.contains(t) || addressTokens.contains(t))
        .length;
    final inName = wanted.where(nameTokens.contains).length;
    return covered * 10.0 + inName;
  }

  /// Markah minimum bagi hasil carian kawasan (nama tempat dianggap
  /// sepadan kerana hasil memang berada di kawasan itu).
  static double _areaScore(List<String> tokens) =>
      tokens.toSet().length * 10.0;

  static bool _samePlace(PlaceResult a, PlaceResult b) =>
      a.name.trim().toLowerCase() == b.name.trim().toLowerCase() &&
      distanceBetween(a.location, b.location) < 50;

  /// Cari stesen minyak. Jika [routeAhead] diberi, cari di sepanjang
  /// laluan (lencongan maksimum ~5 minit); jika tidak, cari berhampiran.
  Future<List<PlaceResult>> fuelStations({
    LatLng? near,
    List<LatLng>? routeAhead,
  }) async {
    Future<List<PlaceResult>> category(bool alongRoute) async {
      final params = <String, String>{
        'country': 'MY',
        'limit': '10',
        'access_token': token,
      };
      if (near != null) params['proximity'] = _lngLat(near);
      if (alongRoute) {
        params['route'] = encodePolyline(sample(routeAhead!, 80));
        params['route_geometry'] = 'polyline';
        params['sar_type'] = 'isochrone';
        params['time_deviation'] = '5';
      }
      final json = await _getJson(Uri.https(
        _host,
        '/search/searchbox/v1/category/gas_station',
        params,
      ));
      return _parsePlaces(json);
    }

    final canUseRoute = routeAhead != null && routeAhead.length > 1;
    try {
      if (canUseRoute) {
        final along = await category(true);
        if (along.isNotEmpty) return along;
      }
      if (near == null) return const [];
      final nearby = await category(false);
      if (nearby.isNotEmpty) return nearby;
    } on MapboxApiException {
      if (near == null) rethrow;
    }
    // Sandaran: carian teks tanpa penapis nama yang ketat (nama stesen
    // seperti "Petronas Jalan Ampang" tiada perkataan "stesen"/"minyak").
    final at = near;
    if (at == null) return const [];
    return List.of(await _forward('petrol station', near: at));
  }

  /// OSM route-corridor search. Search Box does not list Malaysia coverage.
  /// It runs only after the driver requests a category; it needs no API key.
  Future<List<PlaceResult>> placesAlongRoute(
    String categoryId,
    List<LatLng> routeAhead,
  ) async {
    final corridor = routeStopCorridor(routeAhead);
    final uri = routeStopSearchUri(categoryId, corridor);
    if (uri == null) return const [];
    final response = await _getJson(uri);
    if (response['remark'] != null) {
      throw MapboxApiException('Perkhidmatan carian OSM tidak tersedia.');
    }
    return parseRouteStops(response, corridor);
  }

  static List<LatLng> routeStopCorridor(List<LatLng> route) {
    if (route.length < 2) return route;
    final corridor = <LatLng>[route.first];
    var covered = 0.0;
    for (var i = 1; i < route.length; i++) {
      final a = route[i - 1];
      final b = route[i];
      final length = distanceBetween(a, b);
      if (!length.isFinite || length <= 0) continue;
      if (covered + length >= 40000) {
        final fraction = (40000 - covered) / length;
        corridor.add(LatLng(a.lat + (b.lat - a.lat) * fraction,
            a.lng + (b.lng - a.lng) * fraction));
        break;
      }
      covered += length;
      corridor.add(b);
    }
    return corridor;
  }

  static Uri? routeStopSearchUri(String categoryId, List<LatLng> corridor) {
    final tags = switch (categoryId) {
      'gas_station' => '["amenity"="fuel"]',
      'restaurant' => '["amenity"="restaurant"]',
      'mosque' => '["amenity"="place_of_worship"]["religion"="muslim"]',
      'charging_station' => '["amenity"="charging_station"]',
      _ => null,
    };
    if (tags == null || corridor.length < 2 ||
        corridor.any((p) => !p.lat.isFinite || !p.lng.isFinite ||
            p.lat.abs() > 90 || p.lng.abs() > 180)) return null;
    final path = sample(corridor, 70).map((p) =>
        '${p.lat.toStringAsFixed(5)},${p.lng.toStringAsFixed(5)}').join(',');
    return Uri.https('overpass-api.de', '/api/interpreter', {
      'data': '[out:json][timeout:8];nwr(around:1200,$path)$tags;out center 240;',
    });
  }

  static List<PlaceResult> parseRouteStops(
      Map<String, dynamic> json, List<LatLng> corridor) {
    final elements = json['elements'];
    if (elements is! List || corridor.length < 2) return const [];
    final cumulative = cumulativeDistances(corridor);
    final matches = <(PlaceResult, double)>[];
    for (final item in elements) {
      if (item is! Map || item['tags'] is! Map) continue;
      final tags = item['tags'] as Map;
      final rawName = tags['name:ms'] ?? tags['name'] ?? tags['brand'];
      if (rawName is! String || rawName.trim().isEmpty) continue;
      final center = item['center'] is Map ? item['center'] as Map : item;
      final lat = center['lat'];
      final lon = center['lon'];
      if (lat is! num || lon is! num ||
          !lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
        continue;
      }
      final location = LatLng(lat.toDouble(), lon.toDouble());
      final snap = snapToLine(location, corridor, cumulative);
      if (snap.offRoute > 1200) continue;
      final name = rawName.trim();
      if (matches.any((m) => m.$1.name.toLowerCase() == name.toLowerCase() &&
          distanceBetween(m.$1.location, location) < 100)) continue;
      final address = [tags['addr:street'], tags['addr:city']]
          .whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
      matches.add((PlaceResult(name: name, address: address, location: location),
          snap.along));
    }
    matches.sort((a, b) => a.$2.compareTo(b.$2));
    return matches.take(12).map((m) => m.$1).toList();
  }

  /// Cari tempat berdekatan ikut kategori Mapbox (contoh "restaurant").
  /// Jika kategori tidak disokong atau kosong, guna carian teks biasa
  /// tanpa penapis nama ketat — "Restoran Ali" tetap muncul untuk
  /// "kedai makan".
  Future<List<PlaceResult>> nearbyCategory(
    String categoryId,
    String fallbackQuery, {
    required LatLng near,
  }) async {
    try {
      final json = await _getJson(Uri.https(
        _host,
        '/search/searchbox/v1/category/$categoryId',
        {
          'country': 'MY',
          'limit': '15',
          'proximity': _lngLat(near),
          'access_token': token,
        },
      ));
      final list = _parsePlaces(json);
      if (list.isNotEmpty) return List.of(list);
    } catch (_) {
      // Kategori tidak disokong — cuba carian teks di bawah.
    }
    return List.of(await _forward(fallbackQuery, near: near));
  }

  List<PlaceResult> _parsePlaces(Map<String, dynamic> json) {
    final features = json['features'];
    if (features is! List) return const [];

    final results = <PlaceResult>[];
    for (final f in features) {
      if (f is! Map) continue;
      final props = f['properties'];
      final geom = f['geometry'];
      if (props is! Map || geom is! Map) continue;
      final coords = geom['coordinates'];
      if (coords is! List || coords.length < 2) continue;

      final name = (props['name'] ?? '').toString();
      final address =
          (props['full_address'] ?? props['place_formatted'] ?? '').toString();
      if (name.trim().isEmpty && address.trim().isEmpty) continue;
      if (coords[0] is! num || coords[1] is! num) continue;
      final longitude = (coords[0] as num).toDouble();
      final latitude = (coords[1] as num).toDouble();
      if (!latitude.isFinite || !longitude.isFinite ||
          latitude < -90 || latitude > 90 ||
          longitude < -180 || longitude > 180) continue;
      final brandRaw = props['brand'];
      String? brand;
      if (brandRaw is List && brandRaw.isNotEmpty) {
        brand = brandRaw.first.toString();
      } else if (brandRaw is String && brandRaw.isNotEmpty) {
        brand = brandRaw;
      }

      results.add(PlaceResult(
        name: name.isEmpty ? address : name,
        address: address,
        brand: brand,
        location: LatLng(
          latitude,
          longitude,
        ),
      ));
    }
    return results;
  }

  // -----------------------------------------------------------------------
  // Laluan
  // -----------------------------------------------------------------------

  /// Dapatkan laluan memandu (dengan trafik semasa) melalui [points]
  /// (asal, hentian jika ada, destinasi).
  Future<NavRoute> route(List<LatLng> points, {bool avoidTolls = false}) async {
    final routes = await _routes(points, avoidTolls: avoidTolls);
    if (!avoidTolls) return routes.first;
    return routes.firstWhere(
      (route) => !route.hasToll,
      orElse: () => throw MapboxApiException('Laluan tanpa tol tidak dijumpai.'),
    );
  }

  Future<List<NavRoute>> routeOptions(List<LatLng> points) async {
    final batches = await Future.wait([
      _routes(points, alternatives: true),
      _routes(points, alternatives: true, avoidTolls: true)
          .catchError((Object _) => <NavRoute>[]),
    ]);
    final routes = batches.first;

    void addOptions(List<NavRoute> options) {
      for (final option in options) {
        if (option.avoidTolls && option.hasToll) continue;
        final same = routes.indexWhere((route) {
          final a = route.coordinates;
          final b = option.coordinates;
          return a.length == b.length &&
              Iterable<int>.generate(a.length).every(
                (i) => a[i].lat == b[i].lat && a[i].lng == b[i].lng,
              );
        });
        if (same < 0) {
          routes.add(option);
        } else if (option.avoidTolls) {
          routes[same] = option;
        }
      }
    }

    addOptions(batches.last);
    if (routes.length == 1) {
      // Profil biasa kadangkala menemui alternatif yang tiada pada profil trafik.
      addOptions(await _routes(points, alternatives: true, liveTraffic: false)
          .catchError((Object _) => <NavRoute>[]));
    }
    routes.sort((a, b) => a.duration.compareTo(b.duration));
    return routes;
  }

  Future<List<NavRoute>> _routes(
    List<LatLng> points, {
    bool alternatives = false,
    bool avoidTolls = false,
    bool liveTraffic = true,
  }) async {
    final profile = liveTraffic ? 'driving-traffic' : 'driving';
    final path = '/directions/v5/mapbox/$profile/${points.map(_lngLat).join(';')}';
    final json = await _getJson(Uri.https(_host, path, {
      'alternatives': alternatives.toString(),
      if (avoidTolls) 'exclude': 'toll',
      'geometries': 'geojson',
      'overview': 'full',
      'steps': 'true',
      'annotations': liveTraffic ? 'congestion,maxspeed' : 'maxspeed',
      'access_token': token,
    }));

    final routes = json['routes'];
    if (json['code'] != 'Ok' || routes is! List || routes.isEmpty) {
      throw MapboxApiException(
        (json['message'] ?? 'Laluan tidak dijumpai.').toString(),
      );
    }
    final result = routes
        .whereType<Map>()
        .map((route) => parseRoute(route, avoidTolls: avoidTolls))
        .where((route) => route.coordinates.length > 1 &&
            (!avoidTolls || !route.hasToll))
        .toList();
    if (result.isEmpty) {
      throw MapboxApiException(avoidTolls
          ? 'Laluan tanpa tol tidak dijumpai.'
          : 'Laluan tidak dijumpai.');
    }
    return result;
  }

  static NavRoute parseRoute(Map r, {bool avoidTolls = false}) {

    // Garisan laluan.
    final coordinates = <LatLng>[];
    final geom = r['geometry'];
    if (geom is Map && geom['coordinates'] is List) {
      for (final p in geom['coordinates'] as List) {
        if (p is List && p.length >= 2) {
          coordinates.add(
            LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
          );
        }
      }
    }
    final segCount = coordinates.isEmpty ? 0 : coordinates.length - 1;
    final congestion = List<String>.filled(segCount, 'unknown');
    final maxSpeed = List<double?>.filled(segCount, null);

    final steps = <NavStep>[];
    final incidents = <RouteIncident>[];
    final signals = <(double, double), LatLng>{};
    var hasToll = false;
    final tollPlazas = <String?>[];
    LatLng? previousPlaza;
    final legs = r['legs'];
    var legStart = 0;

    if (legs is List) {
      for (var li = 0; li < legs.length; li++) {
        final leg = legs[li];
        if (leg is! Map) continue;
        final isLastLeg = li == legs.length - 1;

        // Langkah-langkah.
        final legSteps = <NavStep>[];
        if (leg['steps'] is List) {
          for (final s in leg['steps'] as List) {
            if (s is Map && s['intersections'] is List) {
              final intersections = (s['intersections'] as List).whereType<Map>();
              for (final intersection in intersections) {
                final classes = intersection['classes'];
                final collection = intersection['toll_collection'];
                if (collection is Map ||
                    (classes is List && classes.contains('toll'))) {
                  hasToll = true;
                }
                final location = intersection['location'];
                final point = location is List &&
                        location.length >= 2 &&
                        location[0] is num &&
                        location[1] is num
                    ? LatLng((location[1] as num).toDouble(),
                        (location[0] as num).toDouble())
                    : null;
                if (collection is Map) {
                  final name = collection['name'];
                  final plaza = name is String && name.trim().isNotEmpty
                      ? name.trim()
                      : null;
                  final duplicate = tollPlazas.isNotEmpty &&
                      tollPlazas.last == plaza &&
                      point != null &&
                      previousPlaza != null &&
                      distanceBetween(previousPlaza, point) < 300;
                  if (!duplicate) {
                    tollPlazas.add(plaza);
                    previousPlaza = point;
                  }
                }
                if (intersection['traffic_signal'] == true && point != null) {
                  signals[(point.lat, point.lng)] = point;
                }
              }
            }
            final step = _parseStep(s, waypoint: !isLastLeg);
            if (step != null) legSteps.add(step);
          }
        }
        if (legSteps.isNotEmpty) {
          legStart = nearestIndex(coordinates, legSteps.first.location,
              from: legStart);
        }
        steps.addAll(legSteps);

        // Kesesakan & had laju untuk setiap segmen.
        final ann = leg['annotation'];
        if (ann is Map) {
          final cong = ann['congestion'];
          if (cong is List) {
            for (var k = 0; k < cong.length; k++) {
              final idx = legStart + k;
              if (idx >= segCount) break;
              congestion[idx] = (cong[k] ?? 'unknown').toString();
            }
          }
          final ms = ann['maxspeed'];
          if (ms is List) {
            for (var k = 0; k < ms.length; k++) {
              final idx = legStart + k;
              if (idx >= segCount) break;
              final m = ms[k];
              if (m is Map && m['speed'] is num) {
                final v = (m['speed'] as num).toDouble();
                maxSpeed[idx] = m['unit'] == 'mph' ? v * 1.609 : v;
              }
            }
          }
        }

        // Insiden (kemalangan, kerja jalan, cuaca, dll.).
        final incs = leg['incidents'];
        if (incs is List) {
          for (final inc in incs) {
            if (inc is! Map) continue;
            final start = (inc['geometry_index_start'] as num?)?.toInt() ?? 0;
            var idx = legStart + start;
            if (idx >= coordinates.length) idx = coordinates.length - 1;
            if (idx < 0) continue;
            incidents.add(RouteIncident(
              type: (inc['type'] ?? 'miscellaneous').toString(),
              description: (inc['description'] ?? '').toString(),
              impact: (inc['impact'] ?? 'unknown').toString(),
              closed: inc['closed'] == true,
              geometryIndex: idx,
            ));
          }
        }
      }
    }

    return NavRoute(
      distance: (r['distance'] as num? ?? 0).toDouble(),
      duration: (r['duration'] as num? ?? 0).toDouble(),
      durationTypical: (r['duration_typical'] as num?)?.toDouble(),
      coordinates: coordinates,
      steps: steps,
      congestion: congestion,
      maxSpeedKmh: maxSpeed,
      incidents: incidents,
      trafficSignals: signals.values.toList(),
      hasToll: hasToll,
      tollPlazas: tollPlazas,
      avoidTolls: avoidTolls,
    );
  }

  static NavStep? _parseStep(Object? s, {required bool waypoint}) {
    if (s is! Map || s['maneuver'] is! Map) return null;
    final m = s['maneuver'] as Map;
    final loc = m['location'];
    if (loc is! List || loc.length < 2) return null;

    var name = (s['name'] ?? '').toString();
    if (name.isEmpty) name = (s['ref'] ?? '').toString();
    final type = (m['type'] ?? '').toString();

    // Lorong di persimpangan gerakan ini.
    final lanes = <LaneInfo>[];
    final inters = s['intersections'];
    final junction = inters is List && inters.isNotEmpty && inters.first is Map
        ? inters.first as Map
        : null;
    if (junction != null) {
      final rawLanes = junction['lanes'];
      if (rawLanes is List) {
        for (final l in rawLanes) {
          if (l is! Map) continue;
          final ind = l['indications'];
          lanes.add(LaneInfo(
            indications: ind is List
                ? ind.map((e) => e.toString()).toList()
                : const [],
            valid: l['valid'] == true,
            active: l['active'] == true,
            validIndication: l['valid_indication']?.toString(),
          ));
        }
      }
    }

    return NavStep(
      type: type,
      modifier: (m['modifier'] ?? '').toString(),
      name: name,
      distance: (s['distance'] as num? ?? 0).toDouble(),
      duration: (s['duration'] as num? ?? 0).toDouble(),
      location: LatLng(
        (loc[1] as num).toDouble(),
        (loc[0] as num).toDouble(),
      ),
      exit: (m['exit'] as num?)?.toInt(),
      lanes: lanes,
      waypointArrival: waypoint && type == 'arrive',
      destinations: _joinText(s['destinations']),
      exitNumber: _firstExit(s['exits']),
      trafficSignal: junction?['traffic_signal'] == true,
      ref: (s['ref'] ?? '').toString().trim(),
      motorway: _isMotorway(junction?['classes']),
    );
  }

  static bool _isMotorway(Object? classes) {
    if (classes is! List) return false;
    return classes.contains('motorway') || classes.contains('toll');
  }

  static String _joinText(Object? v) {
    if (v is String) return v.trim();
    if (v is List) return v.map((e) => e.toString()).join(', ').trim();
    return '';
  }

  static String? _firstExit(Object? v) {
    final text = _joinText(v);
    if (text.isEmpty) return null;
    return text.split(RegExp(r'[;,]')).first.trim();
  }

  // -----------------------------------------------------------------------
  // HTTP
  // -----------------------------------------------------------------------

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        var message = 'Ralat pelayan Mapbox (${response.statusCode}).';
        if (response.statusCode == 401) {
          message = 'Token Mapbox tidak sah. Semak token anda.';
        } else {
          try {
            final j = jsonDecode(body);
            if (j is Map && j['message'] is String) {
              message = j['message'] as String;
            }
          } catch (_) {}
        }
        throw MapboxApiException(message);
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw MapboxApiException('Jawapan pelayan tidak dijangka.');
      }
      return decoded;
    } on SocketException {
      throw MapboxApiException('Tiada sambungan internet.');
    } on TimeoutException {
      throw MapboxApiException('Sambungan terlalu perlahan. Cuba lagi.');
    } on HandshakeException {
      throw MapboxApiException('Sambungan selamat gagal. Cuba lagi.');
    } finally {
      client.close();
    }
  }
}
