// Ujian untuk fungsi tulen (tidak perlukan peta atau GPS).
import 'package:flutter_test/flutter_test.dart';

import 'package:navigator_app/alerts_api.dart';
import 'package:navigator_app/geo_utils.dart';
import 'package:navigator_app/instructions_ms.dart';
import 'package:navigator_app/models.dart';
import 'package:navigator_app/saved_places.dart';
import 'package:navigator_app/toll_api.dart';
import 'package:navigator_app/mapbox_api.dart';

NavStep _step(String type, [String modifier = '', String name = '', int? exit]) =>
    NavStep(
      type: type,
      modifier: modifier,
      name: name,
      distance: 100,
      duration: 10,
      location: const LatLng(3.15, 101.7),
      exit: exit,
    );

void main() {
  test('Carian premis memberi keutamaan pada nama bank dan perkataan tepat', () {
    const correct = PlaceResult(
      name: 'Bank Islam Banting',
      address: 'Banting, Selangor',
      location: LatLng(2.815, 101.502),
    );
    const wrong = PlaceResult(
      name: 'Bank Lain',
      address: 'Jalan Islam, Banting',
      location: LatLng(2.814, 101.501),
    );
    expect(MapboxApi.scorePlace(correct, 'Bank Islam Banting'),
        greaterThan(MapboxApi.scorePlace(wrong, 'Bank Islam Banting')));
    expect(MapboxApi.scorePlace(correct, 'islam'),
        greaterThan(MapboxApi.scorePlace(wrong, 'islam')));
    expect(MapboxApi.scorePlace(correct, 'Bant'),
        0); // Padanan serpihan tidak dibenarkan.
  });

  test('Bank Islam Putra Heights: alias dan alamat geokod rasmi', () {
    expect(MapboxApi.isPutraHeightsBankIslamQuery(
        'Bank Islam Putra Heights'), isTrue);
    expect(MapboxApi.isPutraHeightsBankIslamQuery(
        'Bank Islam Malaysia Berhad Putra Heights'), isTrue);
    expect(MapboxApi.isPutraHeightsBankIslamQuery(
        'Bank Islam Banting'), isFalse);

    const actual = PlaceResult(
      name: 'Bank Islam Malaysia Berhad',
      address: 'Jalan Putra Mahkota 7/7A, Putra Heights, Selangor',
      location: LatLng(3.000, 101.550),
    );
    expect(MapboxApi.isPutraHeightsBankIslamPlace(actual), isTrue);
    const ambiguous = PlaceResult(
      name: 'Bank Islam',
      address: 'Putra Heights, Selangor',
      location: LatLng(3.002, 101.552),
    );
    expect(MapboxApi.isPutraHeightsBankIslamPlace(ambiguous), isFalse);

    const matchedStreet = PlaceResult(
      name: '42A Jalan Putra Mahkota 7/7A',
      address: 'Putra Heights, Subang Jaya, Selangor',
      location: LatLng(3.001, 101.551),
    );
    const unrelated = PlaceResult(
      name: 'Bank Islam Tanjung Malim',
      address: 'Perak',
      location: LatLng(3.68, 101.52),
    );
    expect(MapboxApi.putraHeightsBankIslamFromGeocode(
        [unrelated]), isNull);
    final estimated = MapboxApi.putraHeightsBankIslamFromGeocode(
        [unrelated, matchedStreet]);
    expect(estimated, isNotNull);
    expect(estimated!.name, contains('lokasi anggaran'));
    expect(estimated.address, contains('semak pin sebelum memandu'));
    expect(estimated.location.lat, matchedStreet.location.lat);
  });

  test('Padanan semua perkataan mengatasi nama yang lebih banyak sepadan', () {
    // Kes sebenar: carian "bank islam tanjung malim" memaparkan cawangan
    // Tanjung Karang di atas cawangan Tanjung Malim.
    const karang = PlaceResult(
      name: 'Bank Islam Malaysia Berhad Tanjung Karang',
      address: '342, Jalan Besar, Tanjung Karang, 45500, Malaysia',
      location: LatLng(3.42, 101.18),
    );
    const malim = PlaceResult(
      name: 'Bank Islam Malaysia Berhad',
      address: 'Ground & First Floor, Tanjung Malim, 35900, Malaysia',
      location: LatLng(3.68, 101.52),
    );
    const query = 'bank islam tanjung malim';
    expect(MapboxApi.scorePlace(malim, query),
        greaterThan(MapboxApi.scorePlace(karang, query)));
  });

  test('arahan Bahasa Melayu', () {
    expect(instructionFor(_step('turn', 'left', 'Jalan Duta')),
        'Belok kiri ke Jalan Duta');
    expect(instructionFor(_step('turn', 'slight right')),
        'Belok sedikit ke kanan');
    expect(instructionFor(_step('roundabout', '', 'Jalan Ampang', 2)),
        'Di bulatan, ambil susur keluar ke-2 ke Jalan Ampang');
    expect(instructionFor(_step('arrive', 'left')),
        'Destinasi di sebelah kiri');
    expect(instructionFor(_step('off ramp', 'slight left', 'E1')),
        'Ambil susur keluar ke kiri ke E1');
  });

  test('format jarak & masa', () {
    expect(formatDistance(42), '40 m');
    expect(formatDistance(356), '360 m');
    expect(formatDistance(1234), '1.2 km');
    expect(formatDistance(25400), '25 km');
    expect(formatDuration(30), '1 min');
    expect(formatDuration(14 * 60), '14 min');
    expect(formatDuration(85 * 60), '1 j 25 min');
    expect(formatClock(DateTime(2026, 1, 1, 9, 5)), '09:05');
  });

  test('jarak geografi', () {
    const klcc = LatLng(3.1579, 101.7116);
    const midValley = LatLng(3.1180, 101.6770);
    final d = distanceBetween(klcc, midValley);
    expect(d, greaterThan(5500));
    expect(d, lessThan(6000));

    const line = [LatLng(3.0, 101.0), LatLng(3.0, 101.01)];
    final off = distanceToPolyline(const LatLng(3.0005, 101.005), line);
    expect(off, closeTo(55.6, 2));
  });

  test('suara: jarak disebut', () {
    expect(spokenDistance(60), '60 meter');
    expect(spokenDistance(340), '350 meter');
    expect(spokenDistance(1500), '1 setengah kilometer');
    expect(spokenDistance(2000), '2 kilometer');
    expect(spokenAhead(_step('turn', 'right', 'Jalan Ampang'), 300),
        'Dalam 300 meter, belok kanan ke Jalan Ampang');
  });

  test('kod polyline (contoh rasmi Google)', () {
    expect(
      encodePolyline(const [
        LatLng(38.5, -120.2),
        LatLng(40.7, -120.95),
        LatLng(43.252, -126.453),
      ]),
      '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
    );
  });

  test('kemajuan laluan', () {
    final route = NavRoute(
      distance: 2000,
      duration: 200,
      coordinates: const [
        LatLng(3.0, 101.0),
        LatLng(3.0, 101.009),
        LatLng(3.009, 101.009),
      ],
      steps: [
        NavStep(
          type: 'depart', modifier: '', name: '', distance: 1000,
          duration: 100, location: const LatLng(3.0, 101.0)),
        NavStep(
          type: 'turn', modifier: 'left', name: '', distance: 1000,
          duration: 100, location: const LatLng(3.0, 101.009)),
        NavStep(
          type: 'arrive', modifier: '', name: '', distance: 0,
          duration: 0, location: const LatLng(3.009, 101.009)),
      ],
    );
    expect(route.stepAlong.length, 3);
    expect(route.stepAlong[1], closeTo(999, 5));
    final snap = snapToLine(const LatLng(3.0002, 101.004), route.coordinates,
        route.cumulative);
    expect(snap.segment, 0);
    expect(snap.along, closeTo(444, 5));
  });

  test('papan tanda & bar ETA', () {
    const sign = NavStep(
      type: 'off ramp', modifier: 'slight left', name: '', distance: 500,
      duration: 30, location: LatLng(1.5, 103.6),
      destinations: 'E2: Skudai, Johor Bahru', exitNumber: '235');
    expect(signTitle(sign), 'Skudai / Johor Bahru');
    expect(signRoute(sign), 'E2');
    expect(signTitle(_step('turn', 'left', 'Jalan Duta')),
        'Belok kiri ke Jalan Duta');
    expect(formatClock12(DateTime(2026, 1, 1, 16, 25)), ('4:25', 'PTG'));
    expect(formatClock12(DateTime(2026, 1, 1, 0, 5)), ('12:05', 'PG'));
    expect(durationParts(14 * 60), ('14', 'min'));
    expect(durationParts(85 * 60), ('1:25', 'jam'));
    expect(distanceParts(8400), ('8.4', 'km'));
    expect(distanceParts(350), ('350', 'm'));
  });

  test('amaran cuaca MET: aktif sahaja, terbaru dahulu, hujan = risiko banjir', () {
    final now = DateTime(2026, 12, 2, 12);
    final rows = [
      {
        'warning_issue': {
          'issued': '2026-12-02T08:00:00',
          'title_bm': 'Amaran Hujan Berterusan',
        },
        'valid_from': '2026-12-02T08:00:00',
        'valid_to': '2026-12-03T08:00:00',
        'heading_bm': 'Hujan Berterusan (Waspada)',
        'text_bm': 'Hujan berterusan dijangka di Selangor.',
      },
      {
        'warning_issue': {
          'issued': '2026-12-01T05:00:00',
          'title_bm': 'Amaran Ribut Petir',
        },
        'valid_to': '2026-12-01T09:00:00', // sudah tamat
        'heading_bm': 'Ribut Petir',
        'text_bm': 'Ribut petir di Johor.',
      },
      {
        'warning_issue': {
          'issued': '2026-12-02T10:00:00',
          'title_bm': 'Amaran Angin Kencang',
        },
        'valid_to': '2026-12-02T23:00:00',
        'heading_bm': 'Angin Kencang dan Laut Bergelora',
        'text_bm': 'Angin kencang di Laut China Selatan.',
      },
      'rekod rosak',
    ];
    final list = WeatherWarnings.parseWarnings(rows, now);
    expect(list.length, 2);
    expect(list.first.isWind, isTrue); // dikeluarkan 10:00, terbaru
    expect(list.last.isRain, isTrue);
  });

  test('amaran cuaca belum bermula bukan amaran aktif', () {
    final now = DateTime(2026, 12, 3, 9);
    final pending = WeatherWarning(
      title: 'Amaran Hujan',
      heading: 'Hujan berterusan',
      text: 'Selangor',
      instruction: '',
      issued: DateTime(2026, 12, 3, 8),
      validFrom: DateTime(2026, 12, 3, 18),
      validTo: DateTime(2026, 12, 4, 12),
    );
    expect(pending.activeAt(now), isFalse);
    expect(pending.activeAt(DateTime(2026, 12, 3, 20)), isTrue);
    expect(pending.activeAt(DateTime(2026, 12, 4, 13)), isFalse);
  });

  test('kadar tol: kadar rata MEX & pasangan masuk-keluar', () {
    final table = TollRates.parseTable({
      'routes': [
        {
          'entryPlaza': 'Sungai Besi',
          'exitPlaza': 'Ayer Keroh',
          'rates': [
            {'vehicleClass': 1, 'rateRM': 12.87},
          ],
        },
      ],
    });
    expect(TollRates.quote('Sungai Besi', 'Ayer Keroh', [table]), 12.87);
    expect(TollRates.quote('MEX Putrajaya', 'Lain', [table]), 3.5);
    expect(TollRates.quote('Ayer Keroh', 'Tiada', [table]), isNull);
    expect(TollRates.plazaNames([table]), contains('SUNGAI BESI'));
  });

  test('jenis lokasi tersimpan kekal serasi dengan rekod lama', () {
    expect(SavedKind.fromId('Rumah'), SavedKind.home);
    expect(SavedKind.fromId('Pejabat'), SavedKind.work);
    expect(SavedKind.fromId('Favourite'), SavedKind.favourite);
    expect(SavedKind.fromId('lain'), isNull);
  });

  test('hasil OpenStreetMap (Photon): Malaysia sahaja, alamat lengkap', () {
    final list = MapboxApi.parsePhoton({
      'features': [
        {
          'geometry': {'coordinates': [101.5794, 3.0057]},
          'properties': {
            'name': 'Bank Islam',
            'street': 'Jalan Putra Heights 8/1',
            'district': 'Putra Heights',
            'city': 'Subang Jaya',
            'state': 'Selangor',
            'countrycode': 'MY',
          },
        },
        {
          'geometry': {'coordinates': [103.8, 1.3]},
          'properties': {'name': 'Bank Islam', 'countrycode': 'SG'},
        },
        {'geometry': {'coordinates': ['x', 1]}, 'properties': {'name': 'Rosak'}},
      ],
    });
    expect(list.length, 1);
    expect(list.single.address, contains('Putra Heights'));
    expect(list.single.location.lat, closeTo(3.0057, 1e-6));
    expect(MapboxApi.scorePlace(list.single, 'Bank Islam Putra Heights'),
        greaterThanOrEqualTo(40));
  });

  test('hasil Google Places (New)', () {
    final list = MapboxApi.parseGooglePlaces({
      'places': [
        {
          'displayName': {'text': 'Masjid Putra', 'languageCode': 'ms'},
          'formattedAddress': 'Persiaran Persekutuan, Presint 1, Putrajaya',
          'location': {'latitude': 2.9360, 'longitude': 101.6894},
        },
        {'displayName': {'text': 'Tiada lokasi'}},
      ],
    });
    expect(list.length, 1);
    expect(list.single.name, 'Masjid Putra');
  });
}
