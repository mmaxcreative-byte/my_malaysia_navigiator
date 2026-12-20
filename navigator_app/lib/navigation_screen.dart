import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:geolocator/geolocator.dart' as geo;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'alerts_api.dart';
import 'app_theme.dart';
import 'config.dart';
import 'driving_camera.dart';
import 'geo_utils.dart';
import 'google_key_store.dart';
import 'hybrid_routing_api.dart';
import 'instructions_ms.dart';
import 'mapbox_api.dart';
import 'open_map_explorer.dart';
import 'models.dart';
import 'pages.dart';
import 'puck.dart';
import 'saved_places.dart';
import 'toll_api.dart';
import 'trip_costs.dart';
import 'v6_ui.dart';
import 'voice.dart';
import 'widgets.dart';

// Had untuk logik navigasi (meter / saat).
const double _arrivedMeters = 30;
const double _offRouteMeters = 50;
const int _offRouteHits = 3;
const Duration _rerouteCooldown = Duration(seconds: 15);

/// Pilihan tema: ikut waktu, sentiasa siang, sentiasa malam.
enum ThemePref { auto, day, night }

enum NavigationView {
  standard('Paparan 1 · Standard', 0),
  closer('Paparan 2 · Lebih dekat', 0.6);

  const NavigationView(this.label, this.zoomOffset);

  final String label;
  final double zoomOffset;
}

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final MapboxApi _api =
      MapboxApi(kMapboxToken, googlePlacesKey: kGooglePlacesKey);
  final VoiceGuide _voice = VoiceGuide();
  final TollRates _tollRates = TollRates();
  final HybridRoutingApi _hybridRouting = const HybridRoutingApi();

  // Peta
  mb.MapboxMap? _map;
  mb.PolylineAnnotationManager? _lineManager;
  mb.CircleAnnotationManager? _stopManager;
  mb.PointAnnotationManager? _destinationManager;
  Future<Uint8List?>? _destinationIcon;
  Future<void> _markerDrawing = Future<void>.value();
  mb.CircleAnnotationManager? _fuelManager;
  mb.PointAnnotationManager? _signalManager;
  Future<Uint8List?>? _signalIcon;
  Future<void> _routeDrawing = Future<void>.value();

  // Tema
  ThemePref _themePref = ThemePref.auto;
  late bool _night;
  bool _show3d = true;
  NavigationView _navigationView = NavigationView.standard;
  Uint8List? _arrowPuck;
  Timer? _themeTimer;

  // Susun atur (dikemas kini dalam build)
  bool _landscape = false;
  double _panelWidth = 0;
  Size _screen = Size.zero;

  // Carian
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// Kunci tetap untuk kotak carian: bila jubin laman utama hilang selepas
  /// huruf pertama ditaip, kotak carian kekal sama (papan kekunci tidak
  /// tertutup).
  final GlobalKey _searchBoxKey = GlobalKey(debugLabel: 'searchBox');

  /// Pengguna memilih "Lihat peta" dari laman utama.
  bool _showMap = false;
  Timer? _debounce;
  int _searchRevision = 0;
  List<PlaceResult> _results = [];
  bool _searching = false;
  String? _searchMessage;

  // Lokasi
  LatLng? _myPos;
  double? _heading;
  double _speedKmh = 0;
  double _accuracy = 10;
  bool _locationReady = false;
  StreamSubscription<geo.Position>? _posSub;

  // Laluan & navigasi
  PlaceResult? _destination;
  PlaceResult? _stop;
  NavRoute? _route;
  List<NavRoute> _routeOptions = [];
  Map<NavRoute, Future<double?>> _tollQuotes = {};
  TripCostSettings _tripCosts = const TripCostSettings();
  int _routeRevision = 0;
  List<PlaceResult> _fuelResults = [];
  bool _loadingRoute = false;
  // Kekalkan pilihan pengguna semasa GPS memerlukan pengiraan semula.
  bool _preferNoTolls = false;
  bool _showOptionsOnRoute = false;
  bool _navigating = false;
  bool _arrived = false;
  bool _followUser = true;
  int _stepIndex = 0;
  int _snapSegment = 0;
  double _distToManeuver = 0;
  double _remainingDistance = 0;
  double _remainingDuration = 0;
  double? _limitKmh;
  int _overspeedSamples = 0;
  DateTime _lastSpeedWarning = DateTime.fromMillisecondsSinceEpoch(0);
  RouteIncident? _incidentAhead;
  double _incidentDist = 0;
  int _offRouteCount = 0;
  DateTime _lastReroute = DateTime.fromMillisecondsSinceEpoch(0);

  // Suara
  bool _voiceOn = true;
  int _announcedStep = -1;
  bool _saidFar = false;
  bool _saidNear = false;
  final Set<int> _announcedIncidents = {};
  String? _speechPrefix;

  // Amaran
  int? _dismissedIncident;
  int? _weatherCount; // null sehingga API cuaca mengembalikan data

  @override
  void initState() {
    super.initState();
    _night = _computeNight(); // sama dengan nilai awal nightMode
    _themeTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => _applyTheme());
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _initVoice();
    _keepScreenOn();
    _initLocation();
    _loadWeatherCount();
    _loadTripCosts();
    _loadGoogleKey();
  }

  // ---------------------------------------------------------------------
  // Kos trip: kelas kenderaan tol & minyak
  // ---------------------------------------------------------------------

  Future<void> _loadTripCosts() async {
    final loaded = await TripCostSettings.load();
    if (!mounted) return;
    final classChanged = loaded.vehicleClass != _tripCosts.vehicleClass;
    setState(() {
      _tripCosts = loaded;
      if (classChanged) _tollQuotes = _quotesFor(_routeOptions);
    });
  }

  /// "kereta" untuk Kelas 1, jika tidak "Kelas N".
  String get _vehicleLabel => _tripCosts.vehicleClass == VehicleClass.kelas1
      ? 'kereta'
      : _tripCosts.vehicleClass.label;

  Future<double?> _quote(NavRoute route) => _tollRates.estimate(
        route,
        vehicleClass: _tripCosts.vehicleClass.code,
      );

  Map<NavRoute, Future<double?>> _quotesFor(List<NavRoute> routes) => {
        for (final r in routes)
          if (r.hasToll && r.tollPlazas.isNotEmpty) r: _quote(r),
      };

  void _setTripCosts(TripCostSettings next) {
    final classChanged = next.vehicleClass != _tripCosts.vehicleClass;
    setState(() {
      _tripCosts = next;
      if (classChanged) _tollQuotes = _quotesFor(_routeOptions);
    });
    unawaited(next.save());
  }

  /// "Pecahan Tol & Kos Trip" bagi [route]. Pulangkan anggaran tol semasa
  /// (mungkin baharu jika kelas kenderaan ditukar) dan label kenderaan.
  Future<(Map<NavRoute, Future<double?>>, String)?> _openTripCosts(
      NavRoute route) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: V6.bg,
      builder: (_) => TripCostSheet(
        route: route,
        rates: _tollRates,
        settings: _tripCosts,
        onSettingsChanged: _setTripCosts,
      ),
    );
    if (!mounted) return null;
    return (_tollQuotes, _vehicleLabel);
  }

  /// Kongsi anggaran waktu tiba melalui WhatsApp (atau aplikasi lain).
  Future<void> _shareEta() async {
    final route = _route;
    if (route == null) {
      _toast('Tiada laluan aktif untuk dikongsi.');
      return;
    }
    final seconds = _navigating ? _remainingDuration : route.duration;
    final eta = DateTime.now().add(Duration(seconds: seconds.round()));
    final dest = _destination?.name ?? 'destinasi';
    final pos = _myPos;
    final text = StringBuffer('Saya dijangka tiba di $dest kira-kira '
        '${formatClock(eta)} '
        '(${formatDuration(seconds)} lagi, '
        '${formatDistance(_navigating ? _remainingDistance : route.distance)}).');
    if (pos != null) {
      text.write(' Lokasi saya sekarang: https://www.google.com/maps/search/'
          '?api=1&query=${pos.lat.toStringAsFixed(5)},'
          '${pos.lng.toStringAsFixed(5)}');
    }
    final message = Uri.encodeComponent(text.toString());
    final whatsapp = Uri.parse('whatsapp://send?text=$message');
    final web = Uri.parse('https://wa.me/?text=$message');
    try {
      if (await launchUrl(whatsapp, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // WhatsApp tiada — cuba pautan web di bawah.
    }
    try {
      if (await launchUrl(web, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) _toast('Tidak dapat membuka WhatsApp.');
  }

  /// Bilangan amaran cuaca rasmi aktif (lencana pada jubin Amaran).
  Future<void> _loadWeatherCount() async {
    try {
      final list = await WeatherWarnings.fetch();
      if (mounted) setState(() => _weatherCount = list.length);
    } catch (_) {
      // Tidak kritikal.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _themeTimer?.cancel();
    _posSub?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _voice.stop();
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Skrin, suara & tema
  // ---------------------------------------------------------------------

  /// Skrin kekal menyala selagi aplikasi dibuka (seperti Waze).
  Future<void> _keepScreenOn() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  Future<void> _initVoice() async {
    await _voice.init();
    if (!mounted) return;
    if (_voice.language == null) {
      _toast('Suara tidak tersedia. Semak tetapan "Text-to-speech" telefon.');
    } else if (!_voice.usingMalay) {
      _toast('Suara Bahasa Melayu tiada di telefon — guna suara Indonesia.');
    }
  }

  void _say(String text) {
    final prefix = _speechPrefix;
    _speechPrefix = null;
    _voice.speak(prefix == null ? text : '$prefix $text');
  }

  bool _computeNight() {
    switch (_themePref) {
      case ThemePref.day:
        return false;
      case ThemePref.night:
        return true;
      case ThemePref.auto:
        return isNightHour();
    }
  }

  /// Dipanggil setiap minit oleh pemasa. Hanya lukis semula peta bila
  /// siang/malam benar-benar bertukar (elak peta berkelip setiap minit).
  Future<void> _applyTheme({bool force = false}) async {
    final night = _computeNight();
    if (!force && night == _night) return;
    if (night != _night && mounted) setState(() => _night = night);
    nightMode.value = night;
    await _applyMapLook();
    // Warna laluan berbeza ikut tema.
    await _refreshRouteDrawing();
  }

  /// Peta Standard: pencahayaan siang/malam dan bangunan 3D.
  Future<void> _applyMapLook() async {
    final style = _map?.style;
    if (style == null) return;
    try {
      await style.setStyleImportConfigProperty(
          'basemap', 'lightPreset', _night ? 'night' : 'day');
      // Ketika memandu, bangunan 3D boleh dikekalkan tetapi lebih penting
      // paparan jalan dan route overlay. Kawalan boleh dinyahaktif.
      await style.setStyleImportConfigProperty(
          'basemap', 'show3dObjects', _show3d);
      // Kekalkan nama jalan, nombor lebuh raya dan POI jelas pada
      // peta Malaysia; tetapan ini disokong oleh Mapbox Standard.
      await style.setStyleImportConfigProperty(
          'basemap', 'showRoadLabels', true);
      await style.setStyleImportConfigProperty(
          'basemap', 'showPlaceLabels', true);
      await style.setStyleImportConfigProperty(
          'basemap', 'showPointOfInterestLabels', true);
    } catch (_) {}
    // Optional Standard properties: older native style versions may not
    // expose every override. Keep other settings and routing independent.
    final roadColors = _night
        ? const {
            'colorMotorways': '#665492',
            'colorTrunks': '#514177',
            'colorRoads': '#3B3155',
            'colorRoadLabels': '#EEEBF8',
          }
        : const {
            'colorMotorways': '#DDD8C9',
            'colorTrunks': '#E4DFD0',
            'colorRoads': '#F4F2EC',
            'colorRoadLabels': '#253333',
          };
    for (final entry in roadColors.entries) {
      try {
        await style.setStyleImportConfigProperty(
            'basemap', entry.key, entry.value);
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------
  // Lokasi
  // ---------------------------------------------------------------------

  Future<void> _initLocation() async {
    try {
      final serviceOn = await geo.Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        _toast('Sila hidupkan GPS / Lokasi di telefon anda.');
        return;
      }
      var perm = await geo.Geolocator.checkPermission();
      if (perm == geo.LocationPermission.denied) {
        perm = await geo.Geolocator.requestPermission();
      }
      if (perm == geo.LocationPermission.denied ||
          perm == geo.LocationPermission.deniedForever) {
        _toast('Kebenaran lokasi diperlukan untuk navigasi.');
        return;
      }

      if (!mounted) return;
      setState(() => _locationReady = true);
      await _enablePuck();

      try {
        final p = await geo.Geolocator.getCurrentPosition(
          locationSettings: const geo.LocationSettings(
            accuracy: geo.LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
        _onPosition(p);
        await _flyTo(_myPos!, zoom: 15);
      } catch (_) {
        // Abaikan — strim di bawah akan beri lokasi nanti.
      }

      _posSub = geo.Geolocator.getPositionStream(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.bestForNavigation,
          distanceFilter: 5,
        ),
      ).listen(_onPosition, onError: (Object _) {});
    } catch (_) {
      _toast('Gagal mendapatkan lokasi.');
    }
  }

  Future<void> _enablePuck() async {
    final map = _map;
    if (map == null || !_locationReady) return;
    // Anak panah berputar mengikut arah pergerakan kenderaan.
    _arrowPuck ??= await buildArrowPuck(size: 112);
    final arrow = _arrowPuck;
    try {
      await map.location.updateSettings(mb.LocationComponentSettings(
        enabled: true,
        pulsingEnabled: false,
        showAccuracyRing: false,
        puckBearingEnabled: true,
        puckBearing: mb.PuckBearing.COURSE,
        locationPuck: arrow == null
            ? null
            : mb.LocationPuck(
                locationPuck2D: mb.LocationPuck2D(bearingImage: arrow),
              ),
      ));
    } catch (_) {
      // Sandaran: ikon lalai Mapbox.
      try {
        await map.location.updateSettings(mb.LocationComponentSettings(
          enabled: true,
          puckBearingEnabled: true,
        ));
      } catch (_) {}
    }
  }

  void _onPosition(geo.Position p) {
    final hadPos = _myPos != null;
    _myPos = LatLng(p.latitude, p.longitude);
    _speedKmh = math.max(0.0, p.speed * 3.6);
    _accuracy = p.accuracy;
    if (p.heading >= 0 && p.speed > 1.5) _heading = p.heading;

    if (_navigating && _route != null) {
      _updateProgress();
      if (_followUser) _followCamera();
    }

    // Jika destinasi dipilih sebelum GPS sedia, kira laluan sekarang.
    if (!hadPos && _destination != null && _route == null && !_loadingRoute) {
      _loadRoute();
    }

    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------
  // Peta & kamera
  // ---------------------------------------------------------------------

  Future<void> _onMapCreated(mb.MapboxMap map) async {
    _map = map;
    try {
      _lineManager = await map.annotations.createPolylineAnnotationManager();
      // Mapbox Standard: polyline laluan dahulu terlindung oleh bangunan 3D.
      // 1.0 memastikan segmen yang di-occlude kekal jelas (bukannya 0 default).
      // Ini memperbaiki masalah garisan biru gelap dalam screenshot sebenar.
      await _lineManager?.setLineOcclusionOpacity(1.0);
      await _lineManager?.setLineEmissiveStrength(1.4);
      _fuelManager = await map.annotations.createCircleAnnotationManager();
      _stopManager = await map.annotations.createCircleAnnotationManager();
      _signalManager = await map.annotations.createPointAnnotationManager();
      _destinationManager = await map.annotations.createPointAnnotationManager();
      await _destinationManager?.setIconAllowOverlap(true);
      await _destinationManager?.setIconIgnorePlacement(true);
    } catch (_) {}
    try {
      // Buang pembaris jarak di atas kiri (tidak berguna semasa memandu).
      await map.scaleBar.updateSettings(mb.ScaleBarSettings(enabled: false));
    } catch (_) {}
    await _enablePuck();
    await _refreshRouteDrawing();
    await _drawMarkers();
    final pos = _myPos;
    if (pos != null) await _flyTo(pos, zoom: 15);
  }

  /// Dipanggil setiap kali gaya peta siap dimuatkan (termasuk tukar tema).
  Future<void> _onStyleLoaded() async {
    await _applyMapLook();
    try {
      await _lineManager?.setLineOcclusionOpacity(1.0);
      await _lineManager?.setLineEmissiveStrength(1.4);
    } catch (_) {
      // Sesetengah gaya/versi SDK mungkin tidak menyokong efek tersebut.
    }
    await _enablePuck();
    await _refreshRouteDrawing();
    await _drawMarkers();
    await _drawFuelMarkers();
  }

  mb.Point _pt(LatLng p) => mb.Point(coordinates: mb.Position(p.lng, p.lat));

  Future<void> _flyTo(LatLng p, {double zoom = 15}) async {
    final map = _map;
    if (map == null) return;
    try {
      await map.flyTo(
        mb.CameraOptions(
          center: _pt(p),
          zoom: zoom,
          // Paparan 3D ringan apabila pengguna meneliti jalan/POI.
          pitch: _show3d && zoom >= 15 ? 35 : 0,
          bearing: 0,
          padding: _sidePadding(),
        ),
        mb.MapAnimationOptions(duration: 1000),
      );
    } catch (_) {}
  }

  /// Ruang yang dilindungi panel (landscape: panel di kiri).
  mb.MbxEdgeInsets _sidePadding() => _landscape
      ? mb.MbxEdgeInsets(top: 0, left: _panelWidth, bottom: 0, right: 0)
      : mb.MbxEdgeInsets(top: 0, left: 0, bottom: 0, right: 0);

  Future<void> _followCamera() async {
    final map = _map;
    final pos = _myPos;
    if (map == null || pos == null) return;
    // Letak titik pengguna di bahagian bawah supaya nampak jalan di hadapan.
    final padding = _landscape
        ? mb.MbxEdgeInsets(
            top: _screen.height * 0.33,
            left: _panelWidth,
            bottom: _screen.height * 0.10,
            right: 0)
        : mb.MbxEdgeInsets(
            top: _screen.height * 0.35,
            left: 0,
            bottom: _screen.height * 0.10,
            right: 0);
    final zoom = DrivingCameraPolicy.zoom(
      speedKmh: _speedKmh,
      maneuverMeters: _distToManeuver,
      userOffset: _navigationView.zoomOffset,
    );
    final pitch = DrivingCameraPolicy.pitch(
      show3d: _show3d,
      maneuverMeters: _distToManeuver,
    );
    try {
      await map.easeTo(
        mb.CameraOptions(
          center: _pt(pos),
          zoom: zoom,
          pitch: pitch,
          bearing: _heading,
          padding: padding,
        ),
        mb.MapAnimationOptions(duration: 900),
      );
    } catch (_) {}
  }

  Future<void> _fitRoute(NavRoute route) async {
    final map = _map;
    if (map == null || route.coordinates.isEmpty) return;
    final padding = _landscape
        ? mb.MbxEdgeInsets(
            top: 40, left: _panelWidth + 40, bottom: 40, right: 80)
        : mb.MbxEdgeInsets(top: 150, left: 50, bottom: 340, right: 50);
    try {
      final points = sample(route.coordinates, 120).map(_pt).toList();
      final camera = await map.cameraForCoordinatesPadding(
        points,
        mb.CameraOptions(pitch: 0, bearing: 0),
        padding,
        16,
        null,
      );
      await map.flyTo(camera, mb.MapAnimationOptions(duration: 1200));
    } catch (_) {
      final dest = _destination;
      if (dest != null) await _flyTo(dest.location, zoom: 13);
    }
  }

  static String _bucket(String c) {
    switch (c) {
      case 'moderate':
      case 'heavy':
      case 'severe':
        return c;
      default:
        return 'low';
    }
  }

  int _congestionColor(String level) {
    switch (level) {
      case 'moderate':
        return _night ? 0xFFFFBD52 : 0xFFFFA000;
      case 'heavy':
        return _night ? 0xFFFF6B63 : 0xFFD92C35;
      case 'severe':
        return _night ? 0xFFFF3F50 : 0xFFA21326;
      default:
        return _night ? 0xFFE9D7FF : 0xFF086957;
    }
  }

  Future<void> _refreshRouteDrawing() {
    _routeDrawing = _routeDrawing.then((_) async {
      if (!mounted) return;
      final route = _route;
      if (route == null) {
        try {
          await _lineManager?.deleteAll();
        } catch (_) {}
      } else {
        await _drawRoute(route);
      }
      await _drawSignals(route);
    });
    return _routeDrawing;
  }

  Future<void> _drawSignals(NavRoute? route) async {
    final manager = _signalManager;
    if (manager == null) return;
    try {
      await manager.deleteAll();
      if (route == null || route.trafficSignals.isEmpty) return;
      final png = await (_signalIcon ??= _makeSignalIcon());
      if (png == null || !mounted || _route != route) return;
      await manager.createMulti([
        for (final signal in route.trafficSignals)
          mb.PointAnnotationOptions(geometry: _pt(signal), image: png),
      ]);
    } catch (_) {}
  }

  Future<Uint8List?> _makeSignalIcon() async {
    const size = 28;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..color = const Color(0xFFFFFFFF);
    canvas.drawCircle(const Offset(14, 14), 13, paint);
    paint.color = const Color(0xFF162538);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(8, 3, 12, 22),
          const Radius.circular(4)),
      paint,
    );
    const colors = [Color(0xFFFF6363), Color(0xFFFFCA57), Color(0xFF53E6A1)];
    for (var i = 0; i < colors.length; i++) {
      paint.color = colors[i];
      canvas.drawCircle(Offset(14, 8 + i * 6.0), 2, paint);
    }
    return _encodeMarker(recorder.endRecording(), size, size);
  }

  Future<Uint8List?> _makeDestinationIcon() {
    const width = 48;
    const height = 58;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final pin = Path()
      ..moveTo(24, 55)
      ..cubicTo(18, 48, 5, 33, 5, 23)
      ..cubicTo(5, 12, 13, 4, 24, 4)
      ..cubicTo(35, 4, 43, 12, 43, 23)
      ..cubicTo(43, 33, 30, 48, 24, 55)
      ..close();
    canvas.drawPath(pin, Paint()..color = const Color(0xFFD62036));
    canvas.drawPath(
      pin,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      const Offset(24, 23),
      6.5,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    return _encodeMarker(recorder.endRecording(), width, height);
  }

  Future<Uint8List?> _encodeMarker(ui.Picture picture, int width, int height) async {
    try {
      final image = await picture.toImage(width, height);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.png))
            ?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  /// Lukis laluan dengan warna ikut kesesakan trafik.
  Future<void> _drawRoute(NavRoute route) async {
    final manager = _lineManager;
    if (manager == null) return;
    final coords = route.coordinates;
    try {
      await manager.deleteAll();
      if (coords.length < 2) return;

      mb.LineString line(List<LatLng> pts) => mb.LineString(
            coordinates: pts.map((c) => mb.Position(c.lng, c.lat)).toList(),
          );

      final all = line(coords);
      final options = <mb.PolylineAnnotationOptions>[
        if (!_navigating)
          for (final alternative in _routeOptions)
            if (alternative != route)
              mb.PolylineAnnotationOptions(
                geometry: line(alternative.coordinates),
                lineColor: _night ? 0xFFACBFD4 : 0xFF6D839F,
                lineSortKey: 0,
                lineWidth: 5,
                lineOpacity: 0.8,
              ),
        // Keep the halo under the real congestion segments, not over them.
        mb.PolylineAnnotationOptions(
          geometry: all,
          lineColor: _night ? 0xFF9865FF : 0xFF41BC96,
          lineWidth: _navigating ? 24 : 20,
          lineOpacity: _night ? 0.72 : 0.35,
          lineSortKey: 1,
          lineBlur: 8,
        ),
        mb.PolylineAnnotationOptions(
          geometry: all,
          lineColor: _night ? 0xFFC09BFF : 0xFF5CC9A7,
          lineWidth: _navigating ? 16 : 14,
          lineOpacity: _night ? 0.65 : 0.32,
          lineSortKey: 1.5,
          lineBlur: 3,
        ),
        mb.PolylineAnnotationOptions(
          geometry: all,
          lineColor: _night ? 0xFF6F46C4 : 0xFFE8FFF6,
          lineSortKey: 2,
          lineWidth: _navigating ? 12 : 10,
        ),
      ];

      final segCount = coords.length - 1;
      String level(int i) =>
          i < route.congestion.length ? _bucket(route.congestion[i]) : 'low';

      var start = 0;
      for (var i = 1; i <= segCount; i++) {
        if (i == segCount || level(i) != level(start)) {
          options.add(mb.PolylineAnnotationOptions(
            geometry: line(coords.sublist(start, i + 1)),
            lineColor: _congestionColor(level(start)),
            lineSortKey: 3,
            lineWidth: _navigating ? 7 : 6,
          ));
          start = i;
        }
      }
      await manager.createMulti(options);
    } catch (_) {}
  }

  Future<void> _drawMarkers() {
    _markerDrawing = _markerDrawing.then((_) async {
      if (!mounted) return;
      final destinationManager = _destinationManager;
      final stopManager = _stopManager;
      try {
        await destinationManager?.deleteAll();
        final dest = _destination;
        if (destinationManager != null && dest != null) {
          final pin = await (_destinationIcon ??= _makeDestinationIcon());
          if (pin != null && mounted && _destination == dest) {
            await destinationManager.create(mb.PointAnnotationOptions(
              geometry: _pt(dest.location),
              image: pin,
              iconAnchor: mb.IconAnchor.BOTTOM,
              iconSize: 0.8,
            ));
          }
        }
      } catch (_) {}
      if (!mounted) return;
      try {
        await stopManager?.deleteAll();
        final stop = _stop;
        if (stopManager != null && stop != null) {
          await stopManager.create(mb.CircleAnnotationOptions(
            geometry: _pt(stop.location),
            circleColor: 0xFFF57C00,
            circleRadius: 9,
            circleStrokeColor: 0xFFFFFFFF,
            circleStrokeWidth: 3,
          ));
        }
      } catch (_) {}
    });
    return _markerDrawing;
  }

  Future<void> _drawFuelMarkers() async {
    final manager = _fuelManager;
    if (manager == null) return;
    try {
      await manager.deleteAll();
      if (_fuelResults.isEmpty) return;
      await manager.createMulti([
        for (final f in _fuelResults)
          mb.CircleAnnotationOptions(
            geometry: _pt(f.location),
            circleColor: 0xFFFFA000,
            circleRadius: 7,
            circleStrokeColor: 0xFFFFFFFF,
            circleStrokeWidth: 2,
          ),
      ]);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------
  // Carian
  // ---------------------------------------------------------------------

  void _onSearchChanged(String text) {
    setState(_invalidateSearch);
    final q = text.trim();
    if (q.length >= 3) {
      _debounce = Timer(const Duration(milliseconds: 450), () => _runSearch(q));
    }
  }

  void _invalidateSearch() {
    _debounce?.cancel();
    _searchRevision++;
    _results = [];
    _searchMessage = null;
    _searching = false;
  }

  /// Kunci Google Places ada dalam build ini.
  bool get _googleEnabled => _api.googlePlacesKey.isNotEmpty;

  /// Kunci dari GitHub secret (semasa bina) diutamakan; jika tiada, guna
  /// kunci yang ditampal pengguna di Tetapan.
  Future<void> _loadGoogleKey() async {
    if (kGooglePlacesKey.isNotEmpty) return;
    final key = await GoogleKeyStore.load();
    if (!mounted || key.isEmpty) return;
    setState(() => _api.googlePlacesKey = key);
  }

  /// Dialog tampal / uji / padam kunci Google Places.
  Future<void> _editGoogleKey() async {
    final controller = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        String? message;
        var busy = false;
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            Future<void> testAndSave() async {
              final key = controller.text.trim();
              if (!GoogleKeyStore.looksValid(key)) {
                setDialog(() => message =
                    'Kunci mesti bermula "AIza" dan 39 aksara panjang.');
                return;
              }
              setDialog(() {
                busy = true;
                message = 'Menguji kunci dengan Google…';
              });
              final error = await _api.checkGoogleKey(key);
              if (error != null) {
                setDialog(() {
                  busy = false;
                  message = error;
                });
                return;
              }
              await GoogleKeyStore.save(key);
              if (!mounted) return;
              setState(() => _api.googlePlacesKey = key);
              if (ctx.mounted) Navigator.pop(ctx, true);
            }

            return AlertDialog(
              title: const Text('Kunci Google Places'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _googleEnabled
                          ? 'Aktif: ${GoogleKeyStore.masked(_api.googlePlacesKey)}'
                          : 'Belum disambung.',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tampal kunci API dari Google Cloud (APIs & Services → '
                      'Credentials). Kunci disimpan dalam telefon ini sahaja.',
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('google-key-field'),
                      controller: controller,
                      enabled: !busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Kunci API (AIza…)',
                      ),
                    ),
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(message!),
                      ),
                  ],
                ),
              ),
              actions: [
                if (_googleEnabled && kGooglePlacesKey.isEmpty)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            await GoogleKeyStore.clear();
                            if (!mounted) return;
                            setState(() => _api.googlePlacesKey = '');
                            if (ctx.mounted) Navigator.pop(ctx, false);
                          },
                    child: const Text('Padam kunci'),
                  ),
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: busy ? null : testAndSave,
                  child: const Text('Uji & simpan'),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || saved == null) return;
    _toast(saved
        ? 'Google Places disambung. Tekan Cari untuk carian Google.'
        : 'Kunci Google Places dipadam.');
  }

  /// [google] true hanya bila pengguna sendiri meminta carian (tekan Cari,
  /// cadangan, atau "Cari dengan Google"). Semasa menaip, Google tidak
  /// dipanggil supaya kuota percuma tidak cepat habis.
  Future<void> _runSearch(String q, {bool google = false}) async {
    setState(() {
      _invalidateSearch();
      _searching = true;
    });
    final revision = _searchRevision;
    List<PlaceResult> results = [];
    String? message;
    final askedGoogle = google && _googleEnabled;
    try {
      results = await _api.search(q,
          near: _myPos,
          useGoogle: askedGoogle,
          thorough: google);
      if (results.isEmpty) message = 'Tiada hasil untuk "$q".';
      final googleError = askedGoogle ? _api.lastGoogleError : null;
      if (googleError != null && mounted && revision == _searchRevision) {
        _toast('Carian Google gagal: $googleError');
      } else if (askedGoogle && results.isEmpty) {
        message = 'Tiada hasil untuk "$q", termasuk dari Google.';
      }
    } on MapboxApiException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Carian gagal.';
    }
    if (!mounted || revision != _searchRevision) return;
    setState(() {
      _results = results;
      _searchMessage = message;
      _searching = false;
    });
  }

  Future<void> _selectPlace(PlaceResult place) async {
    _searchFocus.unfocus();
    setState(() {
      _searchCtrl.text = place.name;
      _invalidateSearch();
      _destination = place;
      _showOptionsOnRoute = true;
      _stop = null;
      _route = null;
      _preferNoTolls = false;
      _routeOptions = [];
      _tollQuotes = {};
      _loadingRoute = false;
      _routeRevision++;
      _arrived = false;
    });
    await _refreshRouteDrawing();
    await _drawMarkers();
    if (!mounted || _destination != place) return;
    if (_myPos == null) {
      _toast('Menunggu lokasi GPS anda...');
      await _flyTo(place.location, zoom: 14);
      return;
    }
    await _loadRoute();
  }

  // ---------------------------------------------------------------------
  // Stesen minyak
  // ---------------------------------------------------------------------

  Future<void> _savePlace(PlaceResult place) async {
    final kind = await showModalBottomSheet<SavedKind>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final k in SavedKind.values)
            ListTile(
              leading: Icon(switch (k) {
                SavedKind.home => Icons.home_rounded,
                SavedKind.work => Icons.work_rounded,
                SavedKind.favourite => Icons.star_rounded,
              }),
              title: Text(k == SavedKind.favourite ? 'Favourite' : k.label),
              onTap: () => Navigator.of(ctx).pop(k),
            ),
        ],
      )),
    );
    if (!mounted || kind == null) return;
    try {
      final ok = await SavedPlacesStore.save(kind, place);
      if (mounted) _toast(ok ? 'Lokasi disimpan.' : 'Lokasi gagal disimpan.');
    } catch (_) {
      if (mounted) _toast('Lokasi gagal disimpan.');
    }
  }

  Future<List<PlaceResult>> _searchPlaces(String q) =>
      _api.search(q, near: _myPos);

  /// Butang Rumah / Pejabat: terus navigasi jika hanya satu lokasi.
  Future<void> _openSavedPlaceKind(SavedKind kind) async {
    try {
      final all = await SavedPlacesStore.load();
      final matching = all.where((p) => p.kind == kind).toList();
      if (!mounted) return;
      if (matching.length == 1) {
        await _selectPlace(matching.single.place);
        return;
      }
      if (matching.isEmpty) {
        _toast('Belum ada lokasi ${kind.label}. Tekan "Tambah Lokasi".');
      }
      await _openSavedPlaces(filter: kind);
    } catch (_) {
      if (mounted) _toast('Gagal membaca lokasi tersimpan.');
    }
  }

  Future<void> _openSavedPlaces({SavedKind? filter}) async {
    final chosen = await Navigator.of(context).push<PlaceResult>(
      MaterialPageRoute(
        builder: (_) => SavedPlacesPage(
          search: _searchPlaces,
          initialFilter: filter,
          myPos: _myPos,
        ),
      ),
    );
    if (mounted && chosen != null) await _selectPlace(chosen);
  }

  Future<void> _findNearby() async {
    final category = await Navigator.of(context).push<NearbyCategory>(
      MaterialPageRoute(builder: (_) => const NearbyPage()),
    );
    if (!mounted || category == null) return;
    await _searchCategory(category);
  }

  /// Cip kategori pantas di bawah bar carian.
  static const _quickCategories = <NearbyCategory>[
    NearbyCategory.fuel,
    NearbyCategory('Cas EV', Icons.ev_station_rounded, Color(0xFF66BB6A),
        'charging_station', 'EV charging'),
    NearbyCategory('R&R', Icons.coffee_rounded, Color(0xFFFFB74D),
        'rest_area', 'R&R'),
    NearbyCategory('Makan', Icons.restaurant_rounded, Color(0xFFFFB300),
        'restaurant', 'restoran'),
    NearbyCategory('Surau/Masjid', Icons.mosque_rounded, Color(0xFF43A047),
        'mosque', 'masjid'),
    NearbyCategory('Klinik', Icons.medical_services_rounded,
        Color(0xFFEC407A), 'clinic', 'klinik'),
    NearbyCategory('Parkir', Icons.local_parking_rounded, Color(0xFF1E88E5),
        'parking', 'parking'),
  ];

  Widget _categoryChips() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        key: const ValueKey('quick-category-chips'),
        scrollDirection: Axis.horizontal,
        itemCount: _quickCategories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final c = _quickCategories[i];
          return ActionChip(
            avatar: Icon(c.icon, size: 17, color: c.color),
            label: Text(c.label),
            backgroundColor: V6.card,
            side: const BorderSide(color: V6.border),
            shape: const StadiumBorder(),
            labelStyle: const TextStyle(
                color: V6.text, fontWeight: FontWeight.w700),
            onPressed: () {
              _searchFocus.unfocus();
              unawaited(_searchCategory(c));
            },
          );
        },
      ),
    );
  }

  Future<void> _searchCategory(NearbyCategory category) async {
    if (category.categoryId == NearbyCategory.fuel.categoryId) {
      await _findFuel();
      return;
    }
    final pos = _myPos;
    if (pos == null) {
      _toast('Menunggu lokasi GPS anda...');
      return;
    }
    _toast('Mencari ${category.label.toLowerCase()} berdekatan...');
    try {
      final list = await _api.nearbyCategory(
          category.categoryId, category.fallbackQuery, near: pos);
      if (!mounted) return;
      list.sort((a, b) => distanceBetween(pos, a.location)
          .compareTo(distanceBetween(pos, b.location)));
      final nearby = list.where((p) =>
          distanceBetween(pos, p.location) <= 25000).toList();
      if (nearby.isEmpty) {
        _toast('Tiada ${category.label.toLowerCase()} berdekatan.');
        return;
      }
      final selected = await showModalBottomSheet<PlaceResult>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: Icon(category.icon, color: category.color),
                  title: Text('${category.label} berdekatan',
                      style: Theme.of(ctx).textTheme.titleMedium),
                ),
                for (final p in nearby)
                  ListTile(
                    title: Text(p.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(p.address,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing:
                        Text(formatDistance(distanceBetween(pos, p.location))),
                    onTap: () => Navigator.of(ctx).pop(p),
                  ),
              ],
            ),
          ),
        ),
      );
      if (mounted && selected != null) {
        if (_navigating && _destination != null) {
          setState(() => _stop = selected);
          await _drawMarkers();
          _speechPrefix = 'Singgah di ${selected.name}.';
          await _loadRoute(fit: false);
        } else {
          await _selectPlace(selected);
        }
      }
    } catch (_) {
      if (mounted) _toast('Carian tempat berdekatan gagal.');
    }
  }

  // ---------------------------------------------------------------------
  // Skrin V6: Amaran, Kadar Tol, Pilihan Laluan, menu navigasi
  // ---------------------------------------------------------------------

  List<IncidentAhead> _incidentsForAlerts() {
    final route = _route;
    if (route == null || route.coordinates.length < 2 ||
        route.cumulative.isEmpty) return const [];
    final total = route.geometryLength;
    final scale = total > 0 ? route.distance / total : 1.0;
    final pos = _myPos;
    final along = _navigating && pos != null
        ? snapToLine(pos, route.coordinates, route.cumulative).along
        : 0.0;
    final list = <IncidentAhead>[];
    for (final inc in route.incidents) {
      if (inc.geometryIndex < 0 ||
          inc.geometryIndex >= route.cumulative.length) continue;
      final d = (route.cumulative[inc.geometryIndex] - along) * scale;
      if (d < -50) continue; // sudah dilepasi
      list.add(IncidentAhead(inc, math.max(0.0, d)));
    }
    list.sort((a, b) => (a.distance ?? 0).compareTo(b.distance ?? 0));
    return list;
  }

  Future<void> _openAlerts() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AlertsPage(incidents: _incidentsForAlerts()),
      ),
    );
    unawaited(_loadWeatherCount());
  }

  Future<void> _openTollRates() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TollRatePage(
          rates: _tollRates,
          initialClass: _tripCosts.vehicleClass,
        ),
      ),
    );
  }

  Future<void> _openRouteChoices() async {
    if (_routeOptions.isNotEmpty && !_loadingRoute && !_navigating) {
      await _chooseRoute();
      return;
    }
    _toast('Cari destinasi dahulu untuk melihat pilihan laluan.');
    _searchFocus.requestFocus();
  }

  /// Gambaran keseluruhan laluan semasa navigasi.
  Future<void> _overview() async {
    final route = _route;
    if (route == null) return;
    setState(() => _followUser = false);
    await _fitRoute(route);
  }

  /// Menu ≡ pada bar bawah navigasi.
  Future<void> _openNavMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(_voiceOn ? Icons.volume_off : Icons.volume_up),
              title: Text(_voiceOn ? 'Senyapkan suara' : 'Hidupkan suara'),
              onTap: () => Navigator.of(ctx).pop('voice'),
            ),
            ListTile(
              leading: const Icon(Icons.add_location_alt_outlined),
              title: const Text('Singgah di laluan'),
              onTap: () => Navigator.of(ctx).pop('route-stops'),
            ),
            ListTile(
              leading: const Icon(Icons.place_rounded),
              title: const Text('Singgah: tempat berdekatan'),
              onTap: () => Navigator.of(ctx).pop('nearby'),
            ),
            ListTile(
              leading: const Icon(Icons.warning_amber_rounded),
              title: const Text('Amaran jalan raya'),
              onTap: () => Navigator.of(ctx).pop('alerts'),
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: const Text('Kongsi ETA (WhatsApp)'),
              onTap: () => Navigator.of(ctx).pop('share-eta'),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_rounded),
              title: const Text('Kos trip & pecahan tol'),
              onTap: () => Navigator.of(ctx).pop('trip-costs'),
            ),
            ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Tetapan'),
              onTap: () => Navigator.of(ctx).pop('settings'),
            ),
            ListTile(
              leading: const Icon(Icons.close, color: V6.danger),
              title: const Text('Tamat navigasi',
                  style: TextStyle(color: V6.danger)),
              onTap: () => Navigator.of(ctx).pop('end'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'voice':
        _toggleVoice();
      case 'route-stops':
        await _findStopsAlongRoute();
      case 'nearby':
        await _findNearby();
      case 'alerts':
        await _openAlerts();
      case 'share-eta':
        await _shareEta();
      case 'trip-costs':
        final route = _route;
        if (route != null) await _openTripCosts(route);
      case 'settings':
        await _openSettings();
      case 'end':
        await _stopNavigation();
    }
  }

  /// Cari di baki laluan sahaja. Destinasi akhir kekal seperti asal.
  Future<void> _findStopsAlongRoute() async {
    final route = _route;
    final destination = _destination;
    if (!_navigating || route == null || destination == null ||
        route.coordinates.length < 2) return;
    final category = await showModalBottomSheet<NearbyCategory>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Singgah di laluan')),
            for (final item in NearbyCategory.main.where((c) =>
                const {'gas_station', 'restaurant', 'mosque', 'charging_station'}
                    .contains(c.categoryId)))
              ListTile(
                leading: Icon(item.icon),
                title: Text(item.label),
                onTap: () => Navigator.of(sheet).pop(item),
              ),
          ],
        ),
      ),
    );
    if (!mounted || category == null || !_navigating ||
        _destination != destination || _route != route) return;
    final pos = _myPos;
    final snap = pos == null
        ? null
        : snapToLine(pos, route.coordinates, route.cumulative);
    final from = (snap?.segment ?? _snapSegment)
        .clamp(0, route.coordinates.length - 2).toInt();
    final ahead = route.coordinates.sublist(from);
    if (snap != null && route.cumulative.length == route.coordinates.length) {
      final segmentStart = route.cumulative[from];
      final span = route.cumulative[from + 1] - segmentStart;
      if (span > 0) {
        final fraction = ((snap.along - segmentStart) / span)
            .clamp(0.0, 1.0).toDouble();
        final a = ahead.first;
        final b = ahead[1];
        ahead[0] = LatLng(
          a.lat + (b.lat - a.lat) * fraction,
          a.lng + (b.lng - a.lng) * fraction,
        );
      }
    }
    _toast('Mencari ${category.label.toLowerCase()} di laluan...');
    try {
      final places = await _api.placesAlongRoute(category.categoryId, ahead);
      if (!mounted || !_navigating || _destination != destination ||
          _route != route) return;
      if (places.isEmpty) {
        _toast('Tiada hasil di laluan. Carian Berdekatan masih tersedia.');
        return;
      }
      final chosen = await showModalBottomSheet<PlaceResult>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text('${category.label} di laluan'),
                  subtitle: Text(_stop == null
                      ? 'Pilih hentian • sehingga 40 km ke hadapan • © penyumbang OpenStreetMap'
                      : 'Pilih untuk ganti hentian • © penyumbang OpenStreetMap'),
                ),
                ListTile(
                  title: const Text('Lesen data OpenStreetMap'),
                  trailing: const Icon(Icons.open_in_new, size: 16),
                  onTap: () => launchUrl(
                    Uri.https('www.openstreetmap.org', '/copyright'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                for (final place in places)
                  ListTile(
                    title: Text(place.name),
                    subtitle: place.address.isEmpty ? null : Text(place.address),
                    trailing: const Icon(Icons.add_location_alt_outlined),
                    onTap: () => Navigator.of(sheet).pop(place),
                  ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || chosen == null || !_navigating ||
          _destination != destination || _route != route) return;
      await _addConfirmedRouteStop(chosen, destination, route);
    } catch (_) {
      if (mounted) _toast('Carian di laluan tidak tersedia. Cuba Berdekatan.');
    }
  }

  /// Do not replace the current route or waypoint until the detour is valid.
  Future<void> _addConfirmedRouteStop(
      PlaceResult chosen, PlaceResult destination, NavRoute current) async {
    final origin = _myPos;
    if (origin == null || _loadingRoute) return;
    final avoidTolls = _preferNoTolls;
    final revision = ++_routeRevision;
    setState(() => _loadingRoute = true);
    try {
      final candidate = await _api.route(
        [origin, chosen.location, destination.location],
        avoidTolls: avoidTolls,
      );
      if (!mounted || revision != _routeRevision || !_navigating ||
          _destination != destination || _route != current) return;
      if (avoidTolls && (!candidate.avoidTolls || candidate.hasToll)) {
        _toast('Tiada lencongan tanpa tol. Laluan asal dikekalkan.');
        return;
      }
      setState(() {
        _stop = chosen;
        _routeOptions = [candidate];
        _tollQuotes = _quotesFor([candidate]);
        _setRoute(candidate);
      });
      _speechPrefix = 'Singgah di ${chosen.name}.';
      await _drawMarkers();
      await _showRoute(candidate, fit: false);
    } catch (_) {
      if (mounted && revision == _routeRevision) {
        _toast('Hentian tidak dapat ditambah. Laluan asal dikekalkan.');
      }
    } finally {
      if (mounted && revision == _routeRevision) {
        setState(() => _loadingRoute = false);
      }
    }
  }

  Future<void> _findFuel() async {
    final pos = _myPos;
    final route = _route;
    List<LatLng>? ahead;
    if (route != null && route.coordinates.length > 1) {
      final from = (_navigating ? _snapSegment : 0)
          .clamp(0, route.coordinates.length - 2)
          .toInt();
      ahead = route.coordinates.sublist(from);
    }
    if (pos == null && ahead == null) {
      _toast('Menunggu lokasi GPS anda...');
      return;
    }

    _toast(ahead != null
        ? 'Mencari stesen minyak di sepanjang laluan...'
        : 'Mencari stesen minyak berdekatan...');
    try {
      final list = await _api.fuelStations(near: pos, routeAhead: ahead);
      if (!mounted) return;
      if (list.isEmpty) {
        _toast('Tiada stesen minyak dijumpai.');
        return;
      }
      if (pos != null) {
        list.sort((a, b) => distanceBetween(pos, a.location)
            .compareTo(distanceBetween(pos, b.location)));
      }
      setState(() => _fuelResults = list);
      await _drawFuelMarkers();
      await _showFuelSheet(list);
    } on MapboxApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Carian stesen minyak gagal.');
    }
  }

  /// Penanda oren stesen minyak di sepanjang laluan (tanpa senarai).
  Future<void> _loadFuelAlongRoute(NavRoute route) async {
    try {
      final list = await _api.fuelStations(
        near: _myPos,
        routeAhead: route.coordinates,
      );
      if (!mounted || _route != route) return;
      setState(() => _fuelResults = list);
      await _drawFuelMarkers();
    } catch (_) {
      // Tidak kritikal — abaikan.
    }
  }

  Future<void> _showFuelSheet(List<PlaceResult> list) async {
    final hasRoute = _route != null && _destination != null;
    final chosen = await showModalBottomSheet<PlaceResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final pos = _myPos;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    hasRoute
                        ? 'Stesen minyak — pilih untuk singgah'
                        : 'Stesen minyak berdekatan',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final f = list[i];
                      final subtitle = [
                        if (f.brand != null) f.brand!,
                        if (f.address.isNotEmpty) f.address,
                      ].join(' • ');
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFFFE0B2),
                          child: Icon(Icons.local_gas_station,
                              color: Color(0xFFE65100)),
                        ),
                        title: Text(f.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(subtitle,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: pos == null
                            ? null
                            : Text(formatDistance(
                                distanceBetween(pos, f.location))),
                        onTap: () => Navigator.of(ctx).pop(f),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || chosen == null) return;

    if (hasRoute) {
      setState(() => _stop = chosen);
      await _drawMarkers();
      _speechPrefix = 'Singgah di ${chosen.name}.';
      await _loadRoute(fit: !_navigating);
    } else {
      await _selectPlace(chosen);
    }
  }

  Future<void> _removeStop() async {
    setState(() => _stop = null);
    await _drawMarkers();
    await _loadRoute();
  }

  // ---------------------------------------------------------------------
  // Laluan & navigasi
  // ---------------------------------------------------------------------

  Future<void> _loadRoute({bool fit = true}) async {
    final from = _myPos;
    final dest = _destination;
    if (!mounted || from == null || dest == null) return;
    final stop = _stop;
    final revision = ++_routeRevision;
    final avoidTolls = _preferNoTolls;
    final preview = !_navigating;
    final points = [from, if (stop != null) stop.location, dest.location];

    setState(() => _loadingRoute = true);
    try {
      final options = preview
          ? await _api.routeOptions(points)
          : [await _api.route(points, avoidTolls: avoidTolls)];
      if (!mounted ||
          revision != _routeRevision ||
          _destination != dest ||
          _stop != stop) {
        return;
      }
      final route = avoidTolls
          ? options.firstWhere((route) => route.avoidTolls && !route.hasToll,
              orElse: () => throw MapboxApiException(
                  'Laluan tanpa tol tidak dijumpai. Sila pilih laluan lain.'))
          : options.first;
      setState(() {
        _routeOptions = options;
        _tollQuotes = _quotesFor(options);
        _setRoute(route);
      });
      await _showRoute(route, fit: fit);
    } on MapboxApiException catch (e) {
      if (mounted && revision == _routeRevision) _toast(e.message);
    } catch (_) {
      if (mounted && revision == _routeRevision) {
        _toast('Gagal mendapatkan laluan.');
      }
    } finally {
      if (mounted && revision == _routeRevision) {
        setState(() => _loadingRoute = false);
      }
    }
    if (mounted &&
        revision == _routeRevision &&
        _showOptionsOnRoute &&
        _routeOptions.isNotEmpty) {
      _showOptionsOnRoute = false;
      await _chooseRoute();
    }
  }

  void _setRoute(NavRoute route) {
    _route = route;
    _preferNoTolls = route.avoidTolls && !route.hasToll;
    _stepIndex = route.steps.length > 1 ? 1 : 0;
    _remainingDistance = route.distance;
    _remainingDuration = route.duration;
    _distToManeuver = route.steps.isNotEmpty ? route.steps.first.distance : 0;
    _offRouteCount = 0;
    _overspeedSamples = 0;
    _arrived = false;
    _announcedStep = -1;
    _incidentAhead = null;
    _announcedIncidents.clear();
    _fuelResults = [];
  }

  Future<void> _showRoute(NavRoute route, {required bool fit}) async {
    await _refreshRouteDrawing();
    if (!mounted || _route != route) return;
    if (fit) await _fitRoute(route);
    if (!mounted || _route != route) return;
    if (_navigating) _updateProgress();
    await _drawFuelMarkers();
    if (fit && mounted && _route == route) _loadFuelAlongRoute(route);
  }

  Future<void> _chooseRoute() async {
    final options = _routeOptions;
    final origin = _myPos;
    final destination = _destination;
    final stop = _stop;
    final hybridPoints = origin == null || destination == null
        ? <LatLng>[]
        : [origin, if (stop != null) stop.location, destination.location];
    final chosen = await showModalBottomSheet<NavRoute>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (context) => RouteOptionsSheet(
        options: options,
        selected: _route,
        quotes: _tollQuotes,
        vehicleLabel: _vehicleLabel,
        onShowCosts: _openTripCosts,
        destinationName: _destination?.name,
        compareOsm: hybridPoints.length >= 2
            ? () => _hybridRouting.compare(hybridPoints)
            : null,
      ),
    );
    if (!mounted || _routeOptions != options || _loadingRoute || _navigating) {
      return;
    }
    if (chosen == null) {
      await _cancelRoute();
      return;
    }
    if (_route == chosen) return;
    setState(() => _setRoute(chosen));
    await _showRoute(chosen, fit: true);
  }

  void _startNavigation() {
    if (_route == null || _myPos == null || _loadingRoute) return;
    setState(() {
      _navigating = true;
      _followUser = true;
      _arrived = false;
      _announcedStep = -1;
    });
    unawaited(_refreshRouteDrawing());
    _speechPrefix = 'Memulakan navigasi.';
    _updateProgress();
    if (_speechPrefix != null) _say('');
    _followCamera();
  }

  Future<void> _stopNavigation() async {
    _voice.stop();
    setState(() {
      _navigating = false;
      _followUser = true;
      _incidentAhead = null;
    });
    final route = _route;
    await _refreshRouteDrawing();
    if (mounted && route != null && _route == route) await _fitRoute(route);
  }

  Future<void> _cancelRoute() async {
    _searchFocus.unfocus();
    _voice.stop();
    setState(() {
      _navigating = false;
      _arrived = false;
      _route = null;
      _preferNoTolls = false;
      _routeOptions = [];
      _tollQuotes = {};
      _loadingRoute = false;
      _routeRevision++;
      _destination = null;
      _showOptionsOnRoute = false;
      _showMap = false;
      _stop = null;
      _incidentAhead = null;
      _fuelResults = [];
      _searchCtrl.clear();
      _invalidateSearch();
    });
    await _refreshRouteDrawing();
    await _drawMarkers();
    await _drawFuelMarkers();
    final pos = _myPos;
    if (pos != null) await _flyTo(pos);
  }

  void _arrive() {
    _arrived = true;
    _navigating = false;
    _remainingDistance = 0;
    _remainingDuration = 0;
    _incidentAhead = null;
    _say('Anda telah tiba di destinasi.');
  }

  /// Kemas kini kedudukan dalam laluan, arahan, suara & amaran.
  void _updateProgress() {
    final route = _route;
    final pos = _myPos;
    final dest = _destination;
    if (route == null || pos == null || dest == null) return;
    final steps = route.steps;
    if (steps.isEmpty || route.coordinates.length < 2) return;

    final snap = snapToLine(pos, route.coordinates, route.cumulative);
    _snapSegment = snap.segment;
    final along = snap.along;
    final total = route.geometryLength;
    final scale = total > 0 ? route.distance / total : 1.0;

    // Tiba di destinasi akhir?
    if (distanceBetween(pos, dest.location) < _arrivedMeters ||
        (total - along < 15 && snap.offRoute < 40)) {
      _arrive();
      return;
    }

    // Melepasi hentian (stesen minyak)?
    final stop = _stop;
    if (stop != null && distanceBetween(pos, stop.location) < 40) {
      _stop = null;
      _drawMarkers();
      _say('Anda telah tiba di hentian. Teruskan ke destinasi.');
    }

    // Gerakan seterusnya = langkah pertama yang belum dilepasi.
    var idx = steps.length - 1;
    for (var i = 1; i < steps.length; i++) {
      if (route.stepAlong[i] > along + 3) {
        idx = i;
        break;
      }
    }
    _stepIndex = idx;
    _distToManeuver = math.max(0.0, (route.stepAlong[idx] - along) * scale);
    _remainingDistance = math.max(0.0, (total - along) * scale);

    var time = 0.0;
    for (var k = 0; k < steps.length; k++) {
      final s = route.stepAlong[k];
      final e = k + 1 < steps.length ? route.stepAlong[k + 1] : total;
      if (e <= along) continue;
      final len = e - s;
      final frac = len <= 0
          ? 0.0
          : ((e - math.max(s, along)) / len).clamp(0.0, 1.0).toDouble();
      time += steps[k].duration * frac;
    }
    _remainingDuration = time;

    // Had laju di segmen semasa.
    _limitKmh = snap.segment < route.maxSpeedKmh.length
        ? route.maxSpeedKmh[snap.segment]
        : null;

    // Arahan suara untuk belokan.
    final spoke = _announceManeuver(route, idx);
    final speedLimit = _limitKmh;
    final reliableSpeed = _accuracy <= 30 && snap.offRoute <= 30;
    if (reliableSpeed && speedLimit != null && speedLimit > 0 &&
        _speedKmh.isFinite && _speedKmh > speedLimit + 3) {
      _overspeedSamples++;
    } else {
      _overspeedSamples = 0;
    }
    final now = DateTime.now();
    final speedWarning = !spoke && _overspeedSamples >= 3 &&
        now.difference(_lastSpeedWarning) >= const Duration(seconds: 45);
    if (speedWarning) {
      _lastSpeedWarning = now;
      _say('Anda melebihi had laju. Sila perlahankan kenderaan.');
    }

    // Insiden di hadapan.
    RouteIncident? nearest;
    var nearestDist = double.infinity;
    for (final inc in route.incidents) {
      final d = (route.cumulative[inc.geometryIndex] - along) * scale;
      if (d > -30 && d < 3000 && d < nearestDist) {
        nearest = inc;
        nearestDist = d;
      }
    }
    _incidentAhead = nearest;
    _incidentDist = nearest == null ? 0.0 : math.max(0.0, nearestDist);
    if (!spoke && !speedWarning &&
        nearest != null &&
        nearestDist < 1200 &&
        _announcedIncidents.add(nearest.geometryIndex)) {
      final label = incidentLabel(nearest.type).replaceAll(' / ', ' atau ');
      _say('Awas, ${lowerFirst(label)} di hadapan, '
          '${spokenDistance(math.max(50.0, nearestDist))}.');
    }

    // Terkeluar laluan? Kira semula.
    final limit = math.max(_offRouteMeters, _accuracy * 1.5);
    _offRouteCount = snap.offRoute > limit ? _offRouteCount + 1 : 0;
    if (_offRouteCount >= _offRouteHits &&
        !_loadingRoute &&
        DateTime.now().difference(_lastReroute) > _rerouteCooldown) {
      _lastReroute = DateTime.now();
      _offRouteCount = 0;
      _say('Mengira semula laluan.');
      unawaited(_loadRoute(fit: false));
    }
  }

  /// Sebut arahan belokan pada jarak yang sesuai. Pulang true jika bercakap.
  bool _announceManeuver(NavRoute route, int idx) {
    final steps = route.steps;
    final step = steps[idx];
    final highway = _speedKmh > 60;
    final far = highway ? 1000.0 : 400.0;
    final near = highway ? 300.0 : 90.0;
    final d = _distToManeuver;

    if (idx != _announcedStep) {
      _announcedStep = idx;
      _saidFar = false;
      _saidNear = false;
      if (d > far + 600 && step.type != 'arrive') {
        _say('Ikut jalan ini sejauh ${spokenDistance(d)}.');
        return true;
      }
    }

    if (!_saidNear && d <= near) {
      _saidNear = true;
      _saidFar = true;
      var text = d < 25
          ? instructionFor(step)
          : spokenAhead(step, math.max(10.0, d));
      if (idx + 1 < steps.length &&
          route.stepAlong[idx + 1] - route.stepAlong[idx] < 150) {
        text += ', kemudian ${lowerFirst(instructionFor(steps[idx + 1]))}';
      }
      _say('$text.');
      return true;
    }

    if (!_saidFar && d <= far && d > near * 1.5) {
      _saidFar = true;
      _say('${spokenAhead(step, d)}.');
      return true;
    }
    return false;
  }

  void _toggleVoice() {
    setState(() => _voiceOn = !_voiceOn);
    _voice.enabled = _voiceOn;
    if (!_voiceOn) _voice.stop();
    _toast(_voiceOn ? 'Suara dihidupkan' : 'Suara disenyapkan');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    _screen = size;
    _landscape = size.width > size.height;
    _panelWidth = _landscape ? math.min(320.0, size.width * 0.34) : 0.0;

    final canReturnToSearch = _destination != null ||
        _searchCtrl.text.isNotEmpty ||
        _fuelResults.isNotEmpty;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope<void>(
      canPop: !canReturnToSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !canReturnToSearch) return;
        // Semasa memandu, Back hanya menamatkan navigasi dan kembali ke
        // ringkasan laluan — laluan & destinasi tidak hilang.
        if (_navigating) {
          unawaited(_stopNavigation());
          _toast('Navigasi dihentikan. Tekan Mula untuk sambung.');
        } else {
          unawaited(_cancelRoute());
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(child: _mapView),
            if (_homeMode && !_searchFocus.hasFocus)
              const Positioned.fill(child: HomeBackground()),
            if (_homeMode && _searchFocus.hasFocus)
              const Positioned.fill(
                  child: ColoredBox(color: Color(0xFF06152E))),
            if (_landscape) ..._buildLandscape() else ..._buildPortrait(),
            if (keyboardVisible)
              Positioned(
                bottom: MediaQuery.viewInsetsOf(context).bottom + 10,
                right: 14,
                child: SafeArea(
                  top: false,
                  child: FloatingActionButton.small(
                    heroTag: 'dismiss_keyboard_v6',
                    tooltip: 'Tutup papan kekunci',
                    onPressed: () => _searchFocus.unfocus(),
                    child: const Icon(Icons.keyboard_hide_rounded),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Peta dibina sekali sahaja supaya kamera tidak ditetapkan semula
  /// setiap kali skrin dikemas kini.
  late final Widget _mapView = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (_) {
        if (_navigating && _followUser) {
          setState(() => _followUser = false);
        }
      },
      child: mb.MapWidget(
        styleUri: kMapStyle,
        viewport: mb.CameraViewportState(
          center: _pt(const LatLng(kDefaultLat, kDefaultLng)),
          zoom: 12,
        ),
        onMapCreated: _onMapCreated,
        onStyleLoadedListener: (_) => _onStyleLoaded(),
      ),
    );

  /// Telefon menegak: arahan di atas, ringkasan di bawah.
  List<Widget> _buildPortrait() {
    return [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        bottom: _navigating
            ? null
            : MediaQuery.viewInsetsOf(context).bottom > 0
                ? MediaQuery.viewInsetsOf(context).bottom
                : _homeMode ? 154 : null,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: _buildTopContent(),
              ),
            ),
          ),
        ),
      ),
      if (MediaQuery.viewInsetsOf(context).bottom == 0)
        Positioned(
        left: 12,
        right: 12,
        bottom: 12,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMapControls(),
              const SizedBox(height: 10),
              _buildBottomContent(),
            ],
          ),
        ),
      ),
    ];
  }

  /// Telefon melintang: semua maklumat dalam satu panel di kiri,
  /// peta kekal jelas di kanan.
  List<Widget> _buildLandscape() {
    return [
      // Arahan / carian: kecil di atas kiri.
      Positioned(
        top: 0,
        left: 0,
        width: _panelWidth,
        bottom: MediaQuery.viewInsetsOf(context).bottom > 0
            ? MediaQuery.viewInsetsOf(context).bottom
            : null,
        child: SafeArea(
          right: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 0, 0),
            child: Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: _buildTopContent(),
              ),
            ),
          ),
        ),
      ),
      // Ringkasan perjalanan: kecil di bawah kiri.
      if (MediaQuery.viewInsetsOf(context).bottom == 0)
        Positioned(
        bottom: 0,
        left: 0,
        width: _panelWidth,
        child: SafeArea(
          right: false,
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 0, 6),
            child: _buildBottomContent(),
          ),
        ),
      ),
      if (MediaQuery.viewInsetsOf(context).bottom == 0)
        Positioned(
        right: 12,
        bottom: 12,
        left: _panelWidth + 12,
        child: SafeArea(left: false, top: false, child: _buildMapControls()),
      ),
    ];
  }

  Widget _buildTopContent() {
    final route = _route;
    if (_navigating && route != null && route.steps.isNotEmpty) {
      final step = route.steps[_stepIndex];
      NavStep? next;
      if (_stepIndex + 1 < route.steps.length &&
          route.stepAlong[_stepIndex + 1] - route.stepAlong[_stepIndex] <
              300) {
        next = route.steps[_stepIndex + 1];
      }
      final banner = ManeuverBanner(
        step: step,
        distance: _distToManeuver,
        next: next,
        compact: _landscape,
      );
      if (_landscape) return banner;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          banner,
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ActionChip(
                avatar: const Icon(Icons.add_location_alt_outlined, size: 18),
                label: const Text('Singgah di laluan'),
                onPressed: _findStopsAlongRoute,
              ),
            ),
          ),
        ],
      );
    }
    if (_homeMode) {
      // Panel dan hasil carian kekal gelap supaya serasi dengan skrin V7,
      // termasuk ketika tema telefon berada dalam mod siang.
      return Theme(
        data: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: V6.accent,
            brightness: Brightness.dark,
          ).copyWith(surface: V6.card, primary: V6.accent),
        ),
        child: _buildSearch(),
      );
    }
    return _buildSearch();
  }

  /// Kotak amaran (merah/oren) bagi insiden di hadapan semasa navigasi.
  Widget? _buildAlertBanner() {
    final incident = _incidentAhead;
    if (!_navigating ||
        incident == null ||
        _dismissedIncident == incident.geometryIndex) {
      return null;
    }
    final (icon, _, title) = incidentStyle(incident.type);
    final severe = incident.closed ||
        const {'accident', 'road_closure', 'flood', 'roadblock'}
            .contains(incident.type);
    final where = '${formatDistance(_incidentDist)} di hadapan.';
    final message = switch (incident.type) {
      'flood_risk' || 'flood' =>
        '$where Berhati-hati ketika melalui laluan ini.',
      _ => incident.description.isNotEmpty
          ? '$where ${incident.description}'
          : '$where Berhati-hati.',
    };
    return AlertBanner(
      icon: icon,
      title: title,
      message: message,
      severe: severe,
      onClose: () =>
          setState(() => _dismissedIncident = incident.geometryIndex),
    );
  }

  Widget _buildBottomContent() {
    if (_arrived) {
      return PanelCard(
        child: Row(
          children: [
            const Icon(Icons.location_on, color: Color(0xFFD62036), size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Anda telah tiba di ${_destination?.name ?? 'destinasi'}',
                style: const TextStyle(fontSize: 17),
              ),
            ),
            FilledButton(
                onPressed: _cancelRoute, child: const Text('Selesai')),
          ],
        ),
      );
    }

    final route = _route;
    if (route == null) {
      if (!_loadingRoute) return const SizedBox.shrink();
      return const PanelCard(
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 14),
            Text('Mengira laluan...', style: TextStyle(fontSize: 16)),
          ],
        ),
      );
    }

    if (_navigating) {
      final alert = _buildAlertBanner();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (alert != null) ...[alert, const SizedBox(height: 8)],
          TripBar(
            remainingDuration: _remainingDuration,
            remainingDistance: _remainingDistance,
            trafficDelay: route.trafficDelay,
            onMenu: _openNavMenu,
            onOverview: _overview,
            compact: _landscape,
          ),
        ],
      );
    }

    return RoutePreviewCard(
      route: route,
      tollQuote: _tollQuotes[route],
      vehicleLabel: _vehicleLabel,
      onTollTap: () => unawaited(_openTripCosts(route)),
      onChooseRoute: _routeOptions.isNotEmpty && !_loadingRoute
          ? _chooseRoute
          : null,
      destinationName: _destination?.name ?? 'Destinasi',
      stopName: _stop?.name,
      onRemoveStop: _stop == null ? null : _removeStop,
      remainingDuration: _remainingDuration,
      remainingDistance: _remainingDistance,
      loading: _loadingRoute,
      onStart: _myPos == null ? null : _startNavigation,
      onCancel: _cancelRoute,
      onFuel: _findFuel,
    );
  }

  /// Nama jalan semasa (jalan yang sedang dilalui).
  String get _currentRoadName {
    final route = _route;
    if (!_navigating || route == null || _stepIndex <= 0) return '';
    return route.steps[_stepIndex - 1].name.trim();
  }

  /// Laman utama penuh (latar konsep, bukan peta).
  bool get _homeMode =>
      !_navigating &&
      !_arrived &&
      _route == null &&
      _destination == null &&
      !_loadingRoute &&
      !_showMap;

  /// Buka carian yang sama di Google Maps (pautan luar).
  Future<void> _openInGoogleMaps(String query) async {
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _toast('Tidak dapat membuka Google Maps.');
    } catch (_) {
      _toast('Tidak dapat membuka Google Maps.');
    }
  }

  /// Butang bawah laman utama: tukar ke paparan peta.
  Widget _buildHomeBottom() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF19D9EB), Color(0xFF3B91F5)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(color: Color(0x6618BCF0),
                blurRadius: 18, offset: Offset(0, 6)),
          ],
        ),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            foregroundColor: const Color(0xFF061D35),
            padding: const EdgeInsets.symmetric(
                horizontal: 28, vertical: 15),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24)),
          ),
          onPressed: () {
            _searchFocus.unfocus();
            unawaited(_openOpenMap());
          },
          icon: const Icon(Icons.explore_rounded, size: 23),
          label: const Text('Terokai peta',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
          ),
        ),
        const SizedBox(height: 12),
        V7BottomNav(
          onHome: () {
            _searchFocus.unfocus();
            setState(() => _showMap = false);
          },
          onMap: () {
            _searchFocus.unfocus();
            unawaited(_openOpenMap());
          },
          onTrips: _openRouteChoices,
          onSettings: _openSettings,
        ),
      ],
    );
  }

  /// Laju (kiri), nama jalan (tengah) dan butang peta (kanan).
  Widget _buildMapControls() {
    if (_homeMode) return _buildHomeBottom();
    final recenter = _navigating && !_followUser;
    final road = _currentRoadName;
    final buttons = <Widget>[
      if (_navigating) ...[
        MapRoundButton(
          tooltip: _voiceOn ? 'Senyapkan suara' : 'Hidupkan suara',
          icon: _voiceOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          onPressed: _toggleVoice,
        ),
        MapRoundButton(
          tooltip: recenter ? 'Pusat semula' : 'Ikut kenderaan',
          icon: Icons.navigation_rounded,
          active: recenter,
          onPressed: _onLocatePressed,
        ),
        Material(
          elevation: 4,
          shape: const CircleBorder(),
          color: Theme.of(context).colorScheme.surface,
          child: PopupMenuButton<NavigationView>(
            tooltip: 'Tukar paparan navigasi',
            initialValue: _navigationView,
            onSelected: _setNavigationView,
            icon: Icon(_navigationView == NavigationView.closer
                ? Icons.zoom_in
                : Icons.layers_rounded),
            itemBuilder: (_) => [
              for (final view in NavigationView.values)
                CheckedPopupMenuItem(
                  value: view,
                  checked: _navigationView == view,
                  child: Text(view.label),
                ),
            ],
          ),
        ),
      ] else ...[
        if (_showMap && _route == null && _destination == null)
          MapRoundButton(
            tooltip: 'Laman utama',
            icon: Icons.home_rounded,
            onPressed: () => setState(() => _showMap = false),
          ),
        MapRoundButton(
          tooltip: 'Peta terbuka OpenFreeMap',
          icon: Icons.public_rounded,
          onPressed: _openOpenMap,
        ),
        MapRoundButton(
          tooltip: 'Tetapan peta',
          icon: switch (_themePref) {
            ThemePref.auto => Icons.brightness_auto,
            ThemePref.day => Icons.light_mode,
            ThemePref.night => Icons.dark_mode,
          },
          onPressed: _openSettings,
        ),
        MapRoundButton(
          tooltip: 'Lokasi saya',
          icon: Icons.my_location,
          onPressed: _onLocatePressed,
        ),
      ],
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_navigating)
          SpeedBadge(speedKmh: _speedKmh, limitKmh: _limitKmh),
        Expanded(
          child: road.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Center(child: RoadNamePill(name: road)),
                ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              buttons[i],
            ],
          ],
        ),
      ],
    );
  }

  void _setNavigationView(NavigationView view) {
    setState(() {
      _navigationView = view;
      if (_navigating) _followUser = true;
    });
    if (_navigating) unawaited(_followCamera());
  }

  /// Peta OpenFreeMap/MapLibre sebenar yang berasingan daripada Mapbox.
  /// Hanya OSRM digunakan untuk geometri laluan pada peta terbuka.
  Future<void> _openOpenMap() async {
    if (_navigating) {
      _toast('Untuk keselamatan, berhenti navigasi dahulu sebelum membandingkan peta.');
      return;
    }
    final pos = _myPos;
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OpenMapExplorer(
          initialLocation: pos ?? const LatLng(kDefaultLat, kDefaultLng),
          hasLiveLocation: pos != null,
          destination: pos == null ? null : _destination,
          via: _stop?.location,
        ),
      ),
    );
  }

  /// Tetapan peta dan pandangan semasa navigasi.
  Future<void> _openSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tetapan', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 12),
                const Row(
                  children: [
                    Text('Enjin peta',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    SizedBox(width: 8),
                    Text('V9',
                        style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF6BA9BC))),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Mapbox untuk navigasi aktif. MapLibre + OpenFreeMap '
                  'untuk melihat peta OSM dan membandingkan laluan OSRM.',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('open-maplibre'),
                  onPressed: _navigating ? null : () {
                    Navigator.pop(ctx);
                    unawaited(_openOpenMap());
                  },
                  icon: const Icon(Icons.public_rounded),
                  label: const Text('Buka peta MapLibre + OpenFreeMap'),
                ),
                const SizedBox(height: 12),
                const Text('Tema peta'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in ThemePref.values)
                      ChoiceChip(
                        label: Text(switch (t) {
                          ThemePref.auto => 'Auto',
                          ThemePref.day => 'Siang',
                          ThemePref.night => 'Malam',
                        }),
                        selected: _themePref == t,
                        onSelected: (_) {
                          setState(() => _themePref = t);
                          setSheet(() {});
                          _applyTheme(force: true);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Paparan navigasi'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final view in NavigationView.values)
                      ChoiceChip(
                        label: Text(view.label),
                        selected: _navigationView == view,
                        onSelected: (_) {
                          _setNavigationView(view);
                          setSheet(() {});
                        },
                      ),
                  ],
                ),
                ListTile(
                  key: const ValueKey('google-key-setting'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.travel_explore_rounded,
                    color: _googleEnabled ? Colors.green : null,
                  ),
                  title: const Text('Carian Google Places'),
                  subtitle: Text(
                    kGooglePlacesKey.isNotEmpty
                        ? 'Aktif (dari GitHub secret)'
                        : _googleEnabled
                            ? 'Aktif: ${GoogleKeyStore.masked(_api.googlePlacesKey)}'
                            : 'Belum disambung — tekan untuk tampal kunci',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: kGooglePlacesKey.isNotEmpty
                      ? null
                      : () async {
                          await _editGoogleKey();
                          setSheet(() {});
                        },
                ),
                const SizedBox(height: 12),
                const Text('Kelas kenderaan (anggaran tol)'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final vc in VehicleClass.values)
                      ChoiceChip(
                        avatar: Icon(vc.icon, size: 18),
                        label: Text(vc.label),
                        tooltip: vc.description,
                        selected: _tripCosts.vehicleClass == vc,
                        onSelected: (_) {
                          _setTripCosts(_tripCosts.copyWith(vehicleClass: vc));
                          setSheet(() {});
                        },
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${_tripCosts.vehicleClass.description} • Minyak '
                    '${_tripCosts.litresPer100Km.toStringAsFixed(1)} L/100km × '
                    'RM${_tripCosts.fuelPriceRm.toStringAsFixed(2)}/L',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Suara arahan'),
                  value: _voiceOn,
                  onChanged: (_) {
                    _toggleVoice();
                    setSheet(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bangunan 3D'),
                  value: _show3d,
                  onChanged: (v) {
                    setState(() => _show3d = v);
                    setSheet(() {});
                    _applyMapLook();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _onLocatePressed() {
    final pos = _myPos;
    if (pos == null) {
      if (!_locationReady) {
        _initLocation();
      } else {
        _toast('Menunggu lokasi GPS...');
      }
      return;
    }
    if (_navigating) {
      setState(() => _followUser = true);
      _followCamera();
    } else {
      _flyTo(pos, zoom: 16);
    }
  }

  /// Jubin besar laman utama.
  V6Tile _tile(IconData icon, String label, Color color, VoidCallback onTap,
          {int? badge}) =>
      V6Tile(
        icon: icon,
        label: label,
        color: color,
        onTap: onTap,
        badge: badge,
        compact: _landscape,
      );

  List<V6Tile> _topTiles() => [
        _tile(Icons.home_rounded, 'Rumah', const Color(0xFF124EAC),
            () => _openSavedPlaceKind(SavedKind.home)),
        _tile(Icons.work_rounded, 'Pejabat', const Color(0xFF007D88),
            () => _openSavedPlaceKind(SavedKind.work)),
        _tile(Icons.star_rounded, 'Favourite', const Color(0xFF9A6A12),
            () => _openSavedPlaces()),
      ];

  List<V6Tile> _bottomTiles() => [
        _tile(Icons.place_rounded, 'Berdekatan', const Color(0xFF6636B0),
            _findNearby),
        _tile(Icons.warning_amber_rounded, 'Amaran Jalan Raya',
            const Color(0xFF8D2350), _openAlerts, badge: _weatherCount),
        _tile(Icons.settings_rounded, 'Tetapan',
            const Color(0xFF274676), _openSettings),
      ];

  Widget _buildSearch() {
    final scheme = _homeMode
        ? ColorScheme.fromSeed(
            seedColor: V6.accent,
            brightness: Brightness.dark,
          ).copyWith(surface: V6.card, primary: V6.accent)
        : Theme.of(context).colorScheme;
    final searchingPage = _homeMode && _searchFocus.hasFocus;
    final showShortcuts =
        _searchCtrl.text.isEmpty && _homeMode && !searchingPage;
    final compactSearch = _landscape;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (searchingPage) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 10, 8, 18),
            child: Text(
              'Carian Destinasi',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 23,
              ),
            ),
          ),
        ],
        if (showShortcuts) ...[
          HomeHeader(compact: compactSearch),
          SizedBox(height: compactSearch ? 8 : 12),
          HomeTileRow(tiles: _topTiles(), compact: compactSearch),
          SizedBox(height: compactSearch ? 8 : 12),
          HomeTileRow(tiles: _bottomTiles(), compact: compactSearch),
          SizedBox(height: compactSearch ? 8 : 12),
        ],
        PanelCard(
          key: _searchBoxKey,
          color: _homeMode ? V6.card : null,
          padding: EdgeInsets.zero,
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocus,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (q) {
              if (q.trim().length >= 2) _runSearch(q.trim(), google: true);
            },
            style: TextStyle(color: scheme.onSurface, fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Cari destinasi, contoh: Bank Islam Putra Heights',
              hintStyle: TextStyle(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
              prefixIcon: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Icon(Icons.search, color: scheme.onPrimaryContainer),
                  ),
                ),
              ),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : (_searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Kosongkan carian',
                          onPressed: _cancelRoute,
                        )
                      : null),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),
        if (searchingPage) ...[
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(
              'Menaip: Mapbox + OpenStreetMap. Tekan Cari: + Nominatim'
              '${_googleEnabled ? ' + Google' : ''}',
              style: const TextStyle(
                color: Color(0xFFB3D5ED),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _categoryChips(),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final query in const [
                'Bank Islam Putra Heights',
                'Bank Islam',
                'ATM berdekatan',
              ])
                ActionChip(
                  label: Text(query),
                  avatar: const Icon(Icons.travel_explore, size: 16),
                  onPressed: () {
                    _searchCtrl.text = query;
                    _searchCtrl.selection = TextSelection.collapsed(
                        offset: query.length);
                    _runSearch(query, google: true);
                  },
                ),
            ],
          ),
        ],
        if (showShortcuts && !compactSearch) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openRouteChoices,
                    icon: const Icon(Icons.alt_route_rounded, size: 18),
                    label: const Text('Pilihan Laluan',
                        style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: V6.accent,
                      side: const BorderSide(color: V6.border),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openTollRates,
                    icon: const Icon(Icons.toll_rounded, size: 18),
                    label: const Text('Semak Tol',
                        style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: V6.accent,
                      side: const BorderSide(color: V6.border),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          V7LiveInfoPanel(weatherWarningCount: _weatherCount),
        ],
        if ((_results.isNotEmpty || _searchMessage != null) &&
            _searchCtrl.text.trim().length >= 3)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_googleEnabled)
                  ActionChip(
                    avatar: const Icon(Icons.search, size: 18),
                    label: const Text('Cari dengan Google'),
                    onPressed: _searching
                        ? null
                        : () => _runSearch(_searchCtrl.text.trim(),
                            google: true),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.travel_explore, size: 18),
                  label: const Text('Tidak jumpa? Cari di Google Maps'),
                  onPressed: () => _openInGoogleMaps(_searchCtrl.text.trim()),
                ),
              ],
            ),
          ),
        if (_results.isNotEmpty || _searchMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PanelCard(
              color: _homeMode ? V6.card : null,
              padding: EdgeInsets.zero,
              child: _searchMessage != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_searchMessage!),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: _landscape ? 220 : 320,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: _results.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final r = _results[i];
                          final pos = _myPos;
                          return ListTile(
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFF103D67),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                    color: const Color(0xFF20BEE5)),
                              ),
                              child: const Icon(
                                Icons.location_on_rounded,
                                color: Color(0xFF4BE5EF),
                                size: 26,
                              ),
                            ),
                            title: Text(
                              r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15.5,
                              ),
                            ),
                            subtitle: Text(
                              r.source.isEmpty
                                  ? r.address
                                  : '${r.source} • ${r.address}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(icon: const Icon(Icons.star_border),
                                tooltip: 'Simpan lokasi', onPressed: () => _savePlace(r)),
                              if (pos != null) Text(
                                    formatDistance(
                                        distanceBetween(pos, r.location)),
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                      fontSize: 12,
                                    ),
                                  ),
                            ]),
                            onTap: () => _selectPlace(r),
                          );
                        },
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}
