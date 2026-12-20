import 'package:flutter_test/flutter_test.dart';
import 'package:navigator_app/google_key_store.dart';
import 'package:navigator_app/mapbox_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const validKey = 'AIzaSyA1234567890abcdefghijklmnopqrstuv';

  test('format kunci Google dan paparan bertopeng', () {
    expect(validKey.length, 39);
    expect(GoogleKeyStore.looksValid(validKey), isTrue);
    expect(GoogleKeyStore.looksValid(' $validKey '), isTrue);
    expect(GoogleKeyStore.looksValid('AIza123'), isFalse);
    expect(GoogleKeyStore.looksValid('pk.eyJ1IjoibWFw'), isFalse);
    expect(GoogleKeyStore.masked(validKey), 'AIza…stuv');
  });

  test('kunci disimpan, dibaca dan dipadam pada peranti', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await GoogleKeyStore.load(), '');
    await GoogleKeyStore.save('  $validKey ');
    expect(await GoogleKeyStore.load(), validKey);
    await GoogleKeyStore.clear();
    expect(await GoogleKeyStore.load(), '');
  });

  test('ralat Google diterangkan dalam Bahasa Melayu', () {
    expect(
      MapboxApi.googleErrorMessage(
          400, '{"error":{"message":"API key not valid. Please pass a valid API key."}}'),
      contains('Kunci tidak sah'),
    );
    expect(
      MapboxApi.googleErrorMessage(403,
          '{"error":{"message":"Places API (New) has not been used in project 1 before or it is disabled."}}'),
      contains('belum diaktifkan'),
    );
    expect(
      MapboxApi.googleErrorMessage(403, '{"error":{"message":"This API method requires billing to be enabled."}}'),
      contains('Billing'),
    );
    expect(MapboxApi.googleErrorMessage(429, '{}'), contains('kuota'));
    expect(MapboxApi.googleErrorMessage(500, ''), contains('500'));
  });

  test('hasil Google ditanda sumbernya', () {
    final list = MapboxApi.parseGooglePlaces({
      'places': [
        {
          'displayName': {'text': 'Bank Islam Putra Heights'},
          'formattedAddress': 'Jalan Putra Mahkota 7/7A, Putra Heights',
          'location': {'latitude': 2.99, 'longitude': 101.57},
        },
      ],
    });
    expect(list.single.source, 'Google');
    expect(list.single.name, 'Bank Islam Putra Heights');
  });
}
