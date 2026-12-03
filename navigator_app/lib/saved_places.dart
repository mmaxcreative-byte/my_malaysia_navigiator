import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Jenis lokasi tersimpan. Nilai `id` disimpan dalam storan (jangan ubah).
enum SavedKind {
  home('Rumah', 'Rumah'),
  work('Pejabat', 'Pejabat'),
  favourite('Favourite', 'Lain-lain');

  const SavedKind(this.id, this.label);

  final String id;
  final String label;

  static SavedKind? fromId(Object? id) {
    for (final k in values) {
      if (k.id == id) return k;
    }
    return null;
  }
}

class SavedPlace {
  const SavedPlace({required this.kind, required this.place, required this.raw});

  final SavedKind kind;
  final PlaceResult place;

  /// Rekod asal dalam storan (untuk dipadam dengan tepat).
  final String raw;
}

/// Storan lokasi Rumah / Pejabat / Favourite pada peranti.
/// Format rekod kekal sama seperti sebelum ini (kunci `saved_places_v6`).
class SavedPlacesStore {
  static const _key = 'saved_places_v6';

  static Future<List<SavedPlace>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList(_key) ?? const <String>[];
    final out = <SavedPlace>[];
    for (final entry in entries) {
      final parsed = _parse(entry);
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  static SavedPlace? _parse(String entry) {
    try {
      final item = jsonDecode(entry);
      if (item is! Map) return null;
      final kind = SavedKind.fromId(item['kind']);
      final name = item['name'];
      final address = item['address'];
      final lat = item['lat'];
      final lng = item['lng'];
      if (kind == null ||
          name is! String ||
          address is! String ||
          lat is! num ||
          lng is! num) {
        return null;
      }
      return SavedPlace(
        kind: kind,
        raw: entry,
        place: PlaceResult(
          name: name,
          address: address,
          location: LatLng(lat.toDouble(), lng.toDouble()),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// Simpan lokasi. Rumah & Pejabat hanya satu (ganti yang lama);
  /// Favourite boleh banyak (kecuali lokasi yang sama).
  static Future<bool> save(SavedKind kind, PlaceResult place) async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList(_key) ?? const <String>[];
    final kept = entries.where((entry) {
      final item = _parse(entry);
      if (item == null) return false; // buang rekod rosak
      if (item.kind != kind) return true;
      if (kind != SavedKind.favourite) return false;
      return !(item.place.location.lat == place.location.lat &&
          item.place.location.lng == place.location.lng);
    }).toList();
    kept.add(jsonEncode({
      'kind': kind.id,
      'name': place.name,
      'address': place.address,
      'lat': place.location.lat,
      'lng': place.location.lng,
    }));
    return prefs.setStringList(_key, kept);
  }

  static Future<bool> delete(SavedPlace place) async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList(_key) ?? const <String>[];
    return prefs.setStringList(
      _key,
      entries.where((e) => e != place.raw).toList(),
    );
  }
}
