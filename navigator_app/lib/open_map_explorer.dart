import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:geolocator/geolocator.dart' as geo;

import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:material_ui/material_ui.dart';

import 'hybrid_routing_api.dart';
import 'hybrid_sources.dart';
import 'models.dart';
import 'overture_places.dart';

/// Paparan peta alternatif sebenar: MapLibre Native + OpenFreeMap + OSM.
///
/// Routing Mapbox tidak dilukis pada MapLibre kerana sekatan lesen data.
/// Pengguna boleh meminta geometri OSRM secara berasingan. Navigasi suara,
/// trafik dan tol masih menggunakan peta Mapbox sedia ada.
class OpenMapExplorer extends StatefulWidget {
  const OpenMapExplorer({
    super.key,
    required this.initialLocation,
    this.destination,
    this.via,
    this.hasLiveLocation = true,
  });

  final LatLng initialLocation;
  final PlaceResult? destination;
  final LatLng? via;
  /// False if caller only supplied a default map center without a GPS fix.
  final bool hasLiveLocation;

  @override
  State<OpenMapExplorer> createState() => _OpenMapExplorerState();
}

class _OpenMapExplorerState extends State<OpenMapExplorer> {
  ml.MapLibreMapController? _controller;
  ml.Symbol? _locationArrow;
  bool _installingLocationArrow = false;
  geo.Position? _lastPosition;
  StreamSubscription<geo.Position>? _locationSubscription;
  bool _locationPermissionGranted = false;
  bool _styleLoaded = false;
  bool _night = true;
  bool _loading = false;
  bool _hasOsmRoute = false;
  String? _error;
  List<LatLng>? _route;
  final _osrm = const HybridRoutingApi();
  final _valhalla = const ValhallaEstimateApi();
  TomTomTrafficApi _tomtom = const TomTomTrafficApi();
  HybridRouteEstimate? _valhallaEstimate;
  int? _tomtomCount;
  int? _overtureCount;
  final _overture = const OverturePlaces();

  static const _lightStyle = 'https://tiles.openfreemap.org/styles/liberty';
  static const _darkStyle = 'https://tiles.openfreemap.org/styles/dark';

  ml.LatLng _point(LatLng p) => ml.LatLng(p.lat, p.lng);

  // A proper direction arrow replaces the native blue location circle.
  // PNG is rasterized locally; no third-party icon assets or fake GPS points.
  Future<Uint8List> _arrowPng() async {
    const dimension = 96.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final center = ui.Offset(dimension / 2, dimension / 2);
    canvas.drawCircle(
      center, 37,
      ui.Paint()..color = const ui.Color(0x4400C7FF),
    );
    final path = ui.Path()
      ..moveTo(48, 7)
      ..lineTo(75, 82)
      ..lineTo(48, 67)
      ..lineTo(21, 82)
      ..close();
    canvas.drawShadow(path, const ui.Color(0xFF00315A), 7, false);
    canvas.drawPath(path,
      ui.Paint()
        ..color = const ui.Color(0xFFF3FCFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = ui.StrokeJoin.round,
    );
    canvas.drawPath(path,
      ui.Paint()..color = const ui.Color(0xFF11BFF1),
    );
    final image = await recorder.endRecording().toImage(96, 96);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG arrow unavailable');
      return bytes.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  double _bearingDegrees() {
    final p = _lastPosition;
    if (p == null || !p.heading.isFinite || p.heading < 0 ||
        p.heading >= 360 || p.speed < 0.8) {
      // When stationary, don't pretend the heading is known.
      return 0;
    }
    return p.heading;
  }

  Future<void> _installLocationArrow() async {
    final controller = _controller;
    if (!widget.hasLiveLocation || !_locationPermissionGranted ||
        controller == null || !_styleLoaded || _installingLocationArrow ||
        _locationArrow != null) return;
    _installingLocationArrow = true;
    try {
      await controller.addImage(
        'navigator-direction-arrow',
        await _arrowPng(),
        false,
        2.0,
      );
      final position = _lastPosition;
      final location = position == null
          ? widget.initialLocation
          : LatLng(position.latitude, position.longitude);
      _locationArrow = await controller.addSymbol(ml.SymbolOptions(
        geometry: _point(location),
        iconImage: 'navigator-direction-arrow',
        iconSize: 1.05,
        iconRotate: _bearingDegrees(),
      ));
    } catch (_) {
      // Keep the map operational even if the native symbol layer fails.
    } finally {
      _installingLocationArrow = false;
    }
  }

  Future<void> _onGpsUpdate(geo.Position position) async {
    if (!position.latitude.isFinite || !position.longitude.isFinite ||
        position.accuracy > 80 || position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) return;
    _lastPosition = position;
    final controller = _controller;
    final symbol = _locationArrow;
    if (controller == null || symbol == null || !_styleLoaded) return;
    try {
      await controller.updateSymbol(symbol, ml.SymbolOptions(
        geometry: ml.LatLng(position.latitude, position.longitude),
        iconRotate: _bearingDegrees(),
      ));
    } catch (_) {}
  }

  Future<void> _startLocationUpdates() async {
    if (!widget.hasLiveLocation) return;
    try {
      final permission = await geo.Geolocator.checkPermission();
      if (permission != geo.LocationPermission.always &&
          permission != geo.LocationPermission.whileInUse) {
        return;
      }
      _locationPermissionGranted = true;
      if (_styleLoaded) await _installLocationArrow();
      _locationSubscription = geo.Geolocator.getPositionStream(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((p) { unawaited(_onGpsUpdate(p)); },
        onError: (Object _) {});
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    unawaited(_startLocationUpdates());
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    super.dispose();
  }

  /// Bangunan OSM 3D lembut, hanya jika tileset OpenFreeMap mempunyai
  /// lapisan buildings dan ketinggian yang direkodkan. Tidak mencipta
  /// ketinggian rekaan bagi bangunan tanpa maklumat.
  Future<void> _applyOptionalBuildings() async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    try {
      await controller.addFillExtrusionLayer(
        'openmaptiles',
        'navigator-soft-buildings',
        const ml.FillExtrusionLayerProperties(
          fillExtrusionColor: '#284C67',
          fillExtrusionOpacity: 0.48,
          fillExtrusionBase: [
            'coalesce',
            ['to-number', ['get', 'render_min_height']],
            0,
          ],
          fillExtrusionHeight: [
            'coalesce',
            ['to-number', ['get', 'render_height']],
            0,
          ],
        ),
        sourceLayer: 'building',
        minzoom: 15,
      );
    } catch (_) {
      // Skema style berbeza atau native MapLibre tidak menyokong lapisan.
      // Peta 2D akan terus berfungsi tanpa 3D.
    }
  }

  Future<void> _drawRoute() async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    try {
      await controller.clearLines();
      final route = _route;
      if (route == null || route.length < 2) return;
      final pts = route.map(_point).toList(growable: false);
      // Garisan dari OSRM/OSM sahaja; tiada geometri Mapbox digunakan.
      await controller.addLines([
        ml.LineOptions(
          geometry: pts,
          lineColor: '#0A315B',
          lineWidth: 15,
          lineOpacity: 0.96,
        ),
        ml.LineOptions(
          geometry: pts,
          lineColor: '#18D9FA',
          lineWidth: 9,
          lineOpacity: 0.94,
        ),
        ml.LineOptions(
          geometry: pts,
          lineColor: '#B2FCFF',
          lineWidth: 3,
          lineOpacity: 0.9,
        ),
      ]);
      await _fitPoints(route);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal melukis laluan pada peta OSM.');
      }
    }
  }

  Future<void> _fitPoints(List<LatLng> coords) async {
    final controller = _controller;
    if (controller == null || coords.isEmpty) return;
    var minLat = coords.first.lat;
    var maxLat = minLat;
    var minLng = coords.first.lng;
    var maxLng = minLng;
    for (final p in coords) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }
    try {
      await controller.animateCamera(
        ml.CameraUpdate.newLatLngBounds(
          ml.LatLngBounds(
            southwest: ml.LatLng(minLat, minLng),
            northeast: ml.LatLng(maxLat, maxLng),
          ),
          left: 45,
          right: 45,
          top: 160,
          bottom: 170,
        ),
        duration: const Duration(milliseconds: 700),
      );
    } catch (_) {}
  }

  Future<void> _loadOsmRoute() async {
    if (_loading || widget.destination == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final points = [
        widget.initialLocation,
        if (widget.via != null) widget.via!,
        widget.destination!.location,
      ];
      final coords = await _osrm.routeGeometry(points);
      if (!mounted) return;
      setState(() {
        _hasOsmRoute = true;
        _route = coords;
      });
      await _drawRoute();
    } on HybridRoutingException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal mendapatkan laluan OSM.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadOverture() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; });
    try {
      final places = await _overture.load();
      final controller = _controller;
      if (controller == null || !_styleLoaded) {
        throw const FormatException('Peta belum sedia.');
      }
      await controller.clearCircles();
      final center = _lastPosition == null
          ? widget.initialLocation
          : LatLng(_lastPosition!.latitude, _lastPosition!.longitude);
      // Don't paint thousands of POIs across Malaysia in one screen.
      final nearby = places.where((p) =>
          (p.location.lat - center.lat).abs() < 0.20 &&
          (p.location.lng - center.lng).abs() < 0.20
        ).take(350).toList(growable: false);
      if (nearby.isNotEmpty) {
        await controller.addCircles([
          for (final place in nearby)
            ml.CircleOptions(
              geometry: _point(place.location),
              circleRadius: 4.5,
              circleColor: '#FFD36B',
              circleStrokeColor: '#082845',
              circleStrokeWidth: 1.5,
            ),
        ]);
      }
      if (mounted) setState(() => _overtureCount = nearby.length);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
          'Data Overture belum tersedia. Import GeoJSON Malaysia dahulu.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadValhalla() async {
    if (_loading || widget.destination == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final estimate = await _valhalla.compare([
        widget.initialLocation,
        if (widget.via != null) widget.via!,
        widget.destination!.location,
      ]);
      if (mounted) setState(() => _valhallaEstimate = estimate);
    } on HybridRoutingException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setTomTomKey() async {
    final controller = TextEditingController();
    final newKey = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sambungkan TomTom Traffic'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Masukkan API key TomTom milik anda. Kunci hanya digunakan '
              'untuk sesi ini, tidak disimpan pada peranti atau GitHub.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'TomTom API key',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Sambung'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || newKey == null || newKey.trim().isEmpty) return;
    setState(() {
      _tomtom = TomTomTrafficApi(runtimeKey: newKey.trim());
      _tomtomCount = null;
      _error = null;
    });
  }

  Future<void> _loadTomTom() async {
    if (_loading || !_tomtom.configured) return;
    setState(() { _loading = true; _error = null; });
    try {
      final count = await _tomtom.incidentCount(widget.initialLocation);
      if (mounted) setState(() => _tomtomCount = count);
    } on HybridRoutingException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggleStyle() {
    setState(() {
      _night = !_night;
      _styleLoaded = false;
      _locationArrow = null;
    });
    // Tukar styleString mencetuskan pemuatan semula native style.
    // MapLibre style loaded callback akan melukis semula laluan OSM.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ml.MapLibreMap(
              key: ValueKey(_night ? 'openfree-dark' : 'openfree-liberty'),
              styleString: _night ? _darkStyle : _lightStyle,
              initialCameraPosition: ml.CameraPosition(
                target: _point(widget.initialLocation),
                zoom: 14.8,
                tilt: 45,
              ),
              compassEnabled: false,
              myLocationEnabled: false,
              symbolPlacementTransitionsEnabled: false,
              trackCameraPosition: true,
              onMapCreated: (c) => _controller = c,
              onStyleLoadedCallback: () {
                _styleLoaded = true;
                _locationArrow = null;
                unawaited(() async {
                  await _applyOptionalBuildings();
                  await _drawRoute();
                  await _installLocationArrow();
                }());
              },
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xF2082449),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF36B6D5)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 8),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Kembali',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 4),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('My Malaysia Navigator',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  )),
                              Text('OpenFreeMap • OpenStreetMap • V9',
                                  style: TextStyle(
                                      color: Color(0xFF9DE6F2),
                                      fontSize: 11)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tukar tema peta',
                          onPressed: _toggleStyle,
                          icon: Icon(_night
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                              color: const Color(0xFF80ECF5)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.48,
                ),
                child: SingleChildScrollView(
                  child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xF4092548),
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: const Color(0xFF2EC7DA)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.destination != null)
                        Text(
                          widget.destination!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      const SizedBox(height: 6),
                      const Text(
                        'Peta terbuka • Tidak memaparkan trafik langsung '
                        'atau caj tol. Navigasi aktif menggunakan Mapbox.',
                        style: TextStyle(
                            color: Color(0xFFC9E7F1), fontSize: 12),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(_error!,
                            style: const TextStyle(
                                color: Color(0xFFFFB6B6))),
                      ],
                      const SizedBox(height: 9),
                      if (widget.destination != null)
                        FilledButton.icon(
                          key: const ValueKey('osm-map-route'),
                          onPressed: _loading ? null : _loadOsmRoute,
                          icon: _loading
                              ? const SizedBox.square(
                                  dimension: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ))
                              : const Icon(Icons.alt_route_rounded),
                          label: Text(_hasOsmRoute
                              ? 'Kemas kini laluan OSM'
                              : 'Paparkan laluan OSM'),
                        )
                      else
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE4F8FF),
                            side: const BorderSide(color: Color(0xFF52B5D4)),
                          ),
                          onPressed: () async {
                            await _controller?.animateCamera(
                              ml.CameraUpdate.newLatLngZoom(
                                  _point(widget.initialLocation), 15),
                            );
                          },
                          icon: const Icon(Icons.my_location),
                          label: const Text('Lokasi semasa'),
                        ),
                      if (widget.destination != null) ...[
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE4F8FF),
                            side: const BorderSide(color: Color(0xFF52B5D4)),
                          ),
                          onPressed: _loading ? null : _loadValhalla,
                          icon: const Icon(Icons.route_rounded),
                          label: const Text('Bandingkan ETA Valhalla'),
                        ),
                      ],
                      if (_valhallaEstimate != null)
                        Text(
                          'Valhalla: ${(_valhallaEstimate!.distanceMeters / 1000).toStringAsFixed(1)} km'
                          ' • ${(_valhallaEstimate!.durationSeconds / 60).round()} min'
                          ' (tanpa trafik langsung / tol)',
                          style: const TextStyle(
                            color: Color(0xFF9BFFF0),
                            fontSize: 12,
                          ),
                        ),
                      const SizedBox(height: 5),
                      OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE4F8FF),
                            side: const BorderSide(color: Color(0xFF52B5D4)),
                          ),
                        key: const ValueKey('load-overture'),
                        onPressed: _loading ? null : _loadOverture,
                        icon: const Icon(Icons.place_outlined),
                        label: const Text('Lapisan lokasi Overture'),
                      ),
                      if (_overtureCount != null)
                        Text(
                          _overtureCount == 0
                              ? 'Tiada POI Overture dalam cache berhampiran. '
                                'Liputan cache masih terhad.'
                              : 'Overture: $_overtureCount POI berhampiran dipaparkan',
                          style: const TextStyle(
                              color: Color(0xFF9BFFF0), fontSize: 12),
                        ),
                      if (!_tomtom.configured)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE4F8FF),
                            side: const BorderSide(color: Color(0xFF52B5D4)),
                          ),
                          onPressed: _setTomTomKey,
                          icon: const Icon(Icons.key_rounded),
                          label: const Text('Sambungkan TomTom (API key)'),
                        )
                      else ...[
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE4F8FF),
                            side: const BorderSide(color: Color(0xFF52B5D4)),
                          ),
                          onPressed: _loading ? null : _loadTomTom,
                          icon: const Icon(Icons.traffic_rounded),
                          label: const Text('Semak insiden TomTom'),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _tomtom = const TomTomTrafficApi();
                            _tomtomCount = null;
                          }),
                          child: const Text('Putuskan sambungan TomTom'),
                        ),
                      ],
                      if (_tomtomCount != null)
                        Text(
                          'TomTom: $_tomtomCount insiden dalam lingkungan '
                          'kira-kira 1–2 km. Semak kedudukan sebelum memandu.',
                          style: const TextStyle(color: Color(0xFF9BFFF0),
                              fontSize: 12),
                        ),
                      const SizedBox(height: 4),
                      const Text(
                        '© OpenMapTiles • © OpenStreetMap contributors',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Color(0xFFAAD0DF), fontSize: 10),
                      ),
                    ],
                  ),
                ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
