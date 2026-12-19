import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alerts_api.dart';
import 'geo_utils.dart';
import 'instructions_ms.dart';
import 'models.dart';
import 'saved_places.dart';
import 'toll_api.dart';
import 'trip_costs.dart';
import 'v6_ui.dart';

// ===========================================================================
// Laman utama
// ===========================================================================

/// Kepala laman utama tanpa versi besar: logo, gradient dan siluet Kuala Lumpur.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 16 : 22),
      child: SizedBox(
        height: compact ? 84 : 176,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF061B44),
                    Color(0xFF16417D),
                    Color(0xFF784E94),
                    Color(0xFFFF9B68),
                  ],
                  stops: [0, 0.45, 0.8, 1],
                ),
              ),
            ),
            const CustomPaint(painter: SkylinePainter()),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  compact ? 10 : 16, compact ? 8 : 16, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Logo(size: compact ? 40 : 62),
                  SizedBox(width: compact ? 8 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          const TextSpan(text: 'My Malaysia\nNavigator'),
                          maxLines: 2,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: compact ? 15 : 27,
                            height: 1.05,
                            shadows: const [
                              Shadow(blurRadius: 8, color: Colors.black54),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'V9',
                            style: TextStyle(
                              color: const Color(0xFFEBD79D),
                              fontSize: compact ? 9 : 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(height: 3),
                          const Text(
                            'Navigasi Pintar untuk Malaysia',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              shadows: [
                                Shadow(blurRadius: 6, color: Colors.black54),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.location_on, size: size, color: Colors.white),
          Icon(Icons.location_on, size: size * 0.86,
              color: const Color(0xFFCC1F2F)),
          Positioned(
            top: size * 0.2,
            child: Container(
              width: size * 0.34,
              height: size * 0.34,
              decoration: const BoxDecoration(
                color: Color(0xFF0B2A7A),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.navigation, size: size * 0.22,
                  color: const Color(0xFFFFC83D)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Siluet Kuala Lumpur: dua menara berkembar dan menara telekomunikasi.
class SkylinePainter extends CustomPainter {
  const SkylinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final far = Paint()..color = const Color(0xFF223D74);
    final near = Paint()..color = const Color(0xFF081D46);
    final light = Paint()..color = const Color(0xFFFFD688);

    // Barisan bangunan jauh.
    for (var i = 0; i < 14; i++) {
      final x = w * i / 14;
      final bh = h * (0.18 + (i * 37 % 11) / 40);
      canvas.drawRect(Rect.fromLTWH(x, h - bh, w / 16, bh), far);
    }
    // Dua menara tinggi bersebelahan.
    void tower(double cx, double top) {
      final path = Path()
        ..moveTo(cx - w * 0.022, h)
        ..lineTo(cx - w * 0.022, h * top + h * 0.12)
        ..lineTo(cx - w * 0.012, h * top + h * 0.06)
        ..lineTo(cx, h * top)
        ..lineTo(cx + w * 0.012, h * top + h * 0.06)
        ..lineTo(cx + w * 0.022, h * top + h * 0.12)
        ..lineTo(cx + w * 0.022, h)
        ..close();
      canvas.drawPath(path, near);
    }

    tower(w * 0.62, 0.32);
    tower(w * 0.70, 0.32);
    canvas.drawRect(
        Rect.fromLTWH(w * 0.62, h * 0.62, w * 0.08, h * 0.02), near);
    // Menara telekomunikasi.
    canvas.drawRect(Rect.fromLTWH(w * 0.86, h * 0.42, w * 0.008, h), near);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.864, h * 0.5),
            width: w * 0.035,
            height: h * 0.06),
        near);
    // Barisan bangunan dekat.
    for (var i = 0; i < 9; i++) {
      final x = w * i / 9;
      final bh = h * (0.08 + (i * 53 % 7) / 50);
      canvas.drawRect(Rect.fromLTWH(x, h - bh, w / 10, bh), near);
      canvas.drawRect(
          Rect.fromLTWH(x + 4, h - bh + 4, 2.5, 2.5), light);
    }
  }

  @override
  bool shouldRepaint(covariant SkylinePainter oldDelegate) => false;
}

/// Latar penuh laman utama (bukan peta): langit malam, bintang dan
/// lebuh raya bercahaya di bahagian bawah — seperti konsep V7.
class HomeBackground extends StatelessWidget {
  const HomeBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF081633),
            Color(0xFF0D2552),
            Color(0xFF173A73),
            Color(0xFF0A1A38),
          ],
          stops: [0, 0.45, 0.78, 1],
        ),
      ),
      child: CustomPaint(painter: _HomeScenePainter(), size: Size.infinite),
    );
  }
}

class _HomeScenePainter extends CustomPainter {
  const _HomeScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Bintang.
    final star = Paint()..color = const Color(0x99FFFFFF);
    for (var i = 0; i < 60; i++) {
      final x = (i * 97 % 1000) / 1000 * w;
      final y = (i * 53 % 1000) / 1000 * h * 0.55;
      canvas.drawCircle(Offset(x, y), (i % 3 == 0) ? 1.3 : 0.8, star);
    }

    // Cahaya ufuk.
    final horizon = h * 0.80;
    final glow = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00F2A65A), Color(0x55F2A65A), Color(0x00F2A65A)],
      ).createShader(Rect.fromLTWH(0, horizon - 60, w, 120));
    canvas.drawRect(Rect.fromLTWH(0, horizon - 60, w, 120), glow);

    // Bukit jauh.
    final hills = Path()..moveTo(0, horizon);
    for (var i = 0; i <= 8; i++) {
      final x = w * i / 8;
      hills.lineTo(x, horizon - 14 - (i * 37 % 5) * 6);
    }
    hills
      ..lineTo(w, horizon)
      ..close();
    canvas.drawPath(hills, Paint()..color = const Color(0xFF0F2547));

    // Bangunan kecil di ufuk.
    final city = Paint()..color = const Color(0xFF13305E);
    for (var i = 0; i < 26; i++) {
      final x = w * i / 26;
      final bh = 8.0 + (i * 41 % 9) * 4;
      canvas.drawRect(Rect.fromLTWH(x, horizon - bh, w / 34, bh), city);
    }

    // Tanah.
    canvas.drawRect(Rect.fromLTWH(0, horizon, w, h - horizon),
        Paint()..color = const Color(0xFF0A1A33));

    // Jalan raya perspektif.
    final road = Path()
      ..moveTo(w * 0.47, horizon)
      ..lineTo(w * 0.53, horizon)
      ..lineTo(w * 0.95, h)
      ..lineTo(w * 0.05, h)
      ..close();
    canvas.drawPath(road, Paint()..color = const Color(0xFF1B2433));

    // Garisan tepi bercahaya.
    final edge = Paint()
      ..color = const Color(0xFF7FB2FF)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(w * 0.47, horizon), Offset(w * 0.05, h), edge);
    canvas.drawLine(Offset(w * 0.53, horizon), Offset(w * 0.95, h), edge);

    // Garisan tengah putus-putus.
    final dash = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..strokeWidth = 3;
    for (var t = 0.05; t < 1; t += 0.12) {
      final y1 = horizon + (h - horizon) * t;
      final y2 = horizon + (h - horizon) * (t + 0.05);
      canvas.drawLine(Offset(w * 0.5, y1), Offset(w * 0.5, y2), dash);
    }
  }

  @override
  bool shouldRepaint(covariant _HomeScenePainter oldDelegate) => false;
}

/// Grid 4 jubin (Rumah, Pejabat, Favourite, Berdekatan, dll.).
class HomeTileRow extends StatelessWidget {
  const HomeTileRow({super.key, required this.tiles, this.compact = false});

  final List<V6Tile> tiles;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: compact ? 65 : 94,
      child: Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) SizedBox(width: compact ? 6 : 8),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
// Berdekatan
// ===========================================================================

/// Kategori carian berdekatan.
class NearbyCategory {
  const NearbyCategory(
    this.label,
    this.icon,
    this.color,
    this.categoryId,
    this.fallbackQuery,
  );

  final String label;
  final IconData icon;
  final Color color;

  /// ID kategori Mapbox Search Box.
  final String categoryId;

  /// Carian teks jika kategori tidak disokong.
  final String fallbackQuery;

  static const fuel = NearbyCategory('Stesen Minyak',
      Icons.local_gas_station_rounded, Color(0xFFFF5252), 'gas_station',
      'petrol station');

  static const main = <NearbyCategory>[
    fuel,
    NearbyCategory('Restoran', Icons.restaurant_rounded, Color(0xFFFFB300),
        'restaurant', 'restoran'),
    NearbyCategory('Pasar Raya', Icons.shopping_cart_rounded,
        Color(0xFF26C6DA), 'supermarket', 'pasar raya'),
    NearbyCategory('Hotel', Icons.hotel_rounded, Color(0xFF42A5F5), 'hotel',
        'hotel'),
    NearbyCategory('Masjid/Surau', Icons.mosque_rounded, Color(0xFF43A047),
        'mosque', 'masjid'),
    NearbyCategory('Hospital', Icons.local_hospital_rounded,
        Color(0xFFEC407A), 'hospital', 'hospital'),
    NearbyCategory('Parkir', Icons.local_parking_rounded, Color(0xFF1E88E5),
        'parking', 'parking'),
    NearbyCategory('ATM', Icons.atm_rounded, Color(0xFF29B6F6), 'atm', 'atm'),
    NearbyCategory('Tandas', Icons.wc_rounded, Color(0xFF64B5F6), 'toilet',
        'tandas awam'),
    NearbyCategory('Bengkel', Icons.build_rounded, Color(0xFF90A4AE),
        'car_repair', 'bengkel kereta'),
    NearbyCategory('Pengecas EV', Icons.ev_station_rounded,
        Color(0xFF66BB6A), 'charging_station', 'EV charging'),
  ];

  static const more = <NearbyCategory>[
    NearbyCategory('Surau', Icons.mosque_outlined, Color(0xFF43A047),
        'mosque', 'surau'),
    NearbyCategory('Klinik', Icons.medical_services_rounded,
        Color(0xFFEC407A), 'clinic', 'klinik'),
    NearbyCategory('Farmasi', Icons.local_pharmacy_rounded,
        Color(0xFF26A69A), 'pharmacy', 'farmasi'),
    NearbyCategory('Kafe', Icons.local_cafe_rounded, Color(0xFFA1887F),
        'cafe', 'kafe'),
    NearbyCategory('Kedai Serbaneka', Icons.storefront_rounded,
        Color(0xFFFFA726), 'convenience_store', 'kedai serbaneka'),
    NearbyCategory('Balai Polis', Icons.local_police_rounded,
        Color(0xFF5C6BC0), 'police_station', 'balai polis'),
  ];
}

/// Skrin "Berdekatan (Nearby)" — grid 3×4. Pulangkan kategori dipilih.
class NearbyPage extends StatelessWidget {
  const NearbyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final items = [...NearbyCategory.main];
    return V6Page(
      title: 'Berdekatan (Nearby)',
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = box.maxWidth > 560 ? 6 : 3;
          return GridView.count(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.05,
            children: [
              for (final c in items)
                V6Tile(
                  icon: c.icon,
                  iconColor: c.color,
                  label: c.label,
                  color: V6.card,
                  onTap: () => Navigator.of(context).pop(c),
                ),
              V6Tile(
                icon: Icons.more_horiz_rounded,
                label: 'Lain-lain',
                color: V6.card,
                onTap: () async {
                  final picked = await showModalBottomSheet<NearbyCategory>(
                    context: context,
                    showDragHandle: true,
                    backgroundColor: V6.card,
                    builder: (ctx) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final c in NearbyCategory.more)
                            ListTile(
                              leading: Icon(c.icon, color: c.color),
                              title: Text(c.label,
                                  style: const TextStyle(color: V6.text)),
                              onTap: () => Navigator.of(ctx).pop(c),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (picked != null && context.mounted) {
                    Navigator.of(context).pop(picked);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

// ===========================================================================
// Favourite (lokasi disimpan)
// ===========================================================================

typedef PlaceSearch = Future<List<PlaceResult>> Function(String query);

/// Skrin "Favourite (Lokasi Disimpan)". Pulangkan lokasi untuk navigasi.
class SavedPlacesPage extends StatefulWidget {
  const SavedPlacesPage({
    super.key,
    required this.search,
    this.initialFilter,
    this.myPos,
  });

  final PlaceSearch search;
  final SavedKind? initialFilter;
  final LatLng? myPos;

  @override
  State<SavedPlacesPage> createState() => _SavedPlacesPageState();
}

class _SavedPlacesPageState extends State<SavedPlacesPage> {
  late SavedKind? _filter = widget.initialFilter;
  List<SavedPlace>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final items = await SavedPlacesStore.load();
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal membaca lokasi tersimpan.');
    }
  }

  static (IconData, Color) _style(SavedKind kind) => switch (kind) {
        SavedKind.home => (Icons.home_rounded, const Color(0xFF1E6FE0)),
        SavedKind.work => (Icons.work_rounded, const Color(0xFF0E7EA8)),
        SavedKind.favourite => (Icons.star_rounded, const Color(0xFF8A5A12)),
      };

  Future<void> _add() async {
    final place = await showModalBottomSheet<PlaceResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: V6.card,
      builder: (ctx) => _AddPlaceSheet(search: widget.search),
    );
    if (place == null || !mounted) return;
    final kind = await showModalBottomSheet<SavedKind>(
      context: context,
      showDragHandle: true,
      backgroundColor: V6.card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Simpan "${place.name}" sebagai:',
                  style: const TextStyle(
                      color: V6.text, fontWeight: FontWeight.w700)),
            ),
            for (final k in SavedKind.values)
              ListTile(
                leading: Icon(_style(k).$1, color: V6.accent),
                title: Text(k == SavedKind.favourite ? 'Favourite' : k.label,
                    style: const TextStyle(color: V6.text)),
                onTap: () => Navigator.of(ctx).pop(k),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    final ok = await SavedPlacesStore.save(kind, place);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Lokasi disimpan.' : 'Lokasi gagal disimpan.'),
      behavior: SnackBarBehavior.floating,
    ));
    await _reload();
  }

  Future<void> _delete(SavedPlace item) async {
    final ok = await SavedPlacesStore.delete(item);
    if (ok) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final filtered = items == null
        ? const <SavedPlace>[]
        : items.where((i) => _filter == null || i.kind == _filter).toList();
    final pos = widget.myPos;

    Widget chip(String label, SavedKind? value) {
      final selected = _filter == value;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          selectedColor: V6.accent,
          backgroundColor: V6.card,
          side: BorderSide(color: selected ? V6.accent : V6.border),
          labelStyle: TextStyle(
            color: selected ? const Color(0xFF04222B) : V6.text,
            fontWeight: FontWeight.w700,
          ),
          onSelected: (_) => setState(() => _filter = value),
        ),
      );
    }

    return V6Page(
      title: 'Favourite (Lokasi Disimpan)',
      bottom: V6PrimaryButton(
        label: 'Tambah Lokasi',
        icon: Icons.add,
        onPressed: _add,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                chip('Semua', null),
                chip('Rumah', SavedKind.home),
                chip('Pejabat', SavedKind.work),
                chip('Lain-lain', SavedKind.favourite),
              ],
            ),
          ),
          Expanded(
            child: items == null
                ? Center(
                    child: _error == null
                        ? const CircularProgressIndicator()
                        : Text(_error!,
                            style: const TextStyle(color: V6.textDim)),
                  )
                : filtered.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Belum ada lokasi disimpan.\n'
                            'Tekan "Tambah Lokasi", atau ikon bintang pada '
                            'hasil carian.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: V6.textDim),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final item = filtered[i];
                          final (icon, bg) = _style(item.kind);
                          final title = item.kind == SavedKind.favourite
                              ? item.place.name
                              : '${item.kind.label} · ${item.place.name}';
                          return V6ListCard(
                            icon: icon,
                            iconBg: bg,
                            iconColor: item.kind == SavedKind.favourite
                                ? const Color(0xFFFFC83D)
                                : Colors.white,
                            title: title,
                            subtitle: item.place.address,
                            detail: pos == null
                                ? null
                                : formatDistance(
                                    distanceBetween(pos, item.place.location)),
                            onTap: () =>
                                Navigator.of(context).pop(item.place),
                            trailing: PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert,
                                  color: V6.text),
                              color: V6.cardHigh,
                              onSelected: (action) {
                                if (action == 'go') {
                                  Navigator.of(context).pop(item.place);
                                } else if (action == 'delete') {
                                  _delete(item);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'go',
                                  child: Text('Navigasi ke sini'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Padam'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _AddPlaceSheet extends StatefulWidget {
  const _AddPlaceSheet({required this.search});

  final PlaceSearch search;

  @override
  State<_AddPlaceSheet> createState() => _AddPlaceSheetState();
}

class _AddPlaceSheetState extends State<_AddPlaceSheet> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<PlaceResult> _results = const [];
  bool _busy = false;
  String? _message;
  int _rev = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 3) {
      setState(() {
        _results = const [];
        _message = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () => _run(q));
  }

  Future<void> _run(String q) async {
    final rev = ++_rev;
    setState(() => _busy = true);
    List<PlaceResult> results = const [];
    String? message;
    try {
      results = await widget.search(q);
      if (results.isEmpty) message = 'Tiada hasil untuk "$q".';
    } catch (_) {
      message = 'Carian gagal.';
    }
    if (!mounted || rev != _rev) return;
    setState(() {
      _busy = false;
      _results = results;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  onChanged: _changed,
                  style: const TextStyle(color: V6.text),
                  decoration: InputDecoration(
                    hintText: 'Cari lokasi untuk disimpan',
                    hintStyle: const TextStyle(color: V6.textDim),
                    prefixIcon: const Icon(Icons.search, color: V6.accent),
                    suffixIcon: _busy
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : null,
                    filled: true,
                    fillColor: V6.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: V6.border),
                    ),
                  ),
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_message!,
                      style: const TextStyle(color: V6.textDim)),
                ),
              Expanded(
                child: ListView(
                  children: [
                    for (final r in _results)
                      ListTile(
                        leading: const Icon(Icons.place, color: V6.accent),
                        title: Text(r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: V6.text)),
                        subtitle: Text(r.address,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: V6.textDim)),
                        onTap: () => Navigator.of(context).pop(r),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Amaran Jalan Raya
// ===========================================================================

/// Insiden laluan beserta jarak di hadapan (untuk skrin amaran).
class IncidentAhead {
  const IncidentAhead(this.incident, this.distance);

  final RouteIncident incident;
  final double? distance;
}

/// Gaya kad amaran: ikon, warna latar, tajuk.
(IconData, Color, String) incidentStyle(String type) => switch (type) {
      'accident' => (Icons.car_crash_rounded, const Color(0xFF8E1F2A),
          'Kemalangan'),
      'road_closure' => (Icons.block_rounded, const Color(0xFF8E1F2A),
          'Jalan ditutup'),
      'roadblock' => (Icons.dangerous_rounded, const Color(0xFF8E1F2A),
          'Sekatan jalan raya'),
      'construction' => (Icons.construction_rounded,
          const Color(0xFF8A5A12), 'Kerja jalan'),
      'flood' => (Icons.flood_rounded, const Color(0xFF8E1F2A),
          'Jalan dinaiki air'),
      'flood_risk' => (Icons.flood_rounded, const Color(0xFF8A5A12),
          'Berisiko banjir'),
      'weather' => (Icons.thunderstorm_rounded, const Color(0xFF1E4E8C),
          'Cuaca buruk'),
      'congestion' => (Icons.traffic_rounded, const Color(0xFF8A5A12),
          'Kesesakan'),
      _ => (incidentIcon(type), const Color(0xFF4A3D7A), incidentLabel(type)),
    };

/// Skrin "Amaran Jalan Raya": insiden di laluan (Mapbox) + amaran cuaca
/// rasmi MET Malaysia (data.gov.my).
class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key, this.incidents = const []});

  final List<IncidentAhead> incidents;

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  List<WeatherWarning>? _weather;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _error = null);
    try {
      final list = await WeatherWarnings.fetch(force: force);
      if (mounted) setState(() => _weather = list);
    } on WeatherWarningException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat amaran cuaca.');
    }
  }

  static String _ago(DateTime? t) {
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 60) return 'Dikemas kini ${d.inMinutes.clamp(1, 59)} min lalu';
    if (d.inHours < 24) return 'Dikemas kini ${d.inHours} jam lalu';
    return 'Dikemas kini ${d.inDays} hari lalu';
  }

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    Widget section(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Text(text,
              style: const TextStyle(
                  color: V6.textDim,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  letterSpacing: 0.4)),
        );

    return V6Page(
      title: 'Amaran Jalan Raya',
      child: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            section('DI LALUAN ANDA'),
            if (widget.incidents.isEmpty)
              const V6ListCard(
                icon: Icons.verified_rounded,
                iconBg: Color(0xFF1E6B45),
                title: 'Tiada insiden dilaporkan',
                subtitle: 'Pilih destinasi untuk menyemak insiden di laluan '
                    'anda (kemalangan, kerja jalan, jalan ditutup).',
              )
            else
              for (final item in widget.incidents) ...[
                Builder(builder: (_) {
                  final (icon, bg, title) = incidentStyle(item.incident.type);
                  final d = item.distance;
                  return V6ListCard(
                    icon: icon,
                    iconBg: bg,
                    title: title,
                    subtitle: item.incident.description.isNotEmpty
                        ? item.incident.description
                        : (item.incident.closed
                            ? 'Jalan ditutup'
                            : 'Berhati-hati di kawasan ini'),
                    detail: d == null
                        ? '(Sumber: Mapbox Traffic)'
                        : '${formatDistance(d)} di hadapan · Sumber: Mapbox',
                  );
                }),
                const SizedBox(height: 10),
              ],
            section('AMARAN CUACA RASMI (MET MALAYSIA)'),
            if (weather == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              V6ListCard(
                icon: Icons.cloud_off_rounded,
                iconBg: V6.cardHigh,
                title: 'Amaran cuaca tidak dapat dimuat',
                subtitle: _error,
                trailing: IconButton(
                  icon: const Icon(Icons.refresh, color: V6.accent),
                  onPressed: () => _load(force: true),
                ),
              )
            else if (weather!.isEmpty)
              const V6ListCard(
                icon: Icons.wb_sunny_rounded,
                iconBg: Color(0xFF1E6B45),
                title: 'Tiada amaran cuaca aktif',
                subtitle: 'Tiada amaran cuaca dikeluarkan oleh MET Malaysia '
                    'untuk tempoh ini.',
              )
            else
              for (final w in weather) ...[
                V6ListCard(
                  icon: w.isRain
                      ? Icons.flood_rounded
                      : (w.isThunderstorm
                          ? Icons.thunderstorm_rounded
                          : (w.isWind ? Icons.air_rounded : Icons.cloud_rounded)),
                  iconBg: w.isRain
                      ? const Color(0xFF8A5A12)
                      : const Color(0xFF1E4E8C),
                  iconColor:
                      w.isRain ? const Color(0xFFFFC83D) : Colors.white,
                  title: w.isRain
                      ? 'Berisiko banjir · ${w.heading.isNotEmpty ? w.heading : w.title}'
                      : (w.heading.isNotEmpty ? w.heading : w.title),
                  subtitle: w.text,
                  detail: [
                    'Amaran cuaca: MET Malaysia',
                    if (_ago(w.issued).isNotEmpty) _ago(w.issued),
                  ].join(' · '),
                ),
                const SizedBox(height: 10),
              ],
            section('KAMERA HAD LAJU & SEKATAN JALAN RAYA'),
            const V6ListCard(
              icon: Icons.photo_camera_rounded,
              iconBg: V6.cardHigh,
              title: 'Belum tersedia',
              subtitle: 'Tiada sumber data rasmi terbuka untuk lokasi kamera '
                  'AWAS atau sekatan jalan raya. Aplikasi tidak akan '
                  'memaparkan maklumat yang tidak disahkan.',
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Kadar Tol Malaysia
// ===========================================================================

/// Skrin "Kadar Tol Malaysia": semak caj Kelas 1–5 antara dua plaza.
class TollRatePage extends StatefulWidget {
  const TollRatePage({
    super.key,
    required this.rates,
    this.initialClass = VehicleClass.kelas1,
  });

  final TollRates rates;
  final VehicleClass initialClass;

  @override
  State<TollRatePage> createState() => _TollRatePageState();
}

class _TollRatePageState extends State<TollRatePage> {
  List<TollTable>? _tables;
  List<String> _names = const [];
  bool _failed = false;
  String? _from;
  String? _to;
  late VehicleClass _class = widget.initialClass;
  int _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final vehicleClass = _class;
    setState(() {
      _failed = false;
      _tables = null;
    });
    final tables = await widget.rates.tables(vehicleClass: vehicleClass.code);
    if (!mounted || revision != _loadRevision) return;
    setState(() {
      _tables = tables;
      _failed = tables == null;
      _names = tables == null ? const [] : TollRates.plazaNames(tables);
    });
  }

  Future<String?> _pick(String title) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: V6.card,
      builder: (ctx) => _PlazaPicker(title: title, names: _names),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tables = _tables;
    final from = _from;
    final to = _to;
    final amount = tables != null && from != null && to != null
        ? TollRates.quote(from, to, tables, vehicleClass: _class.code)
        : null;

    Widget field(String label, String? value, VoidCallback onTap) =>
        V6ListCard(
          icon: Icons.toll_rounded,
          iconBg: V6.cardHigh,
          iconColor: V6.accent,
          title: value ?? 'Pilih plaza',
          subtitle: label,
          onTap: tables == null ? null : onTap,
          trailing: const Icon(Icons.chevron_right, color: V6.textDim),
        );

    return V6Page(
      title: 'Kadar Tol Malaysia',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final vc in VehicleClass.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('rate-class-${vc.code}'),
                      avatar: Icon(vc.icon,
                          size: 18, color: vc == _class ? V6.bg : V6.accent),
                      label: Text(vc.label),
                      selected: vc == _class,
                      selectedColor: V6.accent,
                      backgroundColor: V6.card,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: vc == _class ? V6.bg : V6.text,
                      ),
                      onSelected: (_) {
                        if (vc == _class) return;
                        setState(() => _class = vc);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (tables == null && !_failed)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            V6ListCard(
              icon: Icons.cloud_off_rounded,
              iconBg: V6.cardHigh,
              title: 'Jadual kadar tol tidak dapat dimuat',
              subtitle: 'Semak sambungan internet dan cuba lagi.',
              trailing: IconButton(
                icon: const Icon(Icons.refresh, color: V6.accent),
                onPressed: _load,
              ),
            )
          else ...[
            field('Plaza masuk', from, () async {
              final v = await _pick('Plaza masuk');
              if (v != null) setState(() => _from = v);
            }),
            const SizedBox(height: 10),
            field('Plaza keluar', to, () async {
              final v = await _pick('Plaza keluar');
              if (v != null) setState(() => _to = v);
            }),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: V6.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: V6.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Anggaran Caj Tol (${_class.label} · '
                      '${_class.description.toLowerCase()})',
                      style: const TextStyle(
                          color: V6.textDim, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                    from == null || to == null
                        ? '—'
                        : (amount == null
                            ? 'Tiada data'
                            : 'RM ${amount.toStringAsFixed(2)}'),
                    style: const TextStyle(
                      color: Color(0xFFFFC83D),
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (from != null && to != null && amount == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Kadar untuk pasangan plaza ini tiada dalam jadual.',
                        style: TextStyle(color: V6.textDim),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Sumber: jadual kadar tol awam (pihak ketiga) dan kadar rata '
              'MEX. Liputan belum meliputi semua lebuh raya; sila rujuk '
              'pengendali lebuh raya untuk kadar rasmi.',
              style: TextStyle(color: V6.textDim, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlazaPicker extends StatefulWidget {
  const _PlazaPicker({required this.title, required this.names});

  final String title;
  final List<String> names;

  @override
  State<_PlazaPicker> createState() => _PlazaPickerState();
}

class _PlazaPickerState extends State<_PlazaPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toUpperCase();
    final list = q.isEmpty
        ? widget.names
        : widget.names.where((n) => n.contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _q = v),
                  style: const TextStyle(color: V6.text),
                  decoration: InputDecoration(
                    hintText: 'Cari ${widget.title.toLowerCase()}',
                    hintStyle: const TextStyle(color: V6.textDim),
                    prefixIcon: const Icon(Icons.search, color: V6.accent),
                    filled: true,
                    fillColor: V6.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: V6.border),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(list[i],
                        style: const TextStyle(color: V6.text)),
                    onTap: () => Navigator.of(context).pop(list[i]),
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
