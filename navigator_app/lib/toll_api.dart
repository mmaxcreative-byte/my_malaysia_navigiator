import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Jadual kadar satu kelas kenderaan: (plaza masuk, plaza keluar) -> sen.
typedef TollTable = Map<(String, String), int>;

/// Satu caj tol dalam pecahan: masuk → keluar (sistem tertutup) atau
/// satu plaza kadar rata (sistem terbuka, contoh MEX).
class TollSegment {
  const TollSegment({required this.entry, this.exit, required this.amountSen});

  final String entry;
  final String? exit;
  final int amountSen;

  bool get isClosedSystem => exit != null;
  double get amountRm => amountSen / 100;
}

/// Pecahan tol bagi satu laluan.
class TollBreakdown {
  const TollBreakdown(this.segments);

  final List<TollSegment> segments;

  int get totalSen => segments.fold<int>(0, (sum, s) => sum + s.amountSen);
  double get totalRm => totalSen / 100;
}

/// Kadar awam Kelas 1–5 (data jadual LLM). Nama dan koordinat pengguna
/// kekal pada peranti.
class TollRates {
  static const _host = 'mohdsyahid.github.io';
  static const _highways = [1, 19, 24, 26, 28, 33];

  // Kadar rata MEX daripada jadual rasmi pengendali, dalam sen.
  static const _flatRates = {
    'MEX SALAK SELATAN': 200,
    'MEX SERI KEMBANGAN': 220,
    'MEX PUTRAJAYA': 350,
    'MEX PUTRAJAYA UTAMA': 350,
  };

  Future<Map<int, List<TollTable>>?>? _tables;

  /// Jadual kadar bagi [vehicleClass] (1–5). null jika gagal dimuat.
  Future<List<TollTable>?> tables({int vehicleClass = 1}) {
    final request = _tables ??= _loadTables();
    return request.then((value) {
      if (value == null) {
        if (identical(_tables, request)) _tables = null;
        return null;
      }
      return value[vehicleClass] ?? const <TollTable>[];
    });
  }

  /// Semua nama plaza (masuk & keluar) yang ada dalam jadual, disusun.
  static List<String> plazaNames(List<TollTable> tables) {
    final names = <String>{..._flatRates.keys};
    for (final table in tables) {
      for (final pair in table.keys) {
        names
          ..add(pair.$1)
          ..add(pair.$2);
      }
    }
    return names.toList()..sort();
  }

  /// Kadar (RM) dari plaza [from] ke [to] bagi [vehicleClass]; null jika
  /// tiada data.
  static double? quote(
    String from,
    String to,
    List<TollTable> tables, {
    int vehicleClass = 1,
  }) {
    final a = _normalize(from);
    final b = _normalize(to);
    final flatA = _flatRates[a];
    // Plaza kadar rata (contoh MEX): caj sama tanpa mengira plaza keluar.
    // Kadar rata hanya diketahui untuk Kelas 1.
    if (flatA != null) return vehicleClass == 1 ? flatA / 100 : null;
    final cents = totalSen([a, b], tables, vehicleClass: vehicleClass);
    return cents == null ? null : cents / 100;
  }

  /// Jumlah tol (RM) bagi laluan; null jika tidak dapat dikira dengan pasti.
  Future<double?> estimate(NavRoute route, {int vehicleClass = 1}) async =>
      (await breakdown(route, vehicleClass: vehicleClass))?.totalRm;

  /// Pecahan tol plaza demi plaza; null jika mana-mana bahagian tidak pasti.
  Future<TollBreakdown?> breakdown(
    NavRoute route, {
    int vehicleClass = 1,
  }) async {
    if (route.avoidTolls && !route.hasToll) return const TollBreakdown([]);
    if (route.tollPlazas.isEmpty || route.tollPlazas.contains(null)) {
      return null;
    }
    final plazas = route.tollPlazas
        .whereType<String>()
        .map(_normalize)
        .toList();
    if (plazas.every(_flatRates.containsKey)) {
      final segs = segments(plazas, const [], vehicleClass: vehicleClass);
      return segs == null ? null : TollBreakdown(segs);
    }
    final loaded = await tables(vehicleClass: vehicleClass);
    if (loaded == null) return null;
    final segs = segments(plazas, loaded, vehicleClass: vehicleClass);
    return segs == null ? null : TollBreakdown(segs);
  }

  /// Padankan secara berurutan dan tolak jumlah yang liputannya separa atau kabur.
  static int? totalSen(
    List<String> plazas,
    List<TollTable> tables, {
    int vehicleClass = 1,
  }) {
    final segs = segments(plazas, tables, vehicleClass: vehicleClass);
    return segs == null ? null : TollBreakdown(segs).totalSen;
  }

  /// Pecahan masuk→keluar / kadar rata. null jika ada plaza tanpa padanan
  /// tunggal (lebih baik "tidak tersedia" daripada jumlah yang salah).
  static List<TollSegment>? segments(
    List<String> plazas,
    List<TollTable> tables, {
    int vehicleClass = 1,
  }) {
    if (plazas.isEmpty) return null;
    final names = plazas.map(_normalize).toList();
    final out = <TollSegment>[];
    var i = 0;
    while (i < names.length) {
      final flat = _flatRates[names[i]];
      if (flat != null) {
        if (vehicleClass != 1) return null;
        out.add(TollSegment(entry: names[i], amountSen: flat));
        i++;
        continue;
      }
      if (i + 1 >= names.length || _flatRates.containsKey(names[i + 1])) {
        return null;
      }
      final pair = (names[i], names[i + 1]);
      final matches = tables
          .map((table) => table[pair])
          .whereType<int>()
          .toSet();
      if (matches.length != 1) return null;
      out.add(TollSegment(
          entry: names[i], exit: names[i + 1], amountSen: matches.single));
      i += 2;
    }
    return out;
  }

  /// Jadual satu kelas (lalai Kelas 1).
  static TollTable parseTable(Object? body, {int vehicleClass = 1}) =>
      parseTables(body)[vehicleClass] ?? <(String, String), int>{};

  /// Jadual bagi setiap kelas kenderaan 1–5 dalam satu fail lebuh raya.
  static Map<int, TollTable> parseTables(Object? body) {
    if (body is! Map || body['routes'] is! List) {
      throw const FormatException('Jadual kadar tol tidak sah');
    }
    final tables = <int, TollTable>{};
    final conflicts = <int, Set<(String, String)>>{};
    for (final route in (body['routes'] as List).whereType<Map>()) {
      final from = route['entryPlaza'];
      final to = route['exitPlaza'];
      final rates = route['rates'];
      if (from is! String || to is! String || rates is! List) continue;
      final pair = (_normalize(from), _normalize(to));
      for (final rate in rates.whereType<Map>()) {
        final amount = rate['rateRM'];
        final cls = rate['vehicleClass'];
        if (cls is! int ||
            cls < 1 ||
            cls > 5 ||
            amount is! num ||
            !amount.isFinite ||
            amount <= 0) {
          continue;
        }
        final table = tables.putIfAbsent(cls, () => <(String, String), int>{});
        final cents = (amount * 100).round();
        final previous = table[pair];
        if (previous != null && previous != cents) {
          conflicts.putIfAbsent(cls, () => <(String, String)>{}).add(pair);
        }
        table[pair] = cents;
      }
    }
    conflicts.forEach((cls, pairs) {
      for (final pair in pairs) {
        tables[cls]?.remove(pair);
      }
    });
    return tables;
  }

  /// Nama plaza untuk paparan: "AYER HITAM" -> "Ayer Hitam".
  static String displayName(String plaza) {
    const keepUpper = {'MEX', 'KL', 'LDP', 'NKVE', 'ELITE', 'SKVE', 'PLUS'};
    return _normalize(plaza).split(' ').map((w) {
      if (w.isEmpty || keepUpper.contains(w) || w.startsWith('(')) return w;
      return w[0] + w.substring(1).toLowerCase();
    }).join(' ');
  }

  static String _normalize(String name) {
    final plain = name
        .toUpperCase()
        .replaceAll(RegExp(r'\b(PLAZA|TOL|TOLL|SKVE)\b'), ' ')
        .replaceAll(RegExp(r'\bSG\b\.?'), 'SUNGAI')
        .replaceAll('(ARAH UTARA)', '(U)')
        .replaceAll('(ARAH SELATAN)', '(S)')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s*\('), ' (')
        .trim();
    return switch (plain) {
      'MEX SALAK SOUTH' => 'MEX SALAK SELATAN',
      _ => plain,
    };
  }

  static Future<Map<int, List<TollTable>>?> _loadTables() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final tables = await Future.wait(
        _highways.map((id) async {
          try {
            final request = await client.getUrl(
              Uri.https(_host, '/kadar-tol-malaysia/data/$id.json'),
            );
            final response = await request.close().timeout(
              const Duration(seconds: 6),
            );
            if (response.statusCode != HttpStatus.ok) {
              await response.drain<void>().timeout(const Duration(seconds: 5));
              return null;
            }
            final json = await response
                .transform(utf8.decoder)
                .join()
                .timeout(const Duration(seconds: 5));
            return parseTables(jsonDecode(json));
          } catch (_) {
            return null;
          }
        }),
      );
      // Kegagalan rangkaian dicuba semula pada carian seterusnya.
      if (tables.any((table) => table == null)) return null;
      final byClass = <int, List<TollTable>>{};
      for (final highway in tables.whereType<Map<int, TollTable>>()) {
        highway.forEach((cls, table) {
          byClass.putIfAbsent(cls, () => <TollTable>[]).add(table);
        });
      }
      return byClass;
    } finally {
      client.close(force: true);
    }
  }
}
