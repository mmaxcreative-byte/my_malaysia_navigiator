import 'package:material_ui/material_ui.dart';

/// true = tema malam. Ditukar oleh skrin navigasi (auto/siang/malam).
final ValueNotifier<bool> nightMode = ValueNotifier<bool>(isNightHour());

/// Waktu malam: 7 petang hingga 7 pagi.
bool isNightHour([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  return h < 7 || h >= 19;
}

ThemeData _navigationTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF087CAC),
        brightness: brightness,
      ).copyWith(
        surface: isDark ? const Color(0xFF152338) : const Color(0xFFF9FBFF),
        surfaceContainerHigh: isDark
            ? const Color(0xFF202F47)
            : const Color(0xFFE9F3F8),
        primary: isDark ? const Color(0xFF55CBED) : const Color(0xFF076E99),
        onPrimary: isDark ? const Color(0xFF07364C) : const Color(0xFFFFFFFF),
        primaryContainer: isDark
            ? const Color(0xFF204D68)
            : const Color(0xFFD5F4FA),
        onPrimaryContainer: isDark
            ? const Color(0xFFC9F7FF)
            : const Color(0xFF063A56),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
  );
}

final ThemeData lightTheme = _navigationTheme(Brightness.light);
final ThemeData darkTheme = _navigationTheme(Brightness.dark);
