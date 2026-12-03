/// Tetapan aplikasi.
///
/// Token Mapbox boleh ditukar semasa build tanpa ubah kod:
///   flutter build apk --dart-define=MAPBOX_TOKEN=pk.xxxx
/// Jika tidak diberi, token lalai di bawah digunakan.
/// (Token "pk." ialah token awam — selamat untuk aplikasi, tetapi
/// sebaiknya hadkan penggunaannya di akaun Mapbox anda.)
const String kMapboxToken = String.fromEnvironment(
  'MAPBOX_TOKEN',
  defaultValue:
      'pk.eyJ1IjoibW1heC1jcmVhdGl2ZSIsImEiOiJjbXdtZGp2eXQwNDB2MnpxMHpsN3VkNmg3In0.hY_Oosug2VtnJw2HF-VSJg',
);

/// Kunci Google Places API (pilihan). Jika diisi, carian juga guna Google
/// untuk hasil yang lebih tepat. Diberi semasa build:
///   flutter build apk --dart-define=GOOGLE_PLACES_KEY=AIza...
/// Dalam GitHub Actions, simpan sebagai secret bernama GOOGLE_PLACES_KEY.
const String kGooglePlacesKey = String.fromEnvironment('GOOGLE_PLACES_KEY');

/// Gaya peta Mapbox Standard: bangunan 3D, pencahayaan siang/malam.
const String kMapStyle = 'mapbox://styles/mapbox/standard';

/// Lokasi lalai jika GPS belum tersedia: Kuala Lumpur.
const double kDefaultLat = 3.1390;
const double kDefaultLng = 101.6869;
