import 'package:material_ui/material_ui.dart';

/// Palet V7: biru malam + aksen sian premium.
class V6 {
  static const Color bg = Color(0xFF06152E);
  static const Color bgTop = Color(0xFF0A2554);
  static const Color card = Color(0xFF0D2B56);
  static const Color cardHigh = Color(0xFF143D78);
  static const Color border = Color(0xFF2472A7);
  static const Color accent = Color(0xFF14E6F2);
  static const Color accentDark = Color(0xFF0E7490);
  static const Color text = Color(0xFFF1F6FF);
  static const Color textDim = Color(0xFFA9BBD6);
  static const Color green = Color(0xFF1E9E52);
  static const Color greenDark = Color(0xFF137A3E);
  static const Color laneBlue = Color(0xFF1A73E8);
  static const Color danger = Color(0xFFE5484D);
  static const Color warning = Color(0xFFF5A524);
}

/// Halaman penuh bertema V6 (latar biru malam, butang kembali).
class V6Page extends StatelessWidget {
  const V6Page({
    super.key,
    required this.title,
    required this.child,
    this.bottom,
  });

  final String title;
  final Widget child;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: V6.accent,
          brightness: Brightness.dark,
        ).copyWith(
          surface: V6.card,
          primary: V6.accent,
          onPrimary: const Color(0xFF04222B),
        ),
        scaffoldBackgroundColor: V6.bg,
      ),
      child: Scaffold(
        backgroundColor: V6.bg,
        appBar: AppBar(
          backgroundColor: V6.bg,
          foregroundColor: V6.text,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 21,
              color: V6.text,
            ),
          ),
        ),
        body: SafeArea(top: false, child: child),
        bottomNavigationBar: bottom == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: bottom,
                ),
              ),
      ),
    );
  }
}

/// Jubin ikon besar (laman utama & Berdekatan).
class V6Tile extends StatelessWidget {
  const V6Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = V6.cardHigh,
    this.iconColor = Colors.white,
    this.compact = false,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final Color iconColor;
  final bool compact;

  /// Bilangan kecil di penjuru (contoh: bilangan amaran aktif).
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final count = badge;
    final radius = BorderRadius.circular(compact ? 12 : 18);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: iconColor.withValues(alpha: 0.50)),
            boxShadow: [
              BoxShadow(
                color: iconColor.withValues(alpha: 0.16),
                blurRadius: compact ? 7 : 14,
                offset: const Offset(0, 4),
              ),
            ],
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(color, iconColor, 0.16)!,
                color,
                Color.lerp(color, Colors.black, 0.20)!,
              ],
            ),
          ),
          padding: EdgeInsets.symmetric(
              vertical: compact ? 6 : 10, horizontal: 4),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: iconColor, size: compact ? 25 : 34),
                    SizedBox(height: compact ? 3 : 6),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 10.5 : 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              if (count != null && count > 0)
                Positioned(
                  top: -4,
                  right: 0,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: V6.danger,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kad senarai V6 (ikon berwarna di kiri).
class V6ListCard extends StatelessWidget {
  const V6ListCard({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.title,
    this.subtitle,
    this.detail,
    this.trailing,
    this.onTap,
    this.iconColor = Colors.white,
    this.highlight = false,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: V6.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: highlight ? V6.accent : V6.border,
          width: highlight ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: iconColor, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: V6.text,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: V6.textDim, fontSize: 13.5),
                        ),
                      ),
                    if (detail != null && detail!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          detail!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: V6.textDim,
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Butang utama sian (contoh "Guna Laluan Ini", "Tambah Lokasi").
class V6PrimaryButton extends StatelessWidget {
  const V6PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: V6.accent,
          foregroundColor: const Color(0xFF04222B),
          disabledBackgroundColor: V6.cardHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(27),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon), const SizedBox(width: 8)],
            Text(label),
          ],
        ),
      ),
    );
  }
}


/// Bottom bar V7: actions sebenar sahaja, bukan butang hiasan.
class V7BottomNav extends StatelessWidget {
  const V7BottomNav({
    super.key,
    required this.onHome,
    required this.onMap,
    required this.onTrips,
    required this.onSettings,
    this.selectedIndex = 0,
  });

  final VoidCallback onHome;
  final VoidCallback onMap;
  final VoidCallback onTrips;
  final VoidCallback onSettings;
  final int selectedIndex;

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, VoidCallback)>[
      (Icons.home_rounded, 'Utama', onHome),
      (Icons.map_rounded, 'Peta', onMap),
      (Icons.route_rounded, 'Perjalanan', onTrips),
      (Icons.settings_rounded, 'Tetapan', onSettings),
    ];
    return Container(
      height: 64,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xF7082855), Color(0xF706193D)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF1768A0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x6600AADD),
            blurRadius: 12,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: InkWell(
                key: ValueKey('v7-tab-$i'),
                borderRadius: BorderRadius.circular(16),
                onTap: items[i].$3,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(items[i].$1,
                        size: 23,
                        color: i == selectedIndex
                            ? V6.accent : V6.textDim),
                    const SizedBox(height: 3),
                    Text(
                      items[i].$2,
                      maxLines: 1,
                      style: TextStyle(
                        color: i == selectedIndex
                            ? V6.accent : V6.textDim,
                        fontSize: 10.5,
                        fontWeight: i == selectedIndex
                            ? FontWeight.w900 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}


/// Status sebenar pada laman utama. Tidak memaparkan cuaca/suhu atau
/// kelajuan trafik rekaan seperti gambar ilustrasi pemasaran.
class V7LiveInfoPanel extends StatelessWidget {
  const V7LiveInfoPanel({
    super.key,
    required this.weatherWarningCount,
  });

  /// null apabila API gagal atau belum memberi data.
  final int? weatherWarningCount;

  @override
  Widget build(BuildContext context) {
    final status = weatherWarningCount == null
        ? 'Data belum tersedia'
        : weatherWarningCount == 0
            ? 'Tiada amaran aktif'
            : '$weatherWarningCount amaran aktif';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF50A3964), Color(0xF5062048)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2495C4)),
        boxShadow: const [
          BoxShadow(color: Color(0x3300C0FF), blurRadius: 12),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Info Terkini',
            style: TextStyle(
              color: V6.text,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.cloud_rounded,
                        color: Color(0xFF58DAF1), size: 26),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Cuaca • MET Malaysia',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: V6.textDim,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600)),
                          Text(
                            status,
                            maxLines: 2,
                            style: const TextStyle(
                              color: V6.text,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.traffic_rounded,
                        color: Color(0xFF4CE5BA), size: 26),
                    SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Trafik',
                              style: TextStyle(
                                color: V6.textDim,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              )),
                          Text('Pilih laluan untuk semak',
                              maxLines: 2,
                              style: TextStyle(
                                color: V6.text,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              )),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
