import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'instructions_ms.dart';
import 'models.dart';
import 'toll_api.dart';
import 'v6_ui.dart';

/// Kelas kenderaan tol mengikut Lembaga Lebuhraya Malaysia (LLM).
enum VehicleClass {
  kelas1(1, 'Kelas 1', 'Kereta / MPV / SUV', Icons.directions_car_rounded),
  kelas2(2, 'Kelas 2', 'Van / lori 2 gandar', Icons.airport_shuttle_rounded),
  kelas3(3, 'Kelas 3', 'Lori 3 gandar ke atas', Icons.local_shipping_rounded),
  kelas4(4, 'Kelas 4', 'Teksi', Icons.local_taxi_rounded),
  kelas5(5, 'Kelas 5', 'Bas', Icons.directions_bus_rounded);

  const VehicleClass(this.code, this.label, this.description, this.icon);

  final int code;
  final String label;
  final String description;
  final IconData icon;

  static VehicleClass fromCode(int? code) => VehicleClass.values.firstWhere(
        (v) => v.code == code,
        orElse: () => VehicleClass.kelas1,
      );
}

/// Tetapan kos perjalanan: kelas tol, penggunaan dan harga minyak.
/// Disimpan pada peranti sahaja.
class TripCostSettings {
  const TripCostSettings({
    this.vehicleClass = VehicleClass.kelas1,
    this.litresPer100Km = defaultLitresPer100Km,
    this.fuelPriceRm = defaultFuelPriceRm,
  });

  /// Anggaran purata kereta biasa; pengguna boleh ubah.
  static const double defaultLitresPer100Km = 7.0;

  /// RON95 BUDI95 (RM1.99/liter, Disember 2026). Boleh diubah oleh pengguna
  /// (contoh harga tanpa subsidi) kerana harga ditetapkan setiap minggu.
  static const double defaultFuelPriceRm = 1.99;

  /// Baki minimum yang disyorkan sebelum masuk lebuh raya.
  static const double balanceReminderRm = 20;

  final VehicleClass vehicleClass;
  final double litresPer100Km;
  final double fuelPriceRm;

  TripCostSettings copyWith({
    VehicleClass? vehicleClass,
    double? litresPer100Km,
    double? fuelPriceRm,
  }) =>
      TripCostSettings(
        vehicleClass: vehicleClass ?? this.vehicleClass,
        litresPer100Km: litresPer100Km ?? this.litresPer100Km,
        fuelPriceRm: fuelPriceRm ?? this.fuelPriceRm,
      );

  /// Kos minyak sehala (RM) bagi jarak [meters].
  double fuelCostRm(double meters) =>
      meters / 1000 / 100 * litresPer100Km * fuelPriceRm;

  static bool validLitres(double? v) => v != null && v >= 2 && v <= 60;
  static bool validPrice(double? v) => v != null && v >= 0.5 && v <= 15;

  static const _kClass = 'trip_vehicle_class';
  static const _kLitres = 'trip_litres_100km';
  static const _kPrice = 'trip_fuel_price_rm';

  static Future<TripCostSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final litres = prefs.getDouble(_kLitres);
      final price = prefs.getDouble(_kPrice);
      return TripCostSettings(
        vehicleClass: VehicleClass.fromCode(prefs.getInt(_kClass)),
        litresPer100Km:
            validLitres(litres) ? litres! : defaultLitresPer100Km,
        fuelPriceRm: validPrice(price) ? price! : defaultFuelPriceRm,
      );
    } catch (_) {
      return const TripCostSettings();
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kClass, vehicleClass.code);
      await prefs.setDouble(_kLitres, litresPer100Km);
      await prefs.setDouble(_kPrice, fuelPriceRm);
    } catch (_) {
      // Tidak kritikal: tetapan kekal untuk sesi ini sahaja.
    }
  }
}

/// Format "RM 12.34".
String formatRm(double amount) => 'RM ${amount.toStringAsFixed(2)}';

/// Helaian "Pecahan Tol & Kos Trip": kelas kenderaan, plaza demi plaza,
/// tol pergi-balik, anggaran minyak dan peringatan baki TnG/RFID.
class TripCostSheet extends StatefulWidget {
  const TripCostSheet({
    super.key,
    required this.route,
    required this.rates,
    required this.settings,
    required this.onSettingsChanged,
  });

  final NavRoute route;
  final TollRates rates;
  final TripCostSettings settings;
  final ValueChanged<TripCostSettings> onSettingsChanged;

  @override
  State<TripCostSheet> createState() => _TripCostSheetState();
}

class _TripCostSheetState extends State<TripCostSheet> {
  late TripCostSettings _settings = widget.settings;
  late Future<TollBreakdown?> _breakdown = _load();

  Future<TollBreakdown?> _load() => widget.rates.breakdown(
        widget.route,
        vehicleClass: _settings.vehicleClass.code,
      );

  void _update(TripCostSettings next, {bool reloadTolls = false}) {
    setState(() {
      _settings = next;
      if (reloadTolls) _breakdown = _load();
    });
    widget.onSettingsChanged(next);
  }

  Future<void> _editFuel() async {
    final litres = TextEditingController(
        text: _settings.litresPer100Km.toStringAsFixed(1));
    final price =
        TextEditingController(text: _settings.fuelPriceRm.toStringAsFixed(2));
    final result = await showDialog<(double, double)>(
      context: context,
      builder: (ctx) {
        String? error;
        return StatefulBuilder(
          builder: (ctx, setDialog) => AlertDialog(
            title: const Text('Tetapan minyak'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('fuel-litres'),
                  controller: litres,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Penggunaan (liter / 100 km)',
                  ),
                ),
                TextField(
                  key: const ValueKey('fuel-price'),
                  controller: price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Harga minyak (RM / liter)',
                    helperText: 'RON95 BUDI95: RM1.99',
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!,
                        style: const TextStyle(color: V6.danger)),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  double? parse(TextEditingController c) =>
                      double.tryParse(c.text.trim().replaceAll(',', '.'));
                  final l = parse(litres);
                  final p = parse(price);
                  if (!TripCostSettings.validLitres(l)) {
                    setDialog(() => error = 'Penggunaan mesti 2–60 L/100km.');
                    return;
                  }
                  if (!TripCostSettings.validPrice(p)) {
                    setDialog(() => error = 'Harga mesti RM0.50–RM15.00.');
                    return;
                  }
                  Navigator.pop(ctx, (l!, p!));
                },
                child: const Text('Simpan'),
              ),
            ],
          ),
        );
      },
    );
    // Pengawal tidak dilupuskan serta-merta kerana dialog masih beranimasi
    // keluar; ia dibuang oleh pengutip sampah.
    if (!mounted || result == null) return;
    _update(_settings.copyWith(
      litresPer100Km: result.$1,
      fuelPriceRm: result.$2,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final fuel = _settings.fuelCostRm(route.distance);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: V6.text),
            child: FutureBuilder<TollBreakdown?>(
              future: _breakdown,
              builder: (context, snapshot) {
                final loading =
                    snapshot.connectionState != ConnectionState.done;
                final breakdown = snapshot.data;
                final toll = breakdown?.totalRm;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Pecahan Tol & Kos Trip',
                            style: TextStyle(
                              color: V6.text,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (toll != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3A2E05),
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: const Color(0xFFFFC83D)),
                            ),
                            child: Text(
                              formatRm(toll),
                              key: const ValueKey('trip-toll-total'),
                              style: const TextStyle(
                                color: Color(0xFFFFC83D),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatDistance(route.distance)} • '
                      '${formatDuration(route.duration)}',
                      style: const TextStyle(color: V6.textDim),
                    ),
                    const SizedBox(height: 14),
                    const Text('Kelas kenderaan',
                        style: TextStyle(
                            color: V6.textDim, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 42,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final vc in VehicleClass.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                key: ValueKey('vehicle-class-${vc.code}'),
                                avatar: Icon(vc.icon,
                                    size: 18,
                                    color: vc == _settings.vehicleClass
                                        ? V6.bg
                                        : V6.accent),
                                label: Text(vc.label),
                                tooltip: vc.description,
                                selected: vc == _settings.vehicleClass,
                                selectedColor: V6.accent,
                                backgroundColor: V6.card,
                                labelStyle: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: vc == _settings.vehicleClass
                                      ? V6.bg
                                      : V6.text,
                                ),
                                onSelected: (_) => _update(
                                  _settings.copyWith(vehicleClass: vc),
                                  reloadTolls: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _settings.vehicleClass.description,
                        style: const TextStyle(
                            color: V6.textDim, fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _TollList(
                      route: route,
                      loading: loading,
                      breakdown: breakdown,
                      vehicleClass: _settings.vehicleClass,
                    ),
                    const Divider(height: 26, color: V6.border),
                    Row(
                      children: [
                        Expanded(
                          child: _CostBox(
                            title: 'Tol pergi-balik',
                            value: toll == null ? '—' : formatRm(toll * 2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CostBox(
                            title: 'Minyak sehala',
                            value: formatRm(fuel),
                            onTap: _editFuel,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CostBox(
                            key: const ValueKey('trip-total-one-way'),
                            title: 'Jumlah sehala',
                            value: toll == null ? '—' : formatRm(toll + fuel),
                            highlight: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: _editFuel,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.local_gas_station_rounded,
                                size: 18, color: V6.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Minyak: ${_settings.litresPer100Km.toStringAsFixed(1)} L/100km '
                                '× RM${_settings.fuelPriceRm.toStringAsFixed(2)}/L',
                                style: const TextStyle(
                                    color: V6.textDim, fontSize: 12.5),
                              ),
                            ),
                            const Text('Ubah',
                                style: TextStyle(
                                    color: V6.accent,
                                    fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                    ),
                    if (toll != null &&
                        toll >= TripCostSettings.balanceReminderRm) ...[
                      const SizedBox(height: 8),
                      Container(
                        key: const ValueKey('tng-balance-tip'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0x33F5A524),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: V6.warning),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.account_balance_wallet_outlined,
                                color: V6.warning),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Pastikan baki Touch \'n Go / RFID melebihi '
                                'RM${toll.ceil()} sebelum masuk lebuh raya '
                                '(RM${(toll * 2).ceil()} untuk pergi-balik).',
                                style: const TextStyle(
                                    color: V6.text, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Anggaran sahaja. Kadar tol daripada jadual awam LLM '
                      '(pihak ketiga); kadar rata MEX hanya Kelas 1. Kos '
                      'minyak bergantung pada cara pemanduan dan trafik.',
                      style: TextStyle(color: V6.textDim, fontSize: 11.5),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TollList extends StatelessWidget {
  const _TollList({
    required this.route,
    required this.loading,
    required this.breakdown,
    required this.vehicleClass,
  });

  final NavRoute route;
  final bool loading;
  final TollBreakdown? breakdown;
  final VehicleClass vehicleClass;

  @override
  Widget build(BuildContext context) {
    final data = breakdown;
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('Menyemak kadar tol…', style: TextStyle(color: V6.text)),
          ],
        ),
      );
    }
    if ((data != null && data.segments.isEmpty) ||
        (data == null && !route.hasToll)) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.check_circle_outline, color: V6.green),
        title: Text('Laluan bebas tol',
            style: TextStyle(color: V6.text, fontWeight: FontWeight.w800)),
        subtitle: Text('Tiada plaza tol dikesan di sepanjang laluan ini.',
            style: TextStyle(color: V6.textDim)),
      );
    }
    if (data == null) {
      final plazas = route.tollPlazas.whereType<String>().toList();
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.info_outline, color: V6.warning),
        title: Text(
          'Kadar ${vehicleClass.label} tidak tersedia',
          style: const TextStyle(color: V6.text, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          plazas.isEmpty
              ? 'Nama plaza tol tidak diberi oleh data laluan.'
              : 'Plaza: ${plazas.join(', ')}',
          style: const TextStyle(color: V6.textDim),
        ),
      );
    }
    return Column(
      children: [
        for (final (i, seg) in data.segments.indexed)
          ListTile(
            key: ValueKey('toll-segment-$i'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 15,
              backgroundColor: V6.cardHigh,
              child: Text('${i + 1}',
                  style: const TextStyle(
                      color: V6.accent, fontWeight: FontWeight.w800)),
            ),
            title: Text(
              seg.isClosedSystem
                  ? '${TollRates.displayName(seg.entry)} → '
                      '${TollRates.displayName(seg.exit!)}'
                  : 'Plaza Tol ${TollRates.displayName(seg.entry)}',
              style: const TextStyle(
                  color: V6.text, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              seg.isClosedSystem
                  ? 'Sistem tertutup • TnG / RFID'
                  : 'Kadar rata • TnG / RFID',
              style: const TextStyle(color: V6.textDim, fontSize: 12),
            ),
            trailing: Text(
              formatRm(seg.amountRm),
              style: const TextStyle(
                color: V6.text,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
      ],
    );
  }
}

class _CostBox extends StatelessWidget {
  const _CostBox({
    super.key,
    required this.title,
    required this.value,
    this.highlight = false,
    this.onTap,
  });

  final String title;
  final String value;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlight ? const Color(0xFF123B5C) : V6.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: highlight ? V6.accent : V6.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(color: V6.textDim, fontSize: 11.5)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    color: highlight ? V6.accent : V6.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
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
