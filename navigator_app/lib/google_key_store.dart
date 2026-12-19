import 'package:shared_preferences/shared_preferences.dart';

/// Kunci Google Places yang ditampal pengguna dalam apps. Disimpan pada
/// peranti ini sahaja — tidak dihantar ke GitHub atau ke mana-mana pelayan
/// selain Google.
class GoogleKeyStore {
  static const _key = 'google_places_key_v1';

  /// Kunci API Google bermula "AIza" dan panjangnya 39 aksara.
  static bool looksValid(String key) =>
      RegExp(r'^AIza[0-9A-Za-z_\-]{35}$').hasMatch(key.trim());

  /// "AIza…AbCd" untuk paparan tanpa mendedahkan keseluruhan kunci.
  static String masked(String key) {
    final k = key.trim();
    if (k.length < 10) return '••••';
    return '${k.substring(0, 4)}…${k.substring(k.length - 4)}';
  }

  static Future<String> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_key) ?? '';
      return looksValid(value) ? value.trim() : '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> save(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, key.trim());
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
