import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'hybrid_routing_api.dart';
import 'instructions_ms.dart';
import 'models.dart';
import 'v6_ui.dart';

const Color kNavGreen = Color(0xFF0F7B5F);

/// Warna panel navigasi (gelap, seperti Sygic/Google Maps).
const Color kNavPanel = Color(0xF2192638);

/// Biru papan tanda lebuh raya.
const Color kSignBlue = Color(0xFF1558B0);

/// Biru terang untuk lorong yang patut dimasuki.
const Color kLaneActive = Color(0xFF4FC3F7);

/// Kad asas dengan bucu bulat, ikut tema siang/malam.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      shadowColor: const Color(0x380A2033),
      color: color ?? scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Butang bulat kecil di atas peta.
class MapRoundButton extends StatelessWidget {
  const MapRoundButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      shape: CircleBorder(
        side: BorderSide(color: active ? const Color(0xFF4AEEE8) : const Color(0xFF287FA5)),
      ),
      color: const Color(0xF20B3056),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        color: active ? const Color(0xFF6FF5EA) : const Color(0xFF8EE9FF),
        onPressed: onPressed,
      ),
    );
  }
}

/// Satu petak untuk setiap lorong, mengikut susunan kiri ke kanan.
class LaneStrip extends StatelessWidget {
  const LaneStrip({
    super.key,
    required this.lanes,
    required this.modifier,
    this.iconSize = 30,
  });

  final List<LaneInfo> lanes;
  final String modifier;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final hasPreferred = lanes.any((lane) => lane.valid && lane.active);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xF51C1828),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < lanes.length; i++)
            Expanded(
              child: _lane(lanes[i], i + 1, hasPreferred),
            ),
        ],
      ),
    );
  }

  Widget _lane(LaneInfo lane, int number, bool hasPreferred) {
    final preferred = lane.valid && (lane.active || !hasPreferred);
    final guidance = preferred
        ? 'disyorkan'
        : lane.valid
            ? 'boleh digunakan'
            : 'tidak sesuai';
    final directions = lane.indications.toSet();
    final recommended = lane.valid && directions.isNotEmpty
        ? laneDisplayIndication(lane, modifier)
        : null;
    return Semantics(
      label: 'Lorong $number: $guidance',
      child: Container(
        height: iconSize + 10,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        decoration: BoxDecoration(
          color: preferred ? const Color(0xFF5A4478) : Colors.transparent,
          border: Border.all(
              color: preferred ? const Color(0xFFE8CEFF) : Colors.white12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: directions.isEmpty
              ? Icon(Icons.remove, size: iconSize, color: Colors.white54)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final direction in directions)
                      Icon(
                        laneIcon(direction),
                        size: iconSize,
                        color: preferred
                            ? (direction == recommended
                                ? Colors.white
                                : const Color(0xFFB9D3FF))
                            : (lane.valid
                                ? Colors.white70
                                : Colors.white38),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Amaran insiden di hadapan.
class IncidentPill extends StatelessWidget {
  const IncidentPill({
    super.key,
    required this.incident,
    required this.distanceAhead,
  });

  final RouteIncident incident;
  final double distanceAhead;

  @override
  Widget build(BuildContext context) {
    final severe = incident.closed ||
        incident.type == 'accident' ||
        incident.type == 'road_closure';
    return Material(
      elevation: 6,
      color: severe ? const Color(0xFFD32F2F) : const Color(0xFFFFA000),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(incidentIcon(incident.type), color: Colors.white),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                '${incidentLabel(incident.type)} • ${formatDistance(distanceAhead)} di hadapan',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Status trafik: lancar / sesak (+X min).
class TrafficChip extends StatelessWidget {
  const TrafficChip({super.key, required this.delaySeconds});

  final double delaySeconds;

  @override
  Widget build(BuildContext context) {
    final mins = (delaySeconds / 60).round();
    final Color color;
    final String text;
    if (mins >= 10) {
      color = const Color(0xFFD32F2F);
      text = 'Trafik sesak (+$mins min)';
    } else if (mins >= 3) {
      color = const Color(0xFFF57C00);
      text = 'Trafik perlahan (+$mins min)';
    } else {
      color = const Color(0xFF2E7D32);
      text = 'Trafik lancar';
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.traffic, size: 18, color: color),
        const SizedBox(width: 4),
        Text(text,
            style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// Skrin "Pilihan Laluan": kad setiap laluan (Bertol / Tanpa Tol),
/// "Anggaran Perjalanan" bagi laluan dipilih dan butang "Guna Laluan Ini".
class RouteOptionsSheet extends StatefulWidget {
  const RouteOptionsSheet({
    super.key,
    required this.options,
    required this.selected,
    required this.quotes,
    this.destinationName,
    this.compareOsm,
    this.vehicleLabel = 'kereta',
    this.onShowCosts,
  });

  final List<NavRoute> options;
  final NavRoute? selected;
  final Map<NavRoute, Future<double?>> quotes;
  final String? destinationName;

  /// "kereta" atau "Kelas 2" dsb. untuk label anggaran tol.
  final String vehicleLabel;

  /// Buka "Pecahan Tol & Kos Trip". Pulangkan anggaran tol baharu (jika
  /// kelas kenderaan ditukar) bersama label kenderaan.
  final Future<(Map<NavRoute, Future<double?>>, String)?> Function(
      NavRoute route)? onShowCosts;

  /// Hanya dipanggil atas permintaan pengguna, bukan secara automatik.
  final Future<HybridRouteEstimate> Function()? compareOsm;

  @override
  State<RouteOptionsSheet> createState() => _RouteOptionsSheetState();
}

class _RouteOptionsSheetState extends State<RouteOptionsSheet> {
  late NavRoute? _picked = widget.selected ??
      (widget.options.isEmpty ? null : widget.options.first);
  int _routeFilter = 0; // 0: cadangan, 1: tanpa tol, 2: bertol
  Future<HybridRouteEstimate>? _osmResult;
  bool _osmRequested = false;
  late Map<NavRoute, Future<double?>> _quotes = widget.quotes;
  late String _vehicleLabel = widget.vehicleLabel;

  /// Laluan bertol dengan anggaran tol termurah (diketahui).
  NavRoute? _cheapestToll;

  @override
  void initState() {
    super.initState();
    _findCheapest();
  }

  Future<void> _findCheapest() async {
    final quotes = _quotes;
    final tolled = widget.options.where((r) => !_free(r)).toList();
    if (tolled.length < 2) {
      if (_cheapestToll != null) setState(() => _cheapestToll = null);
      return;
    }
    NavRoute? best;
    double? bestAmount;
    for (final r in tolled) {
      double? amount;
      try {
        amount = await quotes[r];
      } catch (_) {
        amount = null;
      }
      if (amount == null) continue;
      if (bestAmount == null || amount < bestAmount) {
        best = r;
        bestAmount = amount;
      }
    }
    if (!mounted || !identical(quotes, _quotes)) return;
    setState(() => _cheapestToll = best);
  }

  Future<void> _showCosts(NavRoute route) async {
    final callback = widget.onShowCosts;
    if (callback == null) return;
    final result = await callback(route);
    if (!mounted || result == null) return;
    setState(() {
      _quotes = result.$1;
      _vehicleLabel = result.$2;
    });
    unawaited(_findCheapest());
  }

  void _compareOsmOnce() {
    if (_osmRequested || widget.compareOsm == null) return;
    setState(() {
      _osmRequested = true;
      _osmResult = widget.compareOsm!();
    });
  }

  static bool _free(NavRoute r) => r.avoidTolls || !r.hasToll;

  bool _visible(NavRoute route) => _routeFilter == 0 ||
      (_routeFilter == 1 ? _free(route) : !_free(route));

  void _setFilter(int value) {
    setState(() {
      _routeFilter = value;
      final visible = widget.options.where(_visible).toList();
      if (!visible.contains(_picked)) {
        _picked = visible.isEmpty ? null : visible.first;
      }
    });
  }

  String _title(int index, NavRoute r) {
    final sameKind = widget.options.where((o) => _free(o) == _free(r)).length;
    final base = _free(r) ? 'Laluan Tanpa Tol' : 'Laluan Bertol';
    return sameKind > 1 ? '$base ${index + 1}' : base;
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final fastest = options.isEmpty
        ? null
        : options.reduce((a, b) => a.duration <= b.duration ? a : b);
    final picked = _picked;

    // Perbandingan masa bertol vs tanpa tol (seperti "42 min / 1 j 12 min").
    NavRoute? bestToll;
    NavRoute? bestFree;
    for (final r in options) {
      if (_free(r)) {
        if (bestFree == null || r.duration < bestFree.duration) bestFree = r;
      } else {
        if (bestToll == null || r.duration < bestToll.duration) bestToll = r;
      }
    }

    final shortest = options.isEmpty
        ? null
        : options.reduce((a, b) => a.distance <= b.distance ? a : b);
    final anyFree = options.any(_free);
    final anyToll = options.any((o) => !_free(o));

    Widget card(int index, NavRoute r) {
      final selected = r == picked;
      final faster = r == fastest && options.length > 1;
      final badges = <(String, Color)>[
        if (faster) ('Paling Pantas', const Color(0xFF14E6F2)),
        if (r == shortest && r != fastest && options.length > 1)
          ('Paling Dekat', const Color(0xFF8AB4FF)),
        if (_free(r) && anyToll) ('Bebas Tol', const Color(0xFF3DDC84)),
        if (r == _cheapestToll) ('Tol Termurah', const Color(0xFFFFC83D)),
      ];
      return Padding(
        key: ValueKey('route-option-$index'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: selected ? const Color(0xFF123B5C) : V6.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? V6.accent : V6.border,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _picked = r),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  Icon(_free(r) ? Icons.alt_route_rounded : Icons.add_road,
                      color: Colors.white, size: 34),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _title(index, r),
                          style: const TextStyle(
                            color: V6.text,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        if (badges.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final (label, color) in badges)
                                  RouteBadge(label: label, color: color),
                              ],
                            ),
                          ),
                        Text(
                          '${formatDuration(r.duration)} • '
                          '${formatDistance(r.distance)}'
                          '${faster ? ' • Lebih pantas' : ''}',
                          style: const TextStyle(color: V6.textDim),
                        ),
                        DefaultTextStyle.merge(
                          style: const TextStyle(
                              color: V6.textDim, fontSize: 12.5),
                          child: TollLabel(
                              route: r,
                              quote: _quotes[r],
                              vehicleLabel: _vehicleLabel),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked,
                    color: selected ? V6.accent : V6.textDim,
                    size: 28,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget row(IconData icon, String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: V6.text, size: 26),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            color: V6.text, fontWeight: FontWeight.w800)),
                    DefaultTextStyle.merge(
                      style: const TextStyle(color: V6.textDim, fontSize: 14),
                      child: value,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    final summary = picked == null
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            decoration: BoxDecoration(
              color: V6.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: V6.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Anggaran Perjalanan',
                    style: TextStyle(
                        color: V6.text,
                        fontWeight: FontWeight.w900,
                        fontSize: 18)),
                const Divider(color: V6.border),
                row(
                  Icons.schedule_rounded,
                  'Masa',
                  Text(bestToll != null && bestFree != null
                      ? '${formatDuration(bestToll.duration)} (bertol) / '
                          '${formatDuration(bestFree.duration)} (tanpa tol)'
                      : formatDuration(picked.duration)),
                ),
                row(
                  Icons.place_rounded,
                  'Jarak',
                  Text(bestToll != null && bestFree != null
                      ? '${formatDistance(bestToll.distance)} / '
                          '${formatDistance(bestFree.distance)}'
                      : formatDistance(picked.distance)),
                ),
                row(
                  Icons.toll_rounded,
                  'Anggaran Caj Tol',
                  _TollAmount(route: picked, quote: _quotes[picked]),
                ),
                if (widget.onShowCosts != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('open-trip-costs'),
                      onPressed: () => _showCosts(picked),
                      icon: const Icon(Icons.receipt_long_rounded,
                          color: V6.accent),
                      label: const Text(
                        'Pecahan tol, kelas kenderaan & kos minyak',
                        style: TextStyle(
                            color: V6.accent, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
              ],
            ),
          );

    return Theme(
      data: Theme.of(context).copyWith(
        textTheme: Theme.of(context).textTheme.apply(bodyColor: V6.text),
      ),
      child: ColoredBox(
        color: V6.bg,
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Kembali ke carian',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back, color: V6.text),
                    ),
                    const Expanded(
                      child: Text('Pilihan Laluan',
                          style: TextStyle(
                            color: V6.text,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          )),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Scrollbar(
                  child: ListView(
                    primary: true,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    children: [
                      if (widget.destinationName != null) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: V6.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: V6.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Dari • Lokasi semasa',
                                  style: TextStyle(color: V6.textDim, fontSize: 12)),
                              const SizedBox(height: 5),
                              Text(
                                'Ke • ${widget.destinationName}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: V6.text,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final (i, label) in const [
                            'Cadangan', 'Tanpa Tol', 'Bertol'
                          ].indexed)
                            ChoiceChip(
                              label: Text(label),
                              selected: _routeFilter == i,
                              selectedColor: V6.accent,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _routeFilter == i
                                    ? V6.bg : V6.text,
                              ),
                              onSelected: (_) => _setFilter(i),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (!options.any(_visible))
                        const Padding(
                          padding: EdgeInsets.only(bottom: 18),
                          child: Text(
                            'Tiada pilihan laluan bagi penapis ini.',
                            style: TextStyle(color: V6.textDim),
                          ),
                        ),
                      if (anyToll && !anyFree)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                              'Tiada laluan bebas tol ditemui untuk destinasi ini.',
                              style: TextStyle(color: V6.textDim)),
                        ),
                      if (options.length == 1)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                              'Hanya satu laluan ditemukan untuk destinasi ini.',
                              style: TextStyle(color: V6.textDim)),
                        ),
                      for (final (index, route) in options.indexed)
                        if (_visible(route)) card(index, route),
                      const SizedBox(height: 6),
                      summary,
                      if (widget.compareOsm != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0C314A),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: V6.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('Hybrid Engine V8 • Beta',
                                  style: TextStyle(
                                    color: V6.accent,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  )),
                              const SizedBox(height: 7),
                              const Text(
                                'Bandingkan jarak dan masa anggaran OSM/OSRM. '
                                'Tiada data trafik langsung, tol atau panduan '
                                'lorong. Laluan Mapbox kekal digunakan untuk navigasi.',
                                style: TextStyle(
                                  color: V6.textDim,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 9),
                              if (!_osmRequested)
                                OutlinedButton.icon(
                                  key: const ValueKey('compare-osm-v8'),
                                  onPressed: _compareOsmOnce,
                                  icon: const Icon(Icons.alt_route_rounded),
                                  label: const Text('Bandingkan dengan OSM'),
                                )
                              else
                                FutureBuilder<HybridRouteEstimate>(
                                  future: _osmResult,
                                  builder: (ctx, snapshot) {
                                    if (snapshot.connectionState !=
                                        ConnectionState.done) {
                                      return const Row(
                                        children: [
                                          SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          ),
                                          SizedBox(width: 12),
                                          Expanded(child: Text(
                                            'Mendapatkan anggaran OSM...',
                                            style: TextStyle(color: V6.text),
                                          )),
                                        ],
                                      );
                                    }
                                    if (snapshot.hasError ||
                                        !snapshot.hasData) {
                                      return const Text(
                                        'Anggaran OSM tidak tersedia. '
                                        'Gunakan laluan Mapbox seperti biasa.',
                                        style: TextStyle(color: V6.textDim),
                                      );
                                    }
                                    final result = snapshot.data!;
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${formatDuration(result.durationSeconds)}'
                                          ' • ${formatDistance(result.distanceMeters)}',
                                          key: const ValueKey('osm-estimate-v8'),
                                          style: const TextStyle(
                                            color: V6.text,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 20,
                                          ),
                                        ),
                                        const Text(
                                          'Anggaran OSM tanpa trafik langsung; '
                                          'status tol tidak diketahui. '
                                          'Bukan laluan navigasi yang dipilih.',
                                          style: TextStyle(
                                            color: V6.textDim,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: V6PrimaryButton(
                  label: 'Guna Laluan Ini',
                  onPressed: picked == null
                      ? null
                      : () => Navigator.pop(context, picked),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Caj tol bagi laluan dipilih: "RM 5.20" + nama plaza.
class _TollAmount extends StatelessWidget {
  const _TollAmount({required this.route, this.quote});

  final NavRoute route;
  final Future<double?>? quote;

  @override
  Widget build(BuildContext context) {
    if (route.avoidTolls && !route.hasToll) {
      return const Text('RM 0.00 (tanpa tol)');
    }
    if (!route.hasToll) return const Text('Tiada tol dikesan');
    final plazas = route.tollPlazas.whereType<String>().toList();
    return FutureBuilder<double?>(
      future: quote,
      builder: (context, snapshot) {
        final amount = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (amount != null)
              Text('RM ${amount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: Color(0xFFFFC83D),
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ))
            else
              Text(snapshot.connectionState == ConnectionState.waiting
                  ? 'Menyemak…'
                  : 'Caj tidak tersedia'),
            if (plazas.isNotEmpty) Text('(${plazas.join(', ')})'),
          ],
        );
      },
    );
  }
}

/// Lencana kecil pada kad laluan: "Paling Pantas", "Bebas Tol", dll.
class RouteBadge extends StatelessWidget {
  const RouteBadge({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.85)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class TollLabel extends StatelessWidget {
  const TollLabel({
    super.key,
    required this.route,
    this.quote,
    this.vehicleLabel = 'kereta',
  });

  final NavRoute route;
  final Future<double?>? quote;
  final String vehicleLabel;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<double?>(
      future: quote,
      builder: (context, snapshot) {
        final amount = route.avoidTolls && !route.hasToll ? 0.0 : snapshot.data;
        final String label;
        if (amount != null) {
          label = amount == 0
              ? 'Tanpa tol • RM 0.00'
              : 'Anggaran tol $vehicleLabel • RM ${amount.toStringAsFixed(2)}';
        } else if (snapshot.connectionState == ConnectionState.waiting) {
          label = 'Menyemak anggaran tol…';
        } else {
          label = route.hasToll
              ? 'Bertol • Caj tidak tersedia'
              : 'Tiada tol dikesan';
        }
        return Text(label);
      },
    );
  }
}

class RoutePreviewCard extends StatelessWidget {
  const RoutePreviewCard({
    super.key,
    required this.route,
    required this.destinationName,
    required this.remainingDuration,
    required this.remainingDistance,
    required this.onStart,
    required this.onCancel,
    required this.onFuel,
    this.stopName,
    this.onRemoveStop,
    this.loading = false,
    this.tollQuote,
    this.onChooseRoute,
    this.onTollTap,
    this.vehicleLabel = 'kereta',
  });

  final NavRoute route;
  final String destinationName;
  final String? stopName;
  final double remainingDuration;
  final double remainingDistance;
  final VoidCallback? onStart;
  final VoidCallback onCancel;
  final VoidCallback onFuel;
  final VoidCallback? onRemoveStop;
  final bool loading;
  final Future<double?>? tollQuote;
  final VoidCallback? onChooseRoute;

  /// Buka pecahan tol & kos trip.
  final VoidCallback? onTollTap;
  final String vehicleLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final eta = DateTime.now().add(Duration(seconds: remainingDuration.round()));
    final types = <String>{for (final i in route.incidents) i.type}.toList();

    return PanelCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SizedBox.square(
                  dimension: 32,
                  child: Icon(Icons.place, color: scheme.onPrimaryContainer, size: 19),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  destinationName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (loading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          if (stopName != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const Icon(Icons.local_gas_station,
                      size: 18, color: Color(0xFFF57C00)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Singgah: $stopName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (onRemoveStop != null)
                    InkWell(
                      onTap: onRemoveStop,
                      child: Icon(Icons.close,
                          size: 18, color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                formatDuration(remainingDuration),
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${formatDistance(remainingDistance)} • Tiba ${formatClock(eta)}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Icon(Icons.toll, color: scheme.primary, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: InkWell(
                  onTap: onTollTap,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Flexible(
                          child: TollLabel(
                            route: route,
                            quote: tollQuote,
                            vehicleLabel: vehicleLabel,
                          ),
                        ),
                        if (onTollTap != null)
                          Icon(Icons.chevron_right,
                              size: 18, color: scheme.primary),
                      ],
                    ),
                  ),
                ),
              ),
              if (onChooseRoute != null)
                TextButton.icon(
                  onPressed: onChooseRoute,
                  icon: const Icon(Icons.alt_route, size: 18),
                  label: const Text('Laluan'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (route.durationTypical != null)
            TrafficChip(delaySeconds: route.trafficDelay),
          if (types.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in types.take(3))
                    Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(incidentIcon(t),
                          size: 16, color: const Color(0xFFF57C00)),
                      label: Text(incidentLabel(t)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: onStart,
                  icon: const Icon(Icons.navigation),
                  label: const Text('Mula',
                      style: TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Stesen minyak di laluan',
                onPressed: onFuel,
                icon: const Icon(Icons.local_gas_station),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: 'Batal',
                onPressed: onCancel,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Papan arahan V8.1 biru-turquoise premium dengan panduan lorong.
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({
    super.key,
    required this.step,
    required this.distance,
    this.next,
    this.compact = false,
  });

  final NavStep step;
  final double distance;

  /// Gerakan seterusnya — hanya diberi jika ia sangat dekat.
  final NavStep? next;

  /// Saiz kecil (landscape).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final showLanes = step.lanes.any((lane) => lane.valid) && distance < 1800;
    final hasSignText = step.destinations.isNotEmpty;
    final route = signRoute(step) ?? routeRef(step);
    final nextStep = next;

    final night = Theme.of(context).brightness == Brightness.dark;
    // Warna papan tanda JKR: hijau untuk lebuh raya, biru untuk jalan
    // persekutuan/negeri. Lebih gelap sedikit pada waktu malam.
    final expressway = isExpresswayStep(step);
    final signColors = expressway
        ? (night
            ? const [Color(0xFF00582F), Color(0xFF004425)]
            : const [Color(0xFF00753F), Color(0xFF005C32)])
        : (night
            ? const [Color(0xFF0B3F86), Color(0xFF08306A)]
            : const [Color(0xFF1257B8), Color(0xFF0D47A1)]);
    const accent = Colors.white;
    final card = Material(
      color: Colors.transparent,
      elevation: 7,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(compact ? 16 : 22),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        key: ValueKey(expressway ? 'sign-expressway' : 'sign-federal'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: signColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
              color: accent.withValues(alpha: 0.75), width: 1.5),
          borderRadius: BorderRadius.circular(compact ? 16 : 22),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 10 : 14, compact ? 10 : 14,
                  compact ? 10 : 14, compact ? 8 : 12),
              child: Row(
                children: [
                  Icon(iconFor(step),
                      color: accent, size: compact ? 37 : 51),
                  SizedBox(width: compact ? 8 : 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatDistance(distance),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 24 : 34,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                          ),
                        ),
                        if (step.exitNumber != null || route != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3, bottom: 2),
                            child: Wrap(
                              spacing: 6,
                              children: [
                                if (step.exitNumber != null)
                                  _Badge(
                                    text: 'EXIT ${step.exitNumber}',
                                    color: const Color(0xFFFFD500),
                                    textColor: Colors.black,
                                  ),
                                if (route != null)
                                  _Badge(
                                      text: route,
                                      color: Colors.white,
                                      textColor: signColors.last),
                              ],
                            ),
                          ),
                        Text(
                          signTitle(step),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 15 : 19,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        if (hasSignText)
                          Text(
                            instructionFor(step),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: compact ? 11 : 13,
                            ),
                          ),
                        if (step.trafficSignal && distance < 350)
                          const Padding(
                            padding: EdgeInsets.only(top: 3),
                            child: Row(
                              children: [
                                Icon(Icons.traffic,
                                    size: 15, color: Color(0xFFFFE08A)),
                                SizedBox(width: 5),
                                Expanded(
                                  child: Text('Lampu isyarat',
                                      style: TextStyle(color: Colors.white)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (nextStep != null)
              Container(
                color: Colors.black26,
                padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 14, vertical: 6),
                child: Row(
                  children: [
                    const Text('Kemudian',
                        style: TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(width: 6),
                    Icon(iconFor(nextStep), color: Colors.white, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        instructionFor(nextStep),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    if (!showLanes) return card;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        const SizedBox(height: 6),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (step.lanes.length * (compact ? 42.0 : 56.0)) + 16,
            ),
            child: LaneStrip(
              lanes: step.lanes,
              modifier: step.modifier,
              iconSize: compact ? 22 : 30,
            ),
          ),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.color,
    this.textColor = Colors.white,
  });

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white, width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Had laju (bulatan merah) di atas laju semasa (bulatan gelap).
class SpeedBadge extends StatelessWidget {
  const SpeedBadge({super.key, required this.speedKmh, this.limitKmh});

  final double speedKmh;
  final double? limitKmh;

  @override
  Widget build(BuildContext context) {
    final limit = limitKmh;
    final over = limit != null && speedKmh > limit + 5;
    final night = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (limit != null)
          Container(
            width: 54,
            height: 54,
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFD32F2F), width: 6),
              boxShadow: const [
                BoxShadow(blurRadius: 6, color: Colors.black38),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              limit.round().toString(),
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w900,
                fontSize: 19,
              ),
            ),
          ),
        Material(
          elevation: 6,
          shape: CircleBorder(
            side: BorderSide(
                color: over
                    ? const Color(0xFFFF8A80)
                    : night ? const Color(0xFFC2A5FF) : const Color(0xFF70D7B7)),
          ),
          color: over
              ? const Color(0xFFD32F2F)
              : night ? const Color(0xF5271B40) : const Color(0xF51C3434),
          child: SizedBox(
            width: 66,
            height: 66,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  speedKmh.round().toString(),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
                const Text(
                  'km/j',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Nama jalan semasa (di bawah, tengah).
class RoadNamePill extends StatelessWidget {
  const RoadNamePill({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xF2082B52),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF268AB9)),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Bar bawah semasa navigasi: menu · "28 min • 24 km" / "Tiba: 10:52" ·
/// gambaran laluan.
class TripBar extends StatelessWidget {
  const TripBar({
    super.key,
    required this.remainingDuration,
    required this.remainingDistance,
    required this.onMenu,
    required this.onOverview,
    this.trafficDelay = 0,
    this.compact = false,
  });

  final double remainingDuration;
  final double remainingDistance;
  final double trafficDelay;
  final VoidCallback onMenu;
  final VoidCallback onOverview;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final eta =
        DateTime.now().add(Duration(seconds: remainingDuration.round()));
    final delayMin = (trafficDelay / 60).round();
    final night = Theme.of(context).brightness == Brightness.dark;
    final timeColor = delayMin >= 10
        ? const Color(0xFFFF6B6B)
        : delayMin >= 3
            ? const Color(0xFFFFB74D)
            : night ? const Color(0xFFE8CEFF) : const Color(0xFF9FF2D7);

    Widget round(IconData icon, String tip, VoidCallback onTap) => Material(
          color: night ? const Color(0xFF3B2B57) : const Color(0xFF294645),
          shape: const CircleBorder(side: BorderSide(color: Colors.white24)),
          child: IconButton(
            tooltip: tip,
            onPressed: onTap,
            icon: Icon(icon, color: Colors.white),
          ),
        );

    return Material(
      elevation: 10,
      color: night ? const Color(0xF523183B) : const Color(0xF5192D30),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 18 : 24),
        side: const BorderSide(color: Colors.white30),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12, vertical: compact ? 6 : 10),
        child: Row(
          children: [
            round(Icons.menu_rounded, 'Menu navigasi', onMenu),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: formatDuration(remainingDuration),
                          style: TextStyle(color: timeColor),
                        ),
                        const TextSpan(
                          text: '  •  ',
                          style: TextStyle(color: Colors.white54),
                        ),
                        TextSpan(text: formatDistance(remainingDistance)),
                      ]),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 19 : 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    'Tiba: ${formatClock(eta)}',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: compact ? 12 : 14,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            round(Icons.alt_route_rounded, 'Gambaran laluan', onOverview),
          ],
        ),
      ),
    );
  }
}

/// Kotak amaran merah/oren di atas bar bawah (contoh "Berisiko banjir").
class AlertBanner extends StatelessWidget {
  const AlertBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.onClose,
    this.severe = true,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onClose;
  final bool severe;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: severe ? const Color(0xF2B3261E) : const Color(0xF2B26A00),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: severe ? const Color(0xFFFF8A80) : const Color(0xFFFFD180),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFFFFE08A), size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                    ),
                  ),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Tutup amaran',
              onPressed: onClose,
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
