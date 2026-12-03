import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Satu amaran cuaca rasmi MET Malaysia (melalui api.data.gov.my).
class WeatherWarning {
  const WeatherWarning({
    required this.title,
    required this.heading,
    required this.text,
    required this.instruction,
    this.issued,
    this.validFrom,
    this.validTo,
  });

  final String title;
  final String heading;
  final String text;
  final String instruction;
  final DateTime? issued;
  final DateTime? validFrom;
  final DateTime? validTo;

  String get _all => '$title $heading $text'.toLowerCase();

  /// Amaran hujan (lebat/berterusan) — berisiko banjir.
  bool get isRain => _all.contains('hujan');
  bool get isThunderstorm => _all.contains('ribut petir');
  bool get isWind => _all.contains('angin');

  /// Masih berkuat kuasa pada [now].
  bool activeAt(DateTime now) {
    final from = validFrom ?? issued;
    if (from != null && now.isBefore(from)) return false;
    final to = validTo;
    if (to != null) return !to.isBefore(now);
    if (from == null) return false;
    final age = now.difference(from);
    return !age.isNegative && age < const Duration(hours: 24);
  }

  static WeatherWarning? fromJson(Object? json) {
    if (json is! Map) return null;
    String s(Object? v) => v is String ? v.trim() : '';
    DateTime? d(Object? v) => v is String ? DateTime.tryParse(v) : null;
    final issue = json['warning_issue'];
    final issueMap = issue is Map ? issue : const {};
    final title = s(issueMap['title_bm']).isNotEmpty
        ? s(issueMap['title_bm'])
        : s(issueMap['title_en']);
    final heading =
        s(json['heading_bm']).isNotEmpty ? s(json['heading_bm']) : s(json['heading_en']);
    final text = s(json['text_bm']).isNotEmpty ? s(json['text_bm']) : s(json['text_en']);
    if (title.isEmpty && heading.isEmpty && text.isEmpty) return null;
    return WeatherWarning(
      title: title,
      heading: heading,
      text: text,
      instruction: s(json['instruction_bm']).isNotEmpty
          ? s(json['instruction_bm'])
          : s(json['instruction_en']),
      issued: d(issueMap['issued']),
      validFrom: d(json['valid_from']),
      validTo: d(json['valid_to']),
    );
  }
}

/// Amaran cuaca rasmi daripada portal data terbuka kerajaan.
/// API ini dihadkan 4 permintaan seminit, jadi hasil disimpan 15 minit.
class WeatherWarnings {
  static List<WeatherWarning>? _cache;
  static DateTime? _cachedAt;

  static Future<List<WeatherWarning>> fetch({bool force = false}) async {
    final now = DateTime.now();
    final cached = _cache;
    final at = _cachedAt;
    if (!force &&
        cached != null &&
        at != null &&
        now.difference(at) < const Duration(minutes: 15)) {
      return cached;
    }

    // Hanya amaran yang dikeluarkan dalam 3 hari lepas.
    final since = now.subtract(const Duration(days: 3));
    String two(int n) => n.toString().padLeft(2, '0');
    final sinceText = '${since.year}-${two(since.month)}-${two(since.day)} '
        '${two(since.hour)}:${two(since.minute)}:00';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.https(
        'api.data.gov.my',
        '/weather/warning',
        {
          'limit': '50',
          'timestamp_start': '$sinceText@warning_issue__issued',
        },
      ));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 429) {
        throw const WeatherWarningException(
            'Terlalu banyak permintaan. Cuba lagi sebentar.');
      }
      if (response.statusCode != 200) {
        throw WeatherWarningException(
            'Pelayan data.gov.my tidak tersedia (${response.statusCode}).');
      }
      final decoded = jsonDecode(body);
      final rows = decoded is List
          ? decoded
          : (decoded is Map && decoded['data'] is List
              ? decoded['data'] as List
              : const []);
      final list = parseWarnings(rows, now);
      _cache = list;
      _cachedAt = now;
      return list;
    } on SocketException {
      throw const WeatherWarningException('Tiada sambungan internet.');
    } on TimeoutException {
      throw const WeatherWarningException('Sambungan terlalu perlahan.');
    } on FormatException {
      throw const WeatherWarningException('Data amaran tidak dapat dibaca.');
    } finally {
      client.close(force: true);
    }
  }

  /// Ambil amaran yang masih aktif, terbaru dahulu, tanpa pendua.
  static List<WeatherWarning> parseWarnings(List rows, DateTime now) {
    final seen = <String>{};
    final list = <WeatherWarning>[];
    for (final row in rows) {
      final w = WeatherWarning.fromJson(row);
      if (w == null || !w.activeAt(now)) continue;
      final key = '${w.heading}|${w.text}';
      if (seen.add(key)) list.add(w);
    }
    list.sort((a, b) {
      final ai = a.issued ?? a.validFrom ?? DateTime(2000);
      final bi = b.issued ?? b.validFrom ?? DateTime(2000);
      return bi.compareTo(ai);
    });
    return list;
  }
}

class WeatherWarningException implements Exception {
  const WeatherWarningException(this.message);

  final String message;

  @override
  String toString() => message;
}
